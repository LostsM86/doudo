from getpass import getpass

from django.contrib.auth import get_user_model
from django.contrib.auth.password_validation import validate_password
from django.core.exceptions import ValidationError
from django.core.management.base import BaseCommand, CommandError
from django.db import IntegrityError


class Command(BaseCommand):
    help = "Create a doudo account with an interactive password prompt."

    def add_arguments(self, parser):
        parser.add_argument("username")

    def handle(self, username, **options):
        account = get_user_model()(username=username)
        password = getpass("Password: ")
        if password != getpass("Password (again): "):
            raise CommandError("Passwords do not match.")
        try:
            account.full_clean(exclude=["password"])
            validate_password(password, user=account)
            account.set_password(password)
            account.save(force_insert=True)
        except ValidationError as exc:
            raise CommandError(" ".join(exc.messages)) from exc
        except IntegrityError as exc:
            raise CommandError("This username is already in use.") from exc
        self.stdout.write(self.style.SUCCESS(f"Account {account.username} created."))
