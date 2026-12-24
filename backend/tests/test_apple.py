"""Continue with Apple, from the token to the account, against a stand-in for Apple."""

import hashlib
import logging
import threading
import time
import unittest

import jwt

from server import ServerTest, load_app
from fake_apple import BUNDLE_ID, ISSUER

RELAY = "x7k2p9@privaterelay.appleid.com"


class NewAndReturning(ServerTest):
    def test_a_new_person_gets_an_account_and_picks_a_name(self):
        r = self.apple_login(email="new@example.test")
        self.assertEqual(r.status_code, 200)
        body = r.json()
        self.assertTrue(body["needsDisplayName"])
        self.assertFalse(body["hasPassword"])
        self.assertEqual((body["email"], body["emailVerified"]), ("new@example.test", True))
        self.assertRegex(body["friendCode"], r"^\d{6}$")
        self.assertEqual(self.emails, [], "no code is emailed")

        token = body["token"]
        self.assertEqual(self.ask("POST", "/display-name", {"displayName": "Noor"}, token).status_code, 200)
        me = self.ask("GET", "/me", token=token).json()
        self.assertEqual((me["displayName"], me["usesApple"], me["hasPassword"]), ("Noor", True, False))

    def test_a_returning_person_goes_straight_in(self):
        first = self.apple_login(email="new@example.test").json()
        self.ask("POST", "/display-name", {"displayName": "Noor"}, first["token"])
        self.ask("PUT", "/records", {"records": {"2026-12-20": {"fard": ["fajr"]}}}, first["token"])
        again = self.apple_login(email="new@example.test").json()
        self.assertEqual(again["username"], first["username"])
        self.assertEqual((again["displayName"], again["needsDisplayName"]), ("Noor", False))
        self.assertIn("2026-12-20", self.ask("GET", "/records", token=again["token"]).json()["records"])
        self.assertEqual(self.count(), 1)

    def test_the_apple_id_decides_not_the_email(self):
        first = self.apple_login("apple-1", "one@example.test").json()
        # The same person with another email, or with none at all.
        for email in ("two@example.test", ""):
            self.assertEqual(self.apple_login("apple-1", email).json()["username"], first["username"])
        self.assertNotEqual(self.apple_login("apple-2", "two@example.test").json()["username"], first["username"])
        self.assertEqual(self.count(), 2)

    def test_hide_my_email(self):
        first = self.apple_login(email=RELAY).json()
        self.assertEqual((first["email"], first["emailVerified"]), (RELAY, True))
        self.assertEqual(self.apple_login(email=RELAY).json()["username"], first["username"])
        # Codes can be sent there, and choosing a password that way works.
        self.ask("POST", "/password/forgot", {"email": RELAY})
        self.assertEqual(self.emails[-1][0], RELAY)
        reset = {"email": RELAY, "code": self.emails[-1][1], "newPassword": "a-new-password"}
        self.assertEqual(self.ask("POST", "/password/reset", reset).status_code, 200)
        login = self.ask("POST", "/auth/login", {"identifier": RELAY, "password": "a-new-password"})
        self.assertEqual(login.json()["username"], first["username"])

    def test_apple_may_leave_the_email_out(self):
        body = self.apple_login().json()
        self.assertIsNone(body["email"])
        self.assertFalse(body["emailVerified"])
        self.assertEqual(self.apple_login().json()["username"], body["username"])
        self.assertEqual(self.apple_login("apple-2").status_code, 200, "two people without an email")

    def test_what_the_app_says_about_who_it_is_counts_for_nothing(self):
        victim = self.email_account("amina@example.test")
        body = self.with_apple("apple-9", "me@example.test")
        body.update(email="amina@example.test", user="apple-1", sub="apple-1", username=victim["username"])
        self.assertNotEqual(self.ask("POST", "/auth/apple", body).json()["username"], victim["username"])


