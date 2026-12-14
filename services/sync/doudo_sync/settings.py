import os
from pathlib import Path

from django.core.exceptions import ImproperlyConfigured

BASE_DIR = Path(__file__).resolve().parent.parent
DEV = os.environ.get("DOUDO_DEV") == "1"
SECRET_KEY = os.environ.get("DOUDO_SECRET_KEY", "")
ALLOWED_HOSTS = os.environ.get("DOUDO_ALLOWED_HOSTS", "").split()
if DEV:
    SECRET_KEY = SECRET_KEY or "doudo-insecure-local-development-key"
    ALLOWED_HOSTS = ALLOWED_HOSTS or ["127.0.0.1", "localhost", "testserver"]
elif len(SECRET_KEY) < 50 or not ALLOWED_HOSTS:
    raise ImproperlyConfigured("Set DOUDO_SECRET_KEY (50+ characters) and DOUDO_ALLOWED_HOSTS.")

ROOT_URLCONF = "doudo_sync.urls"
WSGI_APPLICATION = "doudo_sync.wsgi.application"
INSTALLED_APPS = ["django.contrib.auth", "django.contrib.contenttypes", "syncapi"]
MIDDLEWARE = ["django.middleware.security.SecurityMiddleware", "django.middleware.common.CommonMiddleware"]
SECURE_SSL_REDIRECT = not DEV
SECURE_HSTS_SECONDS = 0 if DEV else 31_536_000
TRUST_PROXY = os.environ.get("DOUDO_TRUST_PROXY") == "1"
SECURE_PROXY_SSL_HEADER = ("HTTP_X_FORWARDED_PROTO", "https") if TRUST_PROXY else None
APPEND_SLASH = False
DATA_UPLOAD_MAX_MEMORY_SIZE = 128 * 1024
DATABASES = {
    "default": {
        "ENGINE": "django.db.backends.sqlite3",
        "NAME": os.environ.get("DOUDO_DATABASE", BASE_DIR / "db.sqlite3"),
        "OPTIONS": {"timeout": 5, "transaction_mode": "IMMEDIATE"},
    }
}
AUTH_PASSWORD_VALIDATORS = [
    {"NAME": f"django.contrib.auth.password_validation.{name}"}
    for name in (
        "UserAttributeSimilarityValidator",
        "MinimumLengthValidator",
        "CommonPasswordValidator",
        "NumericPasswordValidator",
    )
]
DEFAULT_AUTO_FIELD = "django.db.models.BigAutoField"
USE_TZ = True
