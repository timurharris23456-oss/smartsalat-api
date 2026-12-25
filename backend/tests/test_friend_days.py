"""What friends can see of each other's past days."""

import unittest

from server import ServerTest

ALL = ["fajr", "dhuhr", "asr", "maghrib", "isha"]


class FriendDays(ServerTest):
    apple_settings = False

    def setUp(self):
        super().setUp()
        self.amina = self.email_account("amina@example.test", name="Amina")
        self.bilal = self.email_account("bilal@example.test", name="Bilal")
        self.ask("POST", "/friends/add", {"code": self.amina["friendCode"]}, self.bilal["token"])
        self.ask("POST", "/friends/accept", {"username": self.bilal["username"]}, self.amina["token"])
        self.mark(self.amina, {
            "2026-12-03": {"fard": ["isha", "fajr"], "sunnah": ["fajr", "dhuhr"], "witr": True},
            "2026-12-04": {"fard": ALL, "sunnah": [], "witr": False},
            "2026-12-05": {"fard": [], "sunnah": ["fajr"], "witr": True},
            "2026-11-30": {"fard": ["asr"], "sunnah": [], "witr": False},
        })

    def mark(self, who, records):
        self.assertEqual(self.ask("PUT", "/records", {"records": records}, who["token"]).status_code, 200)

    def month(self, of, viewer, month="2026-12"):
        return self.ask("GET", f"/friends/calendar?username={of['username']}&month={month}", token=viewer["token"])

    def privacy(self, who, mode):
        r = self.ask("PUT", "/privacy", {"mode": mode}, who["token"])
        self.assertEqual(r.json(), {"friendPrivacy": mode})

    def test_a_friend_sees_which_prayers(self):
        answer = self.month(self.amina, self.bilal)
        self.assertEqual(answer.status_code, 200)
        self.assertEqual(answer.json(), {
            "username": self.amina["username"], "month": "2026-12", "total": 7,
            "days": {"2026-12-03": 2, "2026-12-04": 5},
            # In the order of the day, whatever order they were marked in.
            "prayers": {"2026-12-03": ["fajr", "isha"], "2026-12-04": ALL}})
        self.assertEqual(self.month(self.amina, self.bilal, "2026-11").json()["prayers"], {"2026-11-30": ["asr"]})

    def test_sunnah_and_witr_stay_private(self):
        text = self.month(self.amina, self.bilal).text
        for word in ("sunnah", "witr", "2026-12-05"):
            self.assertNotIn(word, text)

    def test_apps_1_1_to_1_3_find_the_same_as_before(self):
        """They read these four fields and skip what they don't know."""
        answer = self.month(self.amina, self.bilal).json()
        answer.pop("prayers")
        self.assertEqual(answer, {"username": self.amina["username"], "month": "2026-12", "total": 7,
                                  "days": {"2026-12-03": 2, "2026-12-04": 5}})

    def test_an_empty_month(self):
        self.assertEqual(self.month(self.bilal, self.amina).json(), {
            "username": self.bilal["username"], "month": "2026-12", "days": {}, "total": 0, "prayers": {}})

    def test_streak_only_sends_nothing(self):
        self.privacy(self.amina, "streak_only")
        answer = self.month(self.amina, self.bilal)
        self.assertEqual(answer.status_code, 403)
        self.assertEqual(answer.json(), {"detail": "This friend only shares their streak"})
        friend = self.ask("GET", "/friends", token=self.bilal["token"]).json()["friends"][0]
        self.assertEqual((friend["privacy"], friend["completedToday"], friend["nudgedToday"]), ("streak_only", [], []))
        self.assertNotIn("prayers", friend)
        # Their own days are still theirs, and it can be changed back.
        self.assertEqual(self.month(self.amina, self.amina).json()["prayers"]["2026-12-03"], ["fajr", "isha"])
        self.privacy(self.amina, "full")
        self.assertEqual(self.month(self.amina, self.bilal).status_code, 200)

    def test_only_friends_can_ask(self):
        stranger = self.email_account("carim@example.test", name="Carim")
        for asked in (self.month(self.amina, stranger), self.month(stranger, self.amina)):
            self.assertEqual(asked.status_code, 403)
            self.assertEqual(asked.json(), {"detail": "You can only view your friends"})
        # Somebody who only sent a request isn't a friend yet.
        self.ask("POST", "/friends/add", {"code": self.amina["friendCode"]}, stranger["token"])
        self.assertEqual(self.month(self.amina, stranger).status_code, 403)
        url = f"/friends/calendar?username={self.amina['username']}&month=2026-12"
        self.assertEqual(self.ask("GET", url).status_code, 401)
        # And no longer after the friendship ended.
        ended = self.ask("POST", "/friends/remove", {"username": self.bilal["username"]}, self.amina["token"])
        self.assertEqual(ended.status_code, 200)
        self.assertEqual(self.month(self.amina, self.bilal).status_code, 403)

    def test_a_wrong_month(self):
        for month in ("2026", "2026-12-03", ".*"):
            self.assertEqual(self.month(self.amina, self.bilal, month).status_code, 400, month)

    def test_a_day_with_something_unknown_in_it(self):
        """The counts stay what they were; the app then goes by the count."""
        self.app.records_col.update_one({"date": "2026-12-03"}, {"$set": {"fard": ["fajr", "tahajjud"]}})
        answer = self.month(self.amina, self.bilal).json()
        self.assertEqual((answer["days"]["2026-12-03"], answer["prayers"]["2026-12-03"]), (2, ["fajr"]))


if __name__ == "__main__":
    unittest.main()
