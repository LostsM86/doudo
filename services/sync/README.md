# doudo 账号与同步服务

服务使用 Django 认证和 SQLite，面向单台服务器上的少量用户。管理员建号后，设备用同一账号登录并交换待办变更。当前 API 同步任务和子任务，包含分类、日期、完成状态与排序。

## 本机运行

需要 Python 3.11 或更新版本及 `uv`。在本目录执行：

```bash
uv sync --locked
export DOUDO_DEV=1
uv run --locked python manage.py migrate
uv run --locked python manage.py create_account zhangsan
uv run --locked python manage.py runserver 127.0.0.1:8000
```

建号命令在终端提示输入密码。生产管理员可用 `uv run --locked python manage.py changepassword zhangsan` 重设密码，该账号的设备令牌将失效。默认数据库是本目录的 `db.sqlite3`，可用 `DOUDO_DATABASE` 指定绝对路径。

## HTTP API

请求和响应使用 JSON。登录以外的 `/v1/` 接口使用 `Authorization: Bearer <token>`。令牌有效期 30 天，服务端只存摘要。客户端按账号保存令牌和同步游标，macOS 可用 Keychain 保存令牌。

| 路径 | 请求与响应 |
| --- | --- |
| `GET /healthz` | 已迁移的数据库可访问时返回 `{"ok":true}` |
| `POST /v1/auth/login` | `{ "username": "…", "password": "…" }` 换取 `token`、`expiresAt` 和 `account` |
| `POST /v1/auth/logout` | 注销当前设备令牌 |
| `POST /v1/sync/push` | 提交一个变更批次，返回 `{ "records": [...] }` |
| `GET /v1/sync/pull?since=0&limit=100` | 返回 `{ "records": [...], "nextCursor": 1, "hasMore": false }`，`limit` 为 1 至 200 |

一次创建任务的请求体如下。`requestId` 和任务 ID 长度为 1 至 64，仅允许英文字母、数字、短横线和下划线。每批可含 1 至 100 个不同的任务 ID。

```json
{
  "requestId": "device-a-001",
  "changes": [
    {
      "id": "task-001",
      "baseVersion": 0,
      "task": {
        "text": "整理待办",
        "section": "study",
        "day": "2026-12-11",
        "parentId": null,
        "order": 1,
        "created": "2026-12-11T08:00:00.000Z",
        "done": false,
        "doneAt": null
      }
    }
  ]
}
```

- 创建任务用 `baseVersion: 0`。更新时提交完整任务和已有版本，删除时将 `task` 设为 `null` 并带上已有版本。返回的记录包含 `id`、`version`、`cursor` 和 `task`。删除标记保留版本，只有明确提交标记的当前版本才可恢复任务。
- 批次整体提交。移动或删除子树时，同批提交受影响的任务。父任务必须属于同一账号、日期和分类，不能形成循环。旧 `data.json` 中的任务可保留 ID 导入，父任务须已存在或与子任务同批提交。
- 请求超时或服务返回 `503` 时，用原 `requestId` 和相同批次重试。重复成功请求返回原结果。`409 version_conflict` 带上首个冲突任务的服务端记录 `current`，本批没有写入。客户端保留本地编辑供用户处理，决定重提后生成新的 `requestId`。登录 `429` 和短时写入繁忙 `503` 都带 `Retry-After`。
- 新设备从 `since=0` 拉取。只用**拉取响应**的 `nextCursor` 推进游标，推送返回的游标可能跨过其他设备尚未拉到的修改。`hasMore` 为真时继续分页。拉取是最新任务状态的增量列表，可跨页看到同一任务的新版本，分层渲染前应应用完整拉取轮次。用 SQLite 旧备份恢复服务后，各端须从 `since=0` 重建远端快照，并保留待提交的本地变更。

## 单机部署

参见 [Ubuntu Server 24.04 部署说明](deploy/ubuntu/README.md)，其中包含 systemd、Caddy、建号、验收和备份步骤。服务保留删除标记和成功请求回执，以支持离线设备和请求重试。

## 自动化测试

```bash
DOUDO_DEV=1 uv run --locked python manage.py test syncapi
DOUDO_DEV=1 uv run --locked python manage.py makemigrations --check --dry-run
```
