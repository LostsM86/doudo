from datetime import timedelta

from django.contrib.auth import get_user_model
from django.test import Client, TestCase, override_settings
from django.utils import timezone

from .models import DeviceSession


def task(text, parent=None, **updates):
    return {
        "text": text, "section": "study", "day": "2026-12-11", "parentId": parent,
        "order": 1, "created": "2026-12-11T08:00:00.000Z", "done": False, "doneAt": None,
        **updates,
    }


def change(task_id, version, value):
    return {"id": task_id, "baseVersion": version, "task": value}


@override_settings(PASSWORD_HASHERS=["django.contrib.auth.hashers.MD5PasswordHasher"])
class SyncTests(TestCase):
    @classmethod
    def setUpTestData(cls):
        accounts = get_user_model().objects
        cls.owner = accounts.create_user(username="tester", password="example-only-test-password")
        accounts.create_user(username="other", password="example-only-test-password")

    def login(self, name="tester"):
        response = self.client.post(
            "/v1/auth/login", {"username": name, "password": "example-only-test-password"},
            content_type="application/json",
        )
        self.assertEqual(response.status_code, 200)
        return Client(headers={"Authorization": "Bearer " + response.json()["token"]})

    def push(self, device, request_id, *changes):
        return device.post("/v1/sync/push", {"requestId": request_id, "changes": changes},
                           content_type="application/json")

    def test_two_devices_with_pagination_and_account_isolation(self):
        device_a, device_b, other = self.login(), self.login(), self.login("other")
        response = self.push(device_a, "make_tree", change("root", 0, task("父任务")),
                             change("child", 0, task("子任务", "root")))
        self.assertEqual(response.status_code, 200)
        page = device_b.get("/v1/sync/pull?since=0&limit=1").json()
        self.assertTrue(page["hasMore"])
        rest = device_b.get(f'/v1/sync/pull?since={page["nextCursor"]}&limit=1').json()
        self.assertFalse(rest["hasMore"])
        records = {r["id"]: r["task"] for r in page["records"] + rest["records"]}
        self.assertEqual(records["child"]["parentId"], "root")
        self.assertEqual(other.get("/v1/sync/pull").json()["records"], [])
        self.assertEqual(self.push(other, "edit", change("root", 1, task("尝试编辑"))).json()["current"], None)
        self.assertEqual(self.push(other, "make_tree", change("root", 0, task("独立任务"))).status_code, 200)
        self.assertEqual(device_b.get("/v1/sync/pull").json()["records"][-1]["task"]["text"], "父任务")

    def test_life_section(self):
        device = self.login()
        item = change("life-item", 0, task("买菜", section="life"))
        self.assertEqual(self.push(device, "create", item).status_code, 200)
        self.assertEqual(device.get("/v1/sync/pull").json()["records"][0]["task"]["section"], "life")
        invalid = change("bad-item", 0, task("未知分类", section="unknown"))
        self.assertEqual(self.push(device, "invalid", invalid).status_code, 400)

    def test_retry_replays_after_later_edit(self):
        device = self.login()
        original = change("task", 0, task("创建"))
        first = self.push(device, "create", original)
        updated = self.push(device, "edit", change("task", 1, task("更新")))
        self.assertEqual(updated.status_code, 200)
        self.assertEqual(self.push(device, "create", original).json(), first.json())
        self.assertEqual(self.push(device, "create", change("task", 2, task("复用请求号"))).status_code, 409)
        self.assertEqual(device.get("/v1/sync/pull").json()["nextCursor"], 2)

    def test_conflict_does_not_partially_write_batch(self):
        device_a, device_b = self.login(), self.login()
        self.assertEqual(self.push(device_a, "create", change("task", 0, task("初始版本"))).status_code, 200)
        self.assertEqual(self.push(device_a, "edit", change("task", 1, task("A 编辑"))).status_code, 200)
        stale = self.push(device_b, "batch", change("another", 0, task("新任务")),
                          change("task", 1, task("B 编辑")))
        self.assertEqual(stale.status_code, 409)
        self.assertEqual(stale.json()["current"]["task"]["text"], "A 编辑")
        self.assertEqual(len(device_a.get("/v1/sync/pull").json()["records"]), 1)

    def test_parent_validation_and_tombstones(self):
        device = self.login()
        self.assertEqual(self.push(device, "bad", change("a", 0, task("A", "b")),
                                  change("b", 0, task("B", "a"))).json()["error"], "parent_cycle")
        self.assertEqual(self.push(device, "create", change("a", 0, task("A")),
                                  change("b", 0, task("B", "a"))).status_code, 200)
        self.assertEqual(self.push(device, "orphan", change("a", 1, None)).json()["error"], "missing_parent")
        self.assertEqual(self.push(device, "delete", change("a", 1, None), change("b", 1, None)).status_code, 200)
        self.assertEqual([r["task"] for r in device.get("/v1/sync/pull?since=2").json()["records"]], [None, None])
        stale = self.push(device, "stale", change("a", 1, task("离线旧版本")))
        self.assertEqual(stale.status_code, 409)
        self.assertIsNone(stale.json()["current"]["task"])
        self.assertEqual(self.push(device, "restore", change("a", 2, task("恢复"))).status_code, 200)

    def test_login_rate_limit(self):
        for _ in range(12):
            response = self.client.post("/v1/auth/login", {"username": "tester", "password": "wrong"},
                                        content_type="application/json")
            self.assertEqual(response.status_code, 401)
        blocked = self.client.post("/v1/auth/login", {"username": "tester", "password": "wrong"},
                                   content_type="application/json")
        self.assertEqual(blocked.status_code, 429)
        self.assertEqual(blocked.headers["Retry-After"], "60")

    def test_revocation_expiry_and_password_change(self):
        first, second = self.login(), self.login()
        self.assertEqual(first.post("/v1/auth/logout").status_code, 200)
        self.assertEqual(first.get("/v1/sync/pull").status_code, 401)
        self.assertEqual(second.get("/v1/sync/pull").status_code, 200)
        DeviceSession.objects.update(expires_at=timezone.now() - timedelta(seconds=1))
        self.assertEqual(second.get("/v1/sync/pull").status_code, 401)
        third = self.login()
        self.owner.set_password("another-example-password")
        self.owner.save(update_fields=["password"])
        self.assertEqual(third.get("/v1/sync/pull").status_code, 401)

    def test_validation_and_health(self):
        self.assertEqual(self.client.get("/healthz").json(), {"ok": True})
        self.assertEqual(self.client.get("/v1/sync/pull").status_code, 401)
        device = self.login()
        self.assertEqual(device.get("/v1/sync/pull?since=-1").status_code, 400)
        self.assertEqual(self.push(device, "bad", change("task", False, task("示例"))).status_code, 400)
        self.assertEqual(self.push(device, "bad", change("task", 0, task("\ud800"))).status_code, 400)
        self.assertEqual(self.push(device, "bad", change("task", 0, task("x" * 131072))).status_code, 413)
        self.assertEqual(device.get("/v1/sync/pull").json()["records"], [])