class Connecting(ServerTest):
    def test_the_same_verified_email_connects_and_keeps_everything(self):
        amina = self.email_account("amina@example.test")
        friend = self.email_account("bilal@example.test", name="Bilal")
        self.ask("POST", "/friends/add", {"code": amina["friendCode"]}, friend["token"])
        self.ask("POST", "/friends/accept", {"username": friend["username"]}, amina["token"])
        self.ask("PUT", "/records", {"records": {"2026-12-20": {"fard": ["fajr", "isha"]}}}, amina["token"])

        body = self.apple_login("apple-1", "Amina@Example.test").json()
        self.assertEqual(body["username"], amina["username"])
        self.assertEqual((body["displayName"], body["friendCode"]), ("Amina", amina["friendCode"]))
        self.assertTrue(body["hasPassword"])
        self.assertEqual(self.count(), 2)
        records = self.ask("GET", "/records", token=body["token"]).json()["records"]
        self.assertEqual(records["2026-12-20"]["fard"], ["fajr", "isha"])
        friends = self.ask("GET", "/friends", token=body["token"]).json()["friends"]
        self.assertEqual([f["displayName"] for f in friends], ["Bilal"])
        # The password and the phone that was already logged in still work.
        login = {"identifier": "amina@example.test", "password": "test-pass-1234"}
        self.assertEqual(self.ask("POST", "/auth/login", login).status_code, 200)
        self.assertEqual(self.ask("GET", "/me", token=amina["token"]).status_code, 200)

    def test_an_email_apple_has_not_verified_never_connects(self):
        amina = self.email_account("amina@example.test")
        for verified in ("false", False, None, "yes", 1):
            body = self.apple_login(f"apple-{verified}", "amina@example.test", verified=verified).json()
            self.assertNotEqual(body["username"], amina["username"], verified)
            self.assertIsNone(body["email"], verified)

    def test_an_account_whose_email_is_not_verified_never_connects(self):
        self.app.users.insert_one({"_id": "old", "email": "old@example.test", "emailVerified": False,
                                   "passwordHash": b"x", "friendCode": "111111", "friends": []})
        body = self.apple_login("apple-1", "old@example.test").json()
        self.assertNotEqual(body["username"], "old")
        self.assertNotIn("appleUserId", self.app.users.find_one({"_id": "old"}))

    def test_an_account_connected_to_another_apple_id_is_left_alone(self):
        first = self.apple_login("apple-1", "amina@example.test").json()
        r = self.apple_login("apple-2", "amina@example.test")
        self.assertEqual(r.status_code, 409)
        self.assertEqual(self.app.users.find_one({"_id": first["username"]})["appleUserId"], "apple-1")
        self.assertEqual(self.count(), 1)

    def test_signing_up_by_email_after_apple_says_the_account_exists(self):
        self.apple_login(email="new@example.test")
        r = self.ask("POST", "/signup/start", {"email": "new@example.test", "password": "test-pass-1234"})
        self.assertEqual(r.status_code, 409)

    def test_apple_during_an_email_sign_up_makes_one_account(self):
        self.ask("POST", "/signup/start", {"email": "new@example.test", "password": "test-pass-1234"})
        self.apple_login(email="new@example.test")
        r = self.ask("POST", "/signup/verify", {"email": "new@example.test", "code": self.emails[-1][1]})
        self.assertEqual(r.status_code, 409)
        self.assertEqual(self.count(), 1)


class DoubleTaps(ServerTest):
    def together(self, bodies):
        """All at the same moment, each on its own thread."""
        gate, answers = threading.Barrier(len(bodies)), []

        def go(body):
            gate.wait()
            answers.append(self.ask("POST", "/auth/apple", body))
        threads = [threading.Thread(target=go, args=(b,)) for b in bodies]
        [t.start() for t in threads]
        [t.join() for t in threads]
        return answers

    def test_many_first_logins_at_once_make_one_account(self):
        for round_ in range(5):
            bodies = [self.with_apple(f"apple-{round_}", f"new{round_}@example.test") for _ in range(8)]
            answers = self.together(bodies)
            self.assertEqual({r.status_code for r in answers}, {200})
            self.assertEqual(len({r.json()["username"] for r in answers}), 1)
            self.assertEqual(self.count(), round_ + 1)
            self.app._rate_buckets.clear()

    def test_many_at_once_connect_to_one_account(self):
        amina = self.email_account("amina@example.test")
        answers = self.together([self.with_apple("apple-1", "amina@example.test") for _ in range(8)])
        self.assertEqual({r.json()["username"] for r in answers}, {amina["username"]})
        self.assertEqual(self.count(), 1)

    def test_losing_the_race_finds_the_winners_account(self):
        """The slowest case on purpose: the other request makes the account right
        after this one has looked and found nothing. With an email, and without."""
        users, find_one = self.app.users, self.app.users.find_one
        for subject, email in (("apple-1", "new@example.test"), ("apple-2", "")):
            looked = []

            def find_then_lose(query, *args, **kwargs):
                found = find_one(query, *args, **kwargs)
                if query == {"appleUserId": subject} and not looked:
                    looked.append(1)
                    users.insert_one({"_id": f"winner-{subject}", "appleUserId": subject,
                                      "friendCode": f"22222{subject[-1]}", "friends": [],
                                      **({"email": email, "emailVerified": True} if email else {})})
                return found
            users.find_one = find_then_lose
            try:
                r = self.apple_login(subject, email)
            finally:
                users.find_one = find_one
            self.assertEqual(r.json()["username"], f"winner-{subject}")
            self.assertEqual(users.count_documents({"appleUserId": subject}), 1)

    def test_the_same_token_sent_twice_at_once_is_used_once(self):
        body = self.with_apple(email="new@example.test")
        codes = sorted(r.status_code for r in self.together([body] * 6))
        self.assertEqual(codes, [200] + [401] * 5)
        self.assertEqual(self.count(), 1)


