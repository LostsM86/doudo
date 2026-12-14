import re
from datetime import date, datetime, timezone

ID = re.compile(r"[A-Za-z0-9_-]{1,64}\Z")
MAX_NUMBER = 2**53 - 1  # JavaScript clients must represent versions and cursors exactly.
TASK_FIELDS = {"text", "section", "day", "parentId", "order", "created", "done", "doneAt"}


class APIError(Exception):
    def __init__(self, status, code, **details):
        self.status = status
        self.code = code
        self.details = details


def valid_id(value):
    return isinstance(value, str) and ID.fullmatch(value) is not None


def valid_number(value):
    return type(value) is int and 0 <= value <= MAX_NUMBER


def timestamp(value, field):
    if not isinstance(value, str) or "T" not in value:
        raise APIError(400, "invalid_task", field=field)
    try:
        result = datetime.fromisoformat(value)
        if result.tzinfo is None:
            raise ValueError
        return result.astimezone(timezone.utc).isoformat(timespec="milliseconds").replace("+00:00", "Z")
    except (ValueError, OverflowError) as exc:
        raise APIError(400, "invalid_task", field=field) from exc


def task_data(value):
    if not isinstance(value, dict) or value.keys() != TASK_FIELDS:
        raise APIError(400, "invalid_task")
    value = value.copy()
    text = value["text"]
    if not isinstance(text, str) or not text.strip() or len(text) > 120:
        raise APIError(400, "invalid_task", field="text")
    if value["section"] not in ("work", "study", "life"):
        raise APIError(400, "invalid_task", field="section")
    day = value["day"]
    try:
        if not isinstance(day, str) or date.fromisoformat(day).isoformat() != day:
            raise ValueError
    except ValueError as exc:
        raise APIError(400, "invalid_task", field="day") from exc
    if value["parentId"] is not None and not valid_id(value["parentId"]):
        raise APIError(400, "invalid_task", field="parentId")
    if not valid_number(value["order"]):
        raise APIError(400, "invalid_task", field="order")
    if type(value["done"]) is not bool or value["done"] != (value["doneAt"] is not None):
        raise APIError(400, "invalid_task", field="doneAt")
    value["created"] = timestamp(value["created"], "created")
    if value["done"]:
        value["doneAt"] = timestamp(value["doneAt"], "doneAt")
    return value


def mutations(payload):
    if payload.keys() != {"requestId", "changes"} or not valid_id(payload["requestId"]):
        raise APIError(400, "invalid_request_id")
    changes = payload["changes"]
    if not isinstance(changes, list) or not 1 <= len(changes) <= 100:
        raise APIError(400, "invalid_batch_size")
    result = {}
    for change in changes:
        if not isinstance(change, dict) or change.keys() != {"id", "baseVersion", "task"}:
            raise APIError(400, "invalid_change")
        task_id, version = change["id"], change["baseVersion"]
        if not valid_id(task_id) or not valid_number(version) or task_id in result:
            raise APIError(400, "invalid_change")
        if change["task"] is None and version == 0:
            raise APIError(400, "invalid_delete", id=task_id)
        result[task_id] = (version, task_data(change["task"]) if change["task"] is not None else None)
    return result
