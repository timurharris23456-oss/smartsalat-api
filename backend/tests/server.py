"""Loads the real backend/app.py on an in-memory database: no MongoDB, no email, no
push, no Apple. Every test starts from an empty database.
"""

import __future__
import itertools
import os
import sys
import types
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path

BACKEND = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(BACKEND / "tests"))

import mongomock                                    # noqa: E402
import pymongo                                      # noqa: E402
from fastapi.testclient import TestClient           # noqa: E402

from fake_apple import FakeApple, made_up_private_key   # noqa: E402


def _without_sort(add):
    """Newer pymongo also passes sort=None here, which mongomock doesn't know yet."""
    return lambda self, *args, sort=None, **kwargs: add(self, *args, **kwargs)


_Bulk = mongomock.collection.BulkOperationBuilder
_Bulk.add_replace = _without_sort(_Bulk.add_replace)

SETTINGS = ("APPLE_TEAM_ID", "APPLE_KEY_ID", "APPLE_PRIVATE_KEY", "RESEND_API_KEY", "APNS_KEY",
            "APNS_KEY_ID", "APNS_TEAM_ID", "DEV_ECHO_CODES")


_copies = itertools.count()


def load_app(path: Path = BACKEND / "app.py", **settings) -> types.ModuleType:
    """A fresh copy of the server with only these settings."""
    for name in SETTINGS:
        os.environ.pop(name, None)
    os.environ.update(MONGODB_URI="mongodb://localhost/unused", MONGODB_DB="in_memory", **settings)
    real, pymongo.MongoClient = pymongo.MongoClient, mongomock.MongoClient
    try:
        name = f"smartsalat_app_{next(_copies)}"
        module = sys.modules[name] = types.ModuleType(name)
        module.__file__ = str(path)
        # The flag lets Python 3.9 read annotations written for 3.10 and later.
        code = compile(path.read_text(), str(path), "exec", flags=__future__.annotations.compiler_flag)
        exec(code, module.__dict__)
    finally:
        pymongo.MongoClient = real
        for name in settings:
            os.environ.pop(name, None)
    return module


class Clock(datetime):
    """The server's clock, stopped at the time a test chose."""
    stopped = None

    @classmethod
    def now(cls, tz=None):
        return cls.stopped.astimezone(tz)


class ServerTest(unittest.TestCase):
    """The server, a stand-in for Apple, and shortcuts for what the app does."""

    apple_settings = True

    @classmethod
    def setUpClass(cls):
        cls.apple = FakeApple()
        cls.private_key = made_up_private_key()

    @classmethod
    def tearDownClass(cls):
        cls.apple.close()

    def setUp(self):
        keys = dict(APPLE_TEAM_ID="TEAM123456", APPLE_KEY_ID="KEY1234567",
                    APPLE_PRIVATE_KEY=self.private_key) if self.apple_settings else {}
        self.app = load_app(**keys)
        self.app.APPLE_HOST = self.apple.url
        self.app._rate_buckets.clear()
        self.emails = []
        self.app.send_code_email = lambda email, code, purpose: self.emails.append((email, code)) and False
        self.apple.asked.clear()
        self.apple.codes.clear()
        self.apple.revoked.clear()
        self.apple.failing.clear()
        self.http = TestClient(self.app.app)

    # ---- what the app does

    def ask(self, method, path, body=None, token=None):
        headers = {"Authorization": f"Bearer {token}"} if token else {}
        return self.http.request(method, path, json=body, headers=headers)

    def nonce(self) -> str:
        return self.ask("POST", "/auth/apple/nonce").json()["nonce"]

    def with_apple(self, subject="apple-1", email="", code="", nonce=None, **claims):
        """What Continue with Apple sends."""
        nonce = nonce or self.nonce()
        if code:
            self.apple.codes[code] = subject
        return {"identityToken": self.apple.token(subject, nonce, email, **claims),
                "nonce": nonce, "authorizationCode": code, "tzOffset": -300}

    def apple_login(self, *args, **kwargs):
        return self.ask("POST", "/auth/apple", self.with_apple(*args, **kwargs))

    def email_account(self, email="amina@example.test", password="test-pass-1234", name="Amina"):
        """Sign up by email, the way app 1.3 does. Returns the answer with its token."""
        self.assertEqual(self.ask("POST", "/signup/start", {"email": email, "password": password}).status_code, 200)
        r = self.ask("POST", "/signup/verify", {"email": email, "code": self.emails[-1][1]})
        self.assertEqual(r.status_code, 200)
        if name:
            self.ask("POST", "/display-name", {"displayName": name}, r.json()["token"])
        return r.json()

    def choose(self, who, mode="full"):
        """Answer "What can friends see?". Every new account is asked."""
        r = self.ask("PUT", "/privacy", {"mode": mode}, who["token"])
        self.assertEqual(r.json(), {"friendPrivacy": mode})

    def request(self, asking, asked):
        return self.ask("POST", "/friends/add", {"code": asked["friendCode"]}, asking["token"])

    def accept_request(self, who, asking):
        return self.ask("POST", "/friends/accept", {"username": asking["username"]}, who["token"])

    def befriend(self, one, other):
        self.assertEqual(self.request(one, other).status_code, 200)
        self.assertEqual(self.accept_request(other, one).status_code, 200)

    def friend(self, of, viewer) -> dict:
        """One row of the viewer's list."""
        friends = self.ask("GET", "/friends", token=viewer["token"]).json()["friends"]
        return next(f for f in friends if f["username"] == of["username"])

    def stop_clock(self, hour, offset, minute=0):
        """Stop the server's clock at this time of tomorrow, somewhere this far from UTC.
        Tomorrow, because the database throws away what is too old by the real clock.
        Answers with the day it is there."""
        there = timezone(timedelta(minutes=offset))
        day = datetime.now(there) + timedelta(days=1)
        Clock.stopped = day.replace(hour=hour, minute=minute, second=0, microsecond=0)
        self.app.datetime = Clock
        return Clock.stopped.date().isoformat()

    def count(self) -> int:
        return self.app.users.count_documents({})