class BadTokens(ServerTest):
    def refused(self, body, why):
        r = self.ask("POST", "/auth/apple", body)
        self.assertEqual(r.status_code, 401, why)
        self.assertEqual(self.count(), 0, why)

    def test_bad_tokens_are_refused(self):
        now = int(time.time())
        cases = {
            "signed by someone else": dict(signer=self.apple.stranger),
            "expired": dict(exp=now - 60, iat=now - 700),
            "for another app": dict(aud="com.someone.else"),
            "from someone else": dict(iss="https://evil.example"),
            "no expiry": dict(exp=None),
            "no audience": dict(aud=None),
            "no issuer": dict(iss=None),
            "no user": dict(sub=None),
            "empty user": dict(sub=""),
            "no nonce": dict(nonce=None),
        }
        for why, claims in cases.items():
            nonce = self.nonce()
            self.app._rate_buckets.clear()
            signer = claims.pop("signer", None)
            subject = "apple-1"
            token = self.token_with(subject, nonce, signer, claims)
            self.refused({"identityToken": token, "nonce": nonce}, why)

    def token_with(self, subject, nonce, signer, claims):
        now = int(time.time())
        base = {"iss": ISSUER, "aud": BUNDLE_ID, "iat": now, "exp": now + 600, "sub": subject,
                "nonce": hashlib.sha256(nonce.encode()).hexdigest()}
        base.update(claims)
        base = {k: v for k, v in base.items() if v is not None}
        return jwt.encode(base, signer or self.apple.signers["key-1"], algorithm="RS256", headers={"kid": "key-1"})

    def test_unsigned_and_wrongly_signed_kinds(self):
        nonce = self.nonce()
        claims = {"iss": ISSUER, "aud": BUNDLE_ID, "exp": int(time.time()) + 600, "iat": int(time.time()),
                  "sub": "apple-1", "nonce": hashlib.sha256(nonce.encode()).hexdigest()}
        unsigned = jwt.encode(claims, None, algorithm="none", headers={"kid": "key-1"})
        # Signed with the public key as if it were a shared password.
        shared = jwt.encode(claims, "x" * 40, algorithm="HS256", headers={"kid": "key-1"})
        for why, token in {"unsigned": unsigned, "HS256": shared, "nonsense": "abc", "empty": "",
                           "no key id": jwt.encode(claims, self.apple.stranger, algorithm="RS256"),
                           "unknown key id": jwt.encode(claims, self.apple.stranger, algorithm="RS256",
                                                        headers={"kid": "nope"})}.items():
            self.refused({"identityToken": token, "nonce": nonce}, why)

    def test_the_nonce_must_be_ours_the_right_one_and_new(self):
        made_up = "a-nonce-the-app-made-up"
        self.refused(self.with_apple(nonce=made_up), "not from us")
        body = self.with_apple()
        self.refused({**body, "nonce": self.nonce()}, "another one of ours")
        used = self.with_apple("apple-1")
        self.assertEqual(self.ask("POST", "/auth/apple", used).status_code, 200)
        self.assertEqual(self.ask("POST", "/auth/apple", used).status_code, 401, "a second time")

    def test_an_old_nonce_is_refused(self):
        body = self.with_apple()
        # MongoDB clears old ones about once a minute; in between, we must notice.
        # (The in-memory one clears them at once, so that is turned off here.)
        self.app.apple_nonces._store._ttl_indexes.clear()
        self.app.apple_nonces.update_many({}, {"$set": {
            "expiresAt": self.app.datetime.now(self.app.timezone.utc) - self.app.timedelta(seconds=1)}})
        self.refused(body, "too old")

    def test_the_nonce_is_kept_only_as_a_hash(self):
        nonce = self.nonce()
        self.assertNotIn(nonce, str(list(self.app.apple_nonces.find())))


