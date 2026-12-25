"""What the app gets to know about friends: their streak, today's prayers and, since
app 1.4, the best streak they ever had, which their rank comes from.
"""

import unittest
from datetime import date, datetime, timedelta, timezone

from server import ServerTest

# What app 1.3 and older read. None of it may change or go away.
OLD_FIELDS = {"username", "displayName", "streak", "completedToday", "avatar", "nudgedToday", "privacy"}


class Friends(ServerTest):
    apple_settings = False

    def setUp(self):
        super().setUp()
        self.amina = self.email_account("amina@example.test")
        self.bilal = self.email_account("bilal@example.test", name="Bilal")
        self.ask("POST", "/friends/add", {"code": self.amina["friendCode"]}, self.bilal["token"])
        self.ask("POST", "/friends/accept", {"username": self.bilal["username"]}, self.amina["token"])
        # New accounts are on UTC until they log in with their own time difference.
        self.today = datetime.now(timezone.utc).date()

    def pray(self, *days_ago, prayers=("fajr",), account=None):
        """Bilal marks these prayers on the days this many days ago."""
        days = {(self.today - timedelta(days=n)).isoformat(): {"fard": list(prayers), "sunnah": [], "witr": False}
                for n in days_ago}
        r = self.ask("PUT", "/records", {"records": days}, (account or self.bilal)["token"])
        self.assertEqual(r.status_code, 200)

    def seen_by_amina(self) -> dict:
        friends = self.ask("GET", "/friends", token=self.amina["token"]).json()["friends"]
        self.assertEqual(len(friends), 1)
        return friends[0]

    def assertStreaks(self, streak, best):
        friend = self.seen_by_amina()
        self.assertEqual((friend["streak"], friend["bestStreak"]), (streak, best))

    # ---- the best streak

    def test_nobody_prayed_yet(self):
        self.assertStreaks(0, 0)

    def test_while_a_streak_runs_it_is_the_best_one(self):
        self.pray(*range(12))
        self.assertStreaks(12, 12)

    def test_an_untouched_today_does_not_end_it(self):
        self.pray(*range(1, 13))
        self.assertStreaks(12, 12)

    def test_the_best_stays_after_the_streak_ends(self):
        self.pray(*range(10, 53))      # 43 days in a row, over for 10 days
        self.assertStreaks(0, 43)
        self.pray(0, 1)                # a new one starts
        self.assertStreaks(2, 43)

    def test_the_longest_of_many(self):
        self.pray(*range(0, 4), *range(6, 13), *range(20, 25))
        self.assertStreaks(4, 7)

    def test_filling_the_gap_joins_two_streaks(self):
        self.pray(*range(0, 5), *range(6, 11))
        self.assertStreaks(5, 5)
        self.pray(5)
        self.assertStreaks(11, 11)

    def test_a_day_without_a_fard_prayer_does_not_count(self):
        self.pray(0, 1, 2, 4, 5)
        self.pray(3, prayers=())
        self.assertStreaks(3, 3)

    def test_over_the_end_of_a_month_a_leap_day_and_a_year(self):
        best = self.app.best_streak_from_records
        def run(start, days):
            return {(start + timedelta(days=n)).isoformat(): {"fard": ["isha"]} for n in range(days)}
        self.assertEqual(best(run(date(2028, 2, 27), 4)), 4)
        self.assertEqual(best(run(date(2025, 12, 30), 5)), 5)
        self.assertEqual(best(run(date(2023, 1, 1), 1100)), 1100)

    def test_days_that_are_no_dates_are_left_out(self):
        best = self.app.best_streak_from_records
        self.assertEqual(best({"2026-12-01": {"fard": ["asr"]}, "2026-13-45": {"fard": ["asr"]},
                               "nonsense": {"fard": ["asr"]}, "2026-12-02": {"fard": ["asr"]}}), 2)
        self.assertEqual(best({}), 0)

    # ---- privacy

    def test_someone_who_shares_only_their_streak(self):
        self.pray(*range(10, 53))
        self.pray(0, prayers=("fajr", "dhuhr"))
        self.ask("PUT", "/privacy", {"mode": "streak_only"}, self.bilal["token"])
        friend = self.seen_by_amina()
        self.assertEqual(set(friend), OLD_FIELDS, "nothing besides what they agreed to")
        self.assertEqual((friend["streak"], friend["completedToday"], friend["nudgedToday"]), (1, [], []))

    # ---- older apps

    def test_app_1_3_still_gets_everything_it_reads(self):
        self.pray(0, 1, prayers=("fajr", "isha"))
        self.ask("POST", "/nudge", {"username": self.bilal["username"], "prayer": "asr"}, self.amina["token"])
        friend = self.seen_by_amina()
        self.assertEqual(friend, {
            "username": self.bilal["username"], "displayName": "Bilal", "streak": 2,
            "completedToday": ["fajr", "isha"], "avatar": None, "nudgedToday": ["asr"],
            "privacy": "full", "bestStreak": 2})
        self.assertEqual(set(friend) - OLD_FIELDS, {"bestStreak"}, "only this one is new")

    def test_the_order_still_comes_from_the_streak_now(self):
        """Place is about today; only the rank looks back."""
        zaid = self.email_account("zaid@example.test", name="Zaid")
        self.ask("POST", "/friends/add", {"code": self.amina["friendCode"]}, zaid["token"])
        self.ask("POST", "/friends/accept", {"username": zaid["username"]}, self.amina["token"])
        self.pray(*range(30, 130))                      # Bilal: 100 once, 0 now
        self.pray(0, 1, 2, account=zaid)                # Zaid: 3 now
        friends = self.ask("GET", "/friends", token=self.amina["token"]).json()["friends"]
        self.assertEqual([(f["displayName"], f["streak"], f["bestStreak"]) for f in friends],
                         [("Zaid", 3, 3), ("Bilal", 0, 100)])


if __name__ == "__main__":
    unittest.main()
