"""What app versions 1.2 and 1.3 ask for, and the answers they rely on. These may
gain fields, but nothing here may change or go away.
"""

import unittest

from server import ServerTest


class OlderApps(ServerTest):
    apple_settings = False

    def test_app_1_3_signs_up_logs_in_and_syncs(self):
        new = self.email_account("amina@example.test")
        self.assertEqual(set(new), {"token", "username", "friendCode", "email", "needsDisplayName"})
        login = self.ask("POST", "/auth/login", {"identifier": " Amina@example.test ", "password": "test-pass-1234",
                                                 "tzOffset": -300})
        self.assertEqual({**login.json(), "token": ""}, {
            "token": "", "username": new["username"], "friendCode": new["friendCode"],
            "email": "amina@example.test", "emailVerified": True, "displayName": "Amina",
            "needsEmailSetup": False})
        token = login.json()["token"]
        day = {"2026-12-20": {"fard": ["fajr", "isha"], "sunnah": ["fajr"], "witr": True}}
        self.assertEqual(self.ask("PUT", "/records", {"records": day}, token).json(), {"saved": 1})
        self.assertEqual(self.ask("GET", "/records", token=token).json(), {"records": day})
        me = self.ask("GET", "/me", token=token).json()
        for field, value in {"username": new["username"], "friendCode": new["friendCode"], "avatar": None,
                             "friendPrivacy": None, "email": "amina@example.test", "emailVerified": True,
                             "displayName": "Amina"}.items():
            self.assertEqual(me[field], value, field)

    def test_app_1_2_registers_and_logs_in_by_username(self):
        account = {"username": "oldtimer", "password": "secret6", "tzOffset": 60}
        self.assertEqual(self.ask("POST", "/register", account).status_code, 201)
        self.assertEqual(self.ask("POST", "/register", account).status_code, 409)
        login = self.ask("POST", "/login", account)
        self.assertEqual(set(login.json()), {"token", "username", "friendCode"})
        self.assertEqual(self.ask("POST", "/login", {**account, "password": "wrong1"}).status_code, 401)
        # Then adds an email in 1.3, after which the username no longer logs in.
        token = login.json()["token"]
        self.ask("POST", "/email/start", {"email": "old@example.test"}, token)
        r = self.ask("POST", "/email/verify", {"code": self.emails[-1][1]}, token)
        self.assertEqual(r.json(), {"email": "old@example.test", "emailVerified": True})
        self.assertEqual(self.ask("POST", "/login", account).status_code, 403)
        # That email is verified now, so the same person can use Apple as well.
        self.assertEqual(self.apple_login("apple-1", "old@example.test").json()["username"], "oldtimer")

    def test_passwords(self):
        token = self.email_account("amina@example.test")["token"]
        change = {"currentPassword": "wrong", "newPassword": "another-pass"}
        self.assertEqual(self.ask("PUT", "/password", change, token).status_code, 401)
        change["currentPassword"] = "test-pass-1234"
        self.assertEqual(self.ask("PUT", "/password", change, token).json(), {"ok": True})
        self.ask("POST", "/password/forgot", {"email": "amina@example.test"})
        reset = {"email": "amina@example.test", "code": self.emails[-1][1], "newPassword": "third-pass-1"}
        self.assertEqual(self.ask("POST", "/password/reset", reset).json(), {"ok": True})
        self.assertEqual(self.ask("GET", "/me", token=token).status_code, 401, "signed out everywhere")

    def test_deleting_an_account_needs_nothing_more_than_before(self):
        amina, bilal = self.email_account("amina@example.test"), self.email_account("bilal@example.test")
        self.ask("POST", "/friends/add", {"code": amina["friendCode"]}, bilal["token"])
        self.ask("POST", "/friends/accept", {"username": bilal["username"]}, amina["token"])
        self.assertEqual(self.ask("DELETE", "/account", token=amina["token"]).status_code, 204)
        self.assertEqual(self.ask("GET", "/friends", token=bilal["token"]).json(), {"friends": []})
        self.assertEqual(self.count(), 1)
        self.assertEqual(self.apple.asked, [], "nobody else is told")

    def test_an_apple_only_account_in_an_older_app(self):
        """It has no password, so it can't log in there, and must be told so calmly."""
        me = self.apple_login("apple-1", "new@example.test").json()
        for path, body in (("/auth/login", {"identifier": "new@example.test", "password": "guess-1234"}),
                           ("/auth/login", {"identifier": me["username"], "password": ""}),
                           ("/login", {"username": me["username"], "password": "guess-1234"})):
            self.assertEqual(self.ask("POST", path, body).status_code, 401, path)
        change = {"currentPassword": "", "newPassword": "another-pass"}
        self.assertEqual(self.ask("PUT", "/password", change, me["token"]).status_code, 401)
        # "Forgot password?" gives it one, and then every version works.
        self.ask("POST", "/password/forgot", {"email": "new@example.test"})
        reset = {"email": "new@example.test", "code": self.emails[-1][1], "newPassword": "first-pass-1"}
        self.assertEqual(self.ask("POST", "/password/reset", reset).status_code, 200)
        login = self.ask("POST", "/auth/login", {"identifier": "new@example.test", "password": "first-pass-1"})
        self.assertEqual(login.json()["username"], me["username"])
        self.assertEqual(self.ask("DELETE", "/account", token=login.json()["token"]).status_code, 204)


if __name__ == "__main__":
    unittest.main()
