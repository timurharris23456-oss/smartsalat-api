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
        self.choose(self.amina)
        self.choose(self.bilal)
        self.accept(self.amina, 3)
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

    def accept(self, who, version):
        r = self.ask("PUT", "/privacy/accepted", {"version": version}, who["token"])
        self.assertEqual(r.status_code, 200)
        return r.json()["policyVersion"]

    def assert_only_counts(self, answer):
        """Exactly what the server answered before it knew which prayers."""
        self.assertEqual(answer.status_code, 200)
        self.assertEqual(answer.json(), {"username": self.amina["username"], "month": "2026-12", "total": 7,
                                         "days": {"2026-12-03": 2, "2026-12-04": 5}})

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
        self.accept(self.bilal, 3)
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
        # Their own days are still there for themselves, as before.
        self.assert_only_counts(self.month(self.amina, self.amina))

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

    # ---- which privacy policy they accepted

    def forget_acceptance(self):
        self.app.users.update_one({"_id": self.amina["username"]}, {"$unset": {"policyVersion": ""}})

    def test_never_accepted(self):
        """Everyone with an app before 1.5: nothing was ever said to the server."""
        self.forget_acceptance()
        self.assert_only_counts(self.month(self.amina, self.bilal))
        self.assertIsNone(self.ask("GET", "/me", token=self.amina["token"]).json()["policyVersion"])
        # Friend Privacy "full", chosen by hand, isn't enough either.
        self.privacy(self.amina, "full")
        self.assert_only_counts(self.month(self.amina, self.bilal))

    def test_an_older_version(self):
        for version in (1, 2):
            self.forget_acceptance()
            self.assertEqual(self.accept(self.amina, version), version)
            self.assert_only_counts(self.month(self.amina, self.bilal))

    def test_version_3_and_newer(self):
        for version in (3, 4, 12):
            self.forget_acceptance()
            self.assertEqual(self.accept(self.amina, version), version)
            self.assertEqual(self.month(self.amina, self.bilal).json()["prayers"]["2026-12-03"], ["fajr", "isha"])
        self.assertEqual(self.ask("GET", "/me", token=self.amina["token"]).json()["policyVersion"], 12)

    def test_it_is_about_the_one_whose_prayers_they_are(self):
        """What the friend who looks has accepted doesn't matter."""
        self.mark(self.bilal, {"2026-12-03": {"fard": ["asr"]}})
        self.assertNotIn("prayers", self.month(self.bilal, self.amina).json())
        self.assertIn("prayers", self.month(self.amina, self.bilal).json())
        self.accept(self.bilal, 3)
        self.assertEqual(self.month(self.bilal, self.amina).json()["prayers"], {"2026-12-03": ["asr"]})
        self.forget_acceptance()
        self.assert_only_counts(self.month(self.amina, self.bilal))

    def test_switching_between_them(self):
        self.forget_acceptance()
        self.assert_only_counts(self.month(self.amina, self.bilal))
        self.accept(self.amina, 2)
        self.assert_only_counts(self.month(self.amina, self.bilal))
        self.accept(self.amina, 3)
        self.assertIn("prayers", self.month(self.amina, self.bilal).json())
        self.privacy(self.amina, "streak_only")
        self.assertEqual(self.month(self.amina, self.bilal).status_code, 403)
        self.privacy(self.amina, "full")
        self.assertIn("prayers", self.month(self.amina, self.bilal).json())
        # "Streak only" first, then the policy: accepting opens nothing by itself.
        self.forget_acceptance()
        self.privacy(self.amina, "streak_only")
        self.accept(self.amina, 3)
        answer = self.month(self.amina, self.bilal)
        self.assertEqual((answer.status_code, answer.json()), (403, {"detail": "This friend only shares their streak"}))
        self.privacy(self.amina, "full")
        self.assertIn("prayers", self.month(self.amina, self.bilal).json())

    def test_an_older_phone_doesnt_undo_it(self):
        self.assertEqual(self.accept(self.amina, 2), 3)
        self.assertIn("prayers", self.month(self.amina, self.bilal).json())

    def test_logging_out_and_in_keeps_it(self):
        self.ask("POST", "/logout", token=self.amina["token"])
        login = self.ask("POST", "/auth/login", {"identifier": "amina@example.test", "password": "test-pass-1234"})
        self.assertEqual(self.ask("GET", "/me", token=login.json()["token"]).json()["policyVersion"], 3)
        self.assertIn("prayers", self.month(self.amina, self.bilal).json())

    def test_a_new_account_starts_without(self):
        self.ask("DELETE", "/account", token=self.amina["token"])
        again = self.email_account("amina@example.test", name="Amina")
        self.assertIsNone(self.ask("GET", "/me", token=again["token"]).json()["policyVersion"])

    def test_only_a_real_version_of_ones_own(self):
        for body in ({}, {"version": 0}, {"version": -3}, {"version": 1001}, {"version": "three"}, {"version": None}):
            self.assertEqual(self.ask("PUT", "/privacy/accepted", body, self.bilal["token"]).status_code, 422, body)
        self.assertIsNone(self.ask("GET", "/me", token=self.bilal["token"]).json()["policyVersion"])
        self.assertEqual(self.ask("PUT", "/privacy/accepted", {"version": 3}).status_code, 401)
        # Bilal can't say it for Amina.
        self.forget_acceptance()
        self.ask("PUT", "/privacy/accepted", {"version": 3, "username": self.amina["username"]}, self.bilal["token"])
        self.assert_only_counts(self.month(self.amina, self.bilal))

    def test_the_page_and_friend_privacy_keep_their_addresses(self):
        self.assertEqual(self.ask("GET", "/privacy").status_code, 200)
        self.privacy(self.amina, "streak_only")
        self.assertEqual(self.ask("GET", "/me", token=self.amina["token"]).json()["policyVersion"], 3)


if __name__ == "__main__":
    unittest.main()
