from django.conf import settings
from django.db import models


class DeviceSession(models.Model):
    account = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE)
    token_hash = models.CharField(max_length=64, unique=True)
    password_stamp = models.CharField(max_length=64)
    expires_at = models.DateTimeField(db_index=True)


class LoginWindow(models.Model):
    address = models.CharField(max_length=45, primary_key=True)
    attempts = models.PositiveSmallIntegerField(default=0)
    expires_at = models.DateTimeField(db_index=True)


class Todo(models.Model):
    account = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE)
    task_id = models.CharField(max_length=64)
    data = models.JSONField(null=True)  # None marks a deleted task.
    version = models.PositiveBigIntegerField()
    cursor = models.PositiveBigIntegerField()

    class Meta:
        constraints = [
            models.UniqueConstraint(fields=["account", "task_id"], name="todo_account_id"),
            models.UniqueConstraint(fields=["account", "cursor"], name="todo_account_cursor"),
        ]

    def as_record(self):
        return {"id": self.task_id, "version": self.version, "cursor": self.cursor, "task": self.data}


class PushReceipt(models.Model):
    account = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE)
    request_id = models.CharField(max_length=64)
    body_hash = models.CharField(max_length=64)
    records = models.JSONField()  # Replay the same result even after a later edit.

    class Meta:
        constraints = [models.UniqueConstraint(fields=["account", "request_id"], name="push_account_request")]
