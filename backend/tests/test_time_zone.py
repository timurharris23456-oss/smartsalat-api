"""Whose "today" it is: what friends see in the evening, when it's already tomorrow in UTC."""

import unittest
from datetime import datetime, timedelta, timezone

from server import ServerTest

VIRGINIA = -300
KARACHI = 300
FOUR = ["fajr", "dhuhr", "asr", "maghrib"]
IMPOSSIBLE = (-721, 841, 10 ** 12, -10 ** 12)


class Clock(datetime):
    """The server's clock, stopped at the time a test chose."""
    stopped = None

    @classmethod
    def now(cls, tz=None):
        return cls.stopped.astimezone(tz)


class TimeZones(ServerTest):
    apple_settings = False

    def setUp(self):
        super().setUp()
        self.bilal = self.email_account("bilal@example.test", name="Bilal")

    def sign_up(self, email="amina@example.test", **more):
        """Sign up by email, with whatever else the app sends along with the code."""
        self.ask("POST", "/signup/start", {"email": email, "password": "test-pass-1234"})
        r = self.ask("POST", "/signup/verify", {"email": email, "code": self.emails[-1][1], **more})
        self.assertEqual(r.status_code, 200)
        self.ask("POST", "/friends/add", {"code": self.bilal["friendCode"]}, r.json()["token"])
        self.ask("POST", "/friends/accept", {"username": r.json()["username"]}, self.bilal["token"])
        return r.json()

    def log_in(self, email="amina@example.test", **more):
        r = self.ask("POST", "/auth/login", {"identifier": email, "password": "test-pass-1234", **more})
        self.assertEqual(r.status_code, 200)
        return r.json()["token"]

    def say(self, who, minutes):
        return self.ask("PUT", "/time-zone", {"tzOffset": minutes}, who["token"])

    def saved(self, who):
        return self.ask("GET", "/me", token=who["token"]).json()["tzOffset"]

    def at(self, hour, offset):
        """Stop the clock at this hour of tomorrow, somewhere this far from UTC. Tomorrow,
        because the database throws away what is too old by the real clock. Answers with
        the day it is there."""
        there = timezone(timedelta(minutes=offset))
        day = datetime.now(there) + timedelta(days=1)
        Clock.stopped = day.replace(hour=hour, minute=0, second=0, microsecond=0)
        self.app.datetime = Clock
        return Clock.stopped.date().isoformat()

    def mark(self, who, day, prayers):
        r = self.ask("PUT", "/records", {"records": {day: {"fard": prayers}}}, who["token"])
        self.assertEqual(r.json(), {"saved": 1})

    def seen(self):
        """What Bilal sees that his friend prayed today."""
        return self.ask("GET", "/friends", token=self.bilal["token"]).json()["friends"][0]["completedToday"]

    def nudge(self, who, prayer):
        return self.ask("POST", "/nudge", {"username": who["username"], "prayer": prayer}, self.bilal["token"])

    # ---- the evening in Virginia

    def test_an_email_sign_up_in_the_evening(self):
        amina = self.sign_up(tzOffset=VIRGINIA)
        self.assertEqual(self.saved(amina), VIRGINIA)
        today = self.at(20, VIRGINIA)
        self.assertNotEqual(Clock.now(timezone.utc).date().isoformat(), today, "tomorrow in UTC")
        self.mark(amina, today, FOUR)
        self.assertEqual(self.seen(), FOUR)

    def test_nudges_look_at_the_same_day(self):
        amina = self.sign_up(tzOffset=VIRGINIA)
        self.mark(amina, self.at(20, VIRGINIA), FOUR)
        prayed = self.nudge(amina, "maghrib")
        self.assertEqual((prayed.status_code, prayed.json()["detail"]), (400, "They've already prayed that one"))
        self.assertEqual(self.nudge(amina, "isha").status_code, 200)
        self.assertEqual(self.nudge(amina, "isha").status_code, 409)

    def test_ahead_of_utc(self):
        """Early in the morning in Karachi it's still yesterday in UTC."""
        amina = self.sign_up(tzOffset=KARACHI)
        self.mark(amina, self.at(3, KARACHI), ["fajr"])
        self.assertEqual(self.seen(), ["fajr"])

    # ---- while they stay logged in

    def test_an_account_from_before_is_repaired(self):
        """Made by email in app 1.3: saved as 0 until the new app says better."""
        amina = self.sign_up()
        self.assertEqual(self.saved(amina), 0)
        self.mark(amina, self.at(20, VIRGINIA), FOUR)
        self.assertEqual(self.seen(), [])
        answer = self.say(amina, VIRGINIA)
        self.assertEqual((answer.status_code, answer.json()), (200, {"tzOffset": VIRGINIA}))
        self.assertEqual(self.saved(amina), VIRGINIA)
        self.assertEqual(self.seen(), FOUR)

    def test_the_clocks_change(self):
        """Half past eleven at night in winter is half past midnight in summer."""
        amina = self.sign_up(tzOffset=VIRGINIA)
        day = self.at(23, VIRGINIA)
        self.mark(amina, day, FOUR)
        self.assertEqual(self.seen(), FOUR)
        self.say(amina, VIRGINIA + 60)
        self.assertEqual(self.seen(), [], "the next day has begun")

    def test_travelling(self):
        amina = self.sign_up(tzOffset=VIRGINIA)
        self.say(amina, KARACHI)
        self.mark(amina, self.at(3, KARACHI), ["fajr"])
        self.assertEqual(self.seen(), ["fajr"])

    def test_only_for_oneself(self):
        amina = self.sign_up(tzOffset=VIRGINIA)
        self.assertEqual(self.ask("PUT", "/time-zone", {"tzOffset": 60}).status_code, 401)
        self.ask("PUT", "/time-zone", {"tzOffset": 60, "username": amina["username"]}, self.bilal["token"])
        self.assertEqual((self.saved(amina), self.saved(self.bilal)), (VIRGINIA, 60))

    def test_friends_are_not_told_where_someone_is(self):
        self.sign_up(tzOffset=VIRGINIA)
        self.assertNotIn("tzOffset", self.ask("GET", "/friends", token=self.bilal["token"]).text)

    # ---- apps that send nothing

    def test_an_older_app_does_not_reset_it(self):
        amina = self.sign_up(tzOffset=VIRGINIA)
        amina["token"] = self.log_in()
        self.assertEqual(self.saved(amina), VIRGINIA)
        for method, path, body in (("GET", "/me", None), ("GET", "/records", None), ("GET", "/friends", None),
                                   ("PUT", "/records", {"records": {}}), ("PUT", "/privacy", {"mode": "full"}),
                                   ("POST", "/display-name", {"displayName": "Amina"})):
            self.assertEqual(self.ask(method, path, body, amina["token"]).status_code, 200, path)
            self.assertEqual(self.saved(amina), VIRGINIA, path)

    def test_logging_in_with_a_username_does_not_reset_it(self):
        account = {"username": "oldtimer", "password": "secret6"}
        self.ask("POST", "/register", {**account, "tzOffset": VIRGINIA})
        for path, body in (("/login", account), ("/auth/login", {"identifier": "oldtimer", "password": "secret6"})):
            login = self.ask("POST", path, body)
            self.assertEqual(login.status_code, 200, path)
            self.assertEqual(self.saved(login.json()), VIRGINIA, path)

    def test_logging_in_with_apple_does_not_reset_it(self):
        self.assertEqual(self.saved(self.apple_login("apple-1").json()), VIRGINIA)
        body = self.with_apple("apple-1")
        del body["tzOffset"]
        self.assertEqual(self.saved(self.ask("POST", "/auth/apple", body).json()), VIRGINIA)

    def test_an_older_app_that_sends_it_still_changes_it(self):
        amina = self.sign_up(tzOffset=VIRGINIA)
        amina["token"] = self.log_in(tzOffset=60)
        self.assertEqual(self.saved(amina), 60)
        amina["token"] = self.log_in(tzOffset=0)
        self.assertEqual(self.saved(amina), 0, "London in winter is as good as any")

    # ---- impossible ones

    def test_only_offsets_that_exist(self):
        amina = self.sign_up(tzOffset=VIRGINIA)
        for minutes in (*IMPOSSIBLE, None, "west", 1.5):
            self.assertEqual(self.say(amina, minutes).status_code, 422, minutes)
        self.assertEqual(self.ask("PUT", "/time-zone", {}, amina["token"]).status_code, 422)
        self.assertEqual(self.saved(amina), VIRGINIA)
        for minutes in (-720, -210, 0, 345, 840):   # with Newfoundland and Nepal
            self.assertEqual(self.say(amina, minutes).status_code, 200, minutes)
            self.assertEqual(self.saved(amina), minutes)

    def test_an_impossible_one_keeps_nobody_from_logging_in(self):
        amina = self.sign_up(tzOffset=VIRGINIA)
        for minutes in IMPOSSIBLE:
            amina["token"] = self.log_in(tzOffset=minutes)
            self.assertEqual(self.saved(amina), VIRGINIA, minutes)
        self.assertEqual(self.saved(self.sign_up("carim@example.test", tzOffset=10 ** 12)), 0)
        self.assertEqual(self.ask("GET", "/friends", token=self.bilal["token"]).status_code, 200)


if __name__ == "__main__":
    unittest.main()