class ApplesKeys(ServerTest):
    def looks(self):
        return sum(path == "/auth/keys" for path, _ in self.apple.asked)

    def test_the_keys_are_kept_and_a_new_one_is_found(self):
        self.apple_login("apple-1")
        self.apple_login("apple-2")
        self.assertEqual(self.looks(), 1)
        self.apple.signers["key-2"] = self.apple.stranger
        try:
            self.app._apple_keys["at"] -= 120
            self.assertEqual(self.apple_login("apple-3", kid="key-2").status_code, 200)
            self.assertEqual(self.looks(), 2)
        finally:
            del self.apple.signers["key-2"]

    def test_made_up_key_ids_do_not_make_us_ask_again_and_again(self):
        self.apple_login("apple-1")
        for _ in range(10):
            token = jwt.encode({"sub": "x"}, self.apple.stranger, algorithm="RS256", headers={"kid": "nope"})
            self.ask("POST", "/auth/apple", {"identityToken": token, "nonce": "x"})
        self.assertEqual(self.looks(), 1)

    def test_apple_out_of_reach(self):
        self.apple.failing.add("/auth/keys")
        self.assertEqual(self.apple_login().status_code, 503)
        self.apple.failing.clear()
        self.assertEqual(self.apple_login().status_code, 200, "works again by itself")
        self.apple.failing.add("/auth/keys")
        self.app._apple_keys["at"] -= 2 * 24 * 60 * 60
        self.assertEqual(self.apple_login().status_code, 200, "the keys we have still count")


class Deleting(ServerTest):
    def test_deleting_with_apple_revokes_and_erases(self):
        me = self.apple_login("apple-1", "new@example.test", code="code-1").json()
        self.ask("PUT", "/records", {"records": {"2026-12-20": {"fard": ["fajr"]}}}, me["token"])
        stored = self.app.users.find_one({"_id": me["username"]})["appleRefreshToken"]
        self.assertEqual(stored, "refresh-apple-1-code-1")

        r = self.ask("POST", "/auth/apple/delete-account", self.with_apple("apple-1", code="code-2"), me["token"])
        self.assertEqual(r.status_code, 204)
        self.assertEqual(self.apple.revoked, ["refresh-apple-1-code-2", stored])
        self.assertEqual(self.count(), 0)
        self.assertEqual(self.app.records_col.count_documents({}), 0)
        self.assertEqual(self.ask("GET", "/me", token=me["token"]).status_code, 401)
        # Coming back later is a fresh start.
        self.assertTrue(self.apple_login("apple-1", "new@example.test").json()["needsDisplayName"])

    def test_apple_must_confirm_the_same_person(self):
        me = self.apple_login("apple-1").json()
        r = self.ask("POST", "/auth/apple/delete-account", self.with_apple("apple-2"), me["token"])
        self.assertEqual(r.status_code, 403)
        bad = self.with_apple("apple-1", signer=self.apple.stranger)
        self.assertEqual(self.ask("POST", "/auth/apple/delete-account", bad, me["token"]).status_code, 401)
        self.assertEqual(self.ask("POST", "/auth/apple/delete-account", self.with_apple("apple-1")).status_code, 401)
        self.assertEqual(self.count(), 1)

    def test_an_apple_only_account_is_not_deleted_without_apple(self):
        me = self.apple_login("apple-1").json()
        self.assertEqual(self.ask("DELETE", "/account", token=me["token"]).status_code, 403)
        self.assertEqual(self.count(), 1)

    def test_an_older_app_deleting_a_connected_account_revokes_too(self):
        amina = self.email_account("amina@example.test")
        self.apple_login("apple-1", "amina@example.test", code="code-1")
        self.assertEqual(self.ask("DELETE", "/account", token=amina["token"]).status_code, 204)
        self.assertEqual(self.apple.revoked, ["refresh-apple-1-code-1"])
        self.assertEqual(self.count(), 0)

    def test_the_account_goes_even_if_apple_cannot_be_told(self):
        me = self.apple_login("apple-1", code="code-1").json()
        self.apple.failing.update({"/auth/token", "/auth/revoke"})
        r = self.ask("POST", "/auth/apple/delete-account", self.with_apple("apple-1", code="code-2"), me["token"])
        self.assertEqual(r.status_code, 204)
        self.assertEqual(self.count(), 0)

    def test_a_code_from_another_person_is_not_kept(self):
        body = self.with_apple("apple-1")
        self.apple.codes["stolen"] = "apple-2"
        me = self.ask("POST", "/auth/apple", {**body, "authorizationCode": "stolen"}).json()
        self.assertNotIn("appleRefreshToken", self.app.users.find_one({"_id": me["username"]}))

    def test_what_apple_is_sent(self):
        self.apple_login("apple-1", code="code-1")
        form = dict(self.apple.asked[-1][1])
        self.assertEqual((form["client_id"], form["grant_type"], form["code"]),
                         (BUNDLE_ID, "authorization_code", "code-1"))
        secret = form["client_secret"]
        self.assertEqual(jwt.get_unverified_header(secret)["kid"], "KEY1234567")
        claims = jwt.decode(secret, options={"verify_signature": False})
        self.assertEqual((claims["iss"], claims["sub"], claims["aud"]), ("TEAM123456", BUNDLE_ID, ISSUER))


