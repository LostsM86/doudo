import hashlib
import json
import secrets
from datetime import timedelta
from ipaddress import ip_address

from django.conf import settings
from django.contrib.auth import authenticate
from django.db import transaction
from django.utils import timezone

from .contract import APIError
from .models import DeviceSession, LoginWindow, PushReceipt, Todo


def fingerprint(value):
    return hashlib.sha256(value.encode()).hexdigest()


def reserve_login_attempt(request):
    address = request.META.get("REMOTE_ADDR", "")
    if settings.TRUST_PROXY and address in ("127.0.0.1", "::1"):
        address = request.META.get("HTTP_X_REAL_IP", "")
    try:
        address = str(ip_address(address))
    except ValueError:
        raise APIError(400, "invalid_client_address") from None

    now = timezone.now()
    with transaction.atomic():
        LoginWindow.objects.filter(expires_at__lte=now).delete()
        window, _ = LoginWindow.objects.get_or_create(
            address=address, defaults={"expires_at": now + timedelta(minutes=1)}
        )
        if window.attempts >= 12:
            raise APIError(429, "login_rate_limited")
        window.attempts += 1
        window.save(update_fields=["attempts"])


def start_session(request, username, password):
    reserve_login_attempt(request)
    account = authenticate(request, username=username, password=password)
    if account is None:
        raise APIError(401, "invalid_credentials")
    token = secrets.token_urlsafe(32)
    now = timezone.now()
    with transaction.atomic():
        DeviceSession.objects.filter(expires_at__lte=now).delete()
        session = DeviceSession.objects.create(
            account=account,
            token_hash=fingerprint(token),
            password_stamp=account.get_session_auth_hash(),
            expires_at=now + timedelta(days=30),
        )
    return {"token": token, "expiresAt": session.expires_at, "account": account.get_username()}


def get_session(request):
    scheme, _, token = request.headers.get("Authorization", "").partition(" ")
    if scheme.lower() != "bearer" or len(token) != 43 or not token.isascii():
        raise APIError(401, "authentication_required")
    session = DeviceSession.objects.select_related("account").filter(
        token_hash=fingerprint(token), expires_at__gt=timezone.now(), account__is_active=True
    ).first()
    if session is None or not secrets.compare_digest(session.password_stamp, session.account.get_session_auth_hash()):
        raise APIError(401, "authentication_required")
    return session


def validate_tree(rows):
    checked = set()
    for task_id in rows:
        chain = set()
        child_id = task_id
        while child_id is not None and child_id not in checked:
            if child_id in chain:
                raise APIError(409, "parent_cycle", id=child_id)
            chain.add(child_id)
            child = rows[child_id]
            parent_id = child["parentId"]
            if parent_id is not None:
                parent = rows.get(parent_id)
                if parent is None:
                    raise APIError(409, "missing_parent", id=child_id, parentId=parent_id)
                if (child["day"], child["section"]) != (parent["day"], parent["section"]):
                    raise APIError(409, "parent_group_mismatch", id=child_id, parentId=parent_id)
            child_id = parent_id
        checked.update(chain)


@transaction.atomic
def apply_push(account_id, request_id, changes):
    checksum = fingerprint(json.dumps(changes, sort_keys=True, separators=(",", ":")))
    receipt = PushReceipt.objects.filter(account_id=account_id, request_id=request_id).first()
    if receipt is not None:
        if receipt.body_hash != checksum:
            raise APIError(409, "request_id_reused")
        return receipt.records

    owned = Todo.objects.filter(account_id=account_id)
    current = {row.task_id: row for row in owned.filter(task_id__in=changes)}
    for task_id, (version, _) in changes.items():
        row = current.get(task_id)
        if version != (row.version if row else 0):
            raise APIError(409, "version_conflict", id=task_id, current=row.as_record() if row else None)

    forest = dict(owned.filter(data__isnull=False).values_list("task_id", "data"))
    for task_id, (_, data) in changes.items():
        if data is None:
            forest.pop(task_id, None)
        else:
            forest[task_id] = data
    validate_tree(forest)

    last_cursor = owned.order_by("-cursor").values_list("cursor", flat=True).first() or 0
    records = []
    for cursor, (task_id, (version, data)) in enumerate(sorted(changes.items()), last_cursor + 1):
        row = current.get(task_id) or Todo(account_id=account_id, task_id=task_id)
        row.data, row.version, row.cursor = data, version + 1, cursor
        row.save()
        records.append(row.as_record())
    PushReceipt.objects.create(account_id=account_id, request_id=request_id, body_hash=checksum, records=records)
    return records
