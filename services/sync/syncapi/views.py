import json
from functools import wraps

from django.core.exceptions import RequestDataTooBig
from django.db import OperationalError, connection
from django.http import JsonResponse

from .contract import APIError, MAX_NUMBER, mutations
from .models import Todo
from .service import apply_push, get_session, start_session


def endpoint(method, *, authenticated=False):
    def decorate(handler):
        @wraps(handler)
        def respond(request):
            try:
                if request.method != method:
                    raise APIError(405, "method_not_allowed")
                if authenticated:
                    result = handler(request, get_session(request))
                else:
                    result = handler(request)
                response = JsonResponse(result)
            except APIError as exc:
                response = JsonResponse({"error": exc.code, **exc.details}, status=exc.status)
            except OperationalError as exc:
                code = getattr(exc.__cause__, "sqlite_errorcode", 0)
                if code & 255 not in (5, 6):  # SQLITE_BUSY and SQLITE_LOCKED
                    raise
                response = JsonResponse({"error": "database_busy"}, status=503)
            response["Cache-Control"] = "no-store"
            if response.status_code == 405:
                response["Allow"] = method
            if response.status_code == 401:
                response["WWW-Authenticate"] = "Bearer"
            if response.status_code in (429, 503):
                response["Retry-After"] = "60" if response.status_code == 429 else "1"
            return response
        return respond
    return decorate


def read_json(request):
    if request.content_type != "application/json":
        raise APIError(415, "json_required")
    try:
        payload = json.loads(request.body.decode("utf-8"))
        json.dumps(payload, ensure_ascii=False, allow_nan=False).encode("utf-8")
    except RequestDataTooBig as exc:
        raise APIError(413, "body_too_large") from exc
    except (ValueError, RecursionError) as exc:
        raise APIError(400, "invalid_json") from exc
    if not isinstance(payload, dict):
        raise APIError(400, "invalid_json")
    return payload


def read_int(request, name, default, minimum, maximum):
    value = request.GET.get(name, str(default))
    if not value.isascii() or not value.isdecimal() or len(value) > 16:
        raise APIError(400, "invalid_query", field=name)
    value = int(value)
    if not minimum <= value <= maximum:
        raise APIError(400, "invalid_query", field=name)
    return value


@endpoint("GET")
def health(request):
    with connection.cursor() as cursor:
        cursor.execute("SELECT 1 FROM syncapi_todo LIMIT 1")
    return {"ok": True}


@endpoint("POST")
def login(request):
    payload = read_json(request)
    username, password = payload.get("username"), payload.get("password")
    if not isinstance(username, str) or not 1 <= len(username) <= 150:
        raise APIError(400, "invalid_credentials_format")
    if not isinstance(password, str) or not 1 <= len(password) <= 1024:
        raise APIError(400, "invalid_credentials_format")
    return start_session(request, username, password)


@endpoint("POST", authenticated=True)
def logout(request, session):
    session.delete()
    return {"ok": True}


@endpoint("POST", authenticated=True)
def push(request, session):
    payload = read_json(request)
    changes = mutations(payload)
    return {"records": apply_push(session.account_id, payload["requestId"], changes)}


@endpoint("GET", authenticated=True)
def pull(request, session):
    since = read_int(request, "since", 0, 0, MAX_NUMBER)
    limit = read_int(request, "limit", 100, 1, 200)
    rows = list(Todo.objects.filter(account_id=session.account_id, cursor__gt=since).order_by("cursor")[:limit + 1])
    page = rows[:limit]
    return {
        "records": [row.as_record() for row in page],
        "nextCursor": page[-1].cursor if page else since,
        "hasMore": len(rows) > limit,
    }