class WithoutTheSettings(ServerTest):
    """APPLE_TEAM_ID, APPLE_KEY_ID and APPLE_PRIVATE_KEY not set."""

    apple_settings = False

    def test_everything_else_still_works(self):
        self.assertEqual(self.ask("GET", "/health").json()["appleKey"], "missing")
        amina = self.email_account("amina@example.test")
        me = self.apple_login("apple-1", "new@example.test", code="code-1").json()
        self.assertEqual(self.apple_login("apple-1").json()["username"], me["username"])
        self.assertEqual(self.apple_login("apple-3", "amina@example.test").json()["username"], amina["username"])
        r = self.ask("POST", "/auth/apple/delete-account", self.with_apple("apple-1", code="code-2"), me["token"])
        self.assertEqual(r.status_code, 204)
        self.assertEqual(self.ask("DELETE", "/account", token=amina["token"]).status_code, 204)
        self.assertEqual({path for path, _ in self.apple.asked}, {"/auth/keys"})
        self.assertEqual(self.count(), 0)


class Settings(ServerTest):
    def test_health_says_whether_the_key_works_but_not_what_it_is(self):
        r = self.ask("GET", "/health")
        self.assertEqual(r.json()["appleKey"], "ready")
        self.assertNotIn("PRIVATE", r.text)
        self.assertNotIn("KEY1234567", r.text)

    def test_the_key_may_be_pasted_on_one_line(self):
        one_line = self.private_key.replace("\n", "\\n")
        app = load_app(APPLE_TEAM_ID=" T ", APPLE_KEY_ID="K\n", APPLE_PRIVATE_KEY=one_line)
        self.assertEqual(app.apple_key_status(), "ready")

    def test_a_broken_key_stops_nothing_and_is_never_logged(self):
        broken = "-----BEGIN PRIVATE KEY-----\nSECRETSECRET\n-----END PRIVATE KEY-----"
        self.app.APPLE_PRIVATE_KEY = broken
        with self.assertLogs("smartsalat", logging.WARNING) as logs:
            me = self.apple_login("apple-1", code="code-1")
        self.assertEqual(me.status_code, 200)
        self.assertEqual(self.ask("GET", "/health").json()["appleKey"], "unreadable")
        self.assertNotIn("SECRET", str(logs.output))

    def test_nothing_secret_is_logged_or_sent_to_the_app(self):
        with self.assertLogs(level=logging.DEBUG) as logs:
            logging.getLogger("smartsalat").warning("start")
            body = self.with_apple("apple-1", "new@example.test", code="code-1")
            r = self.ask("POST", "/auth/apple", body)
            me = self.ask("GET", "/me", token=r.json()["token"])
            self.apple.failing.update({"/auth/token", "/auth/revoke"})
            self.ask("POST", "/auth/apple/delete-account", self.with_apple("apple-1", code="code-2"),
                     r.json()["token"])
        written = str(logs.output)
        for secret in (body["identityToken"], "code-1", "code-2", "refresh-", "PRIVATE KEY", "client_secret"):
            self.assertNotIn(secret, written)
        for answer in (r.text, me.text):
            self.assertNotIn("refresh-", answer)
            self.assertNotIn("apple-1", answer)


if __name__ == "__main__":
    unittest.main()
