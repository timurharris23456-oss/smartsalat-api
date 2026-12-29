"""Friends from both sides: requests, what a new account shares, whose day a nudge is
about, which phone gets it, and the order of the list."""

import unittest
from datetime import timedelta, timezone

from server import Clock, ServerTest

VIRGINIA, LONDON, KARACHI = -300, 0, 300
ALL = ["fajr", "dhuhr", "asr", "maghrib", "isha"]


class Friends(ServerTest):
    apple_settings = False

    def person(self, name, offset=VIRGINIA, privacy="full"):
        """Signs up by email in app 1.5 (or, without an offset, in 1.3) and chooses."""
        email = f"{name.lower()}@example.test"
        self.app._rate_buckets.clear()
        self.ask("POST", "/signup/start", {"email": email, "password": "test-pass-1234"})
        body = {"email": email, "code": self.emails[-1][1], **({} if offset is None else {"tzOffset": offset})}
        who = self.ask("POST", "/signup/verify", body).json()
        self.ask("POST", "/display-name", {"displayName": name}, who["token"])
        if privacy:
            self.choose(who, privacy)
        return who

    def log_in(self, name, **more):
        body = {"identifier": f"{name.lower()}@example.test", "password": "test-pass-1234", **more}
        return self.ask("POST", "/auth/login", body).json()

    def user(self, who):
        return self.app.users.find_one({"_id": who["username"]})

    def mark(self, who, **days):
        """mark(amina, **{day: [prayers]})"""
        records = {day: {"fard": fard} for day, fard in days.items()}
        self.assertEqual(self.ask("PUT", "/records", {"records": records}, who["token"]).status_code, 200)

    def nudge(self, sender, friend, prayer):
        return self.ask("POST", "/nudge", {"username": friend["username"], "prayer": prayer}, sender["token"])

    def requests(self, who):
        return self.ask("GET", "/friends/requests", token=who["token"]).json()["requests"]


class Requests(Friends):
    def setUp(self):
        super().setUp()
        self.amina, self.bilal = self.person("Amina"), self.person("Bilal")

    def both_ask(self):
        self.assertEqual(self.request(self.amina, self.bilal).status_code, 200)
        self.assertEqual(self.request(self.bilal, self.amina).status_code, 200)

    def assert_friends_and_done(self):
        for one, other in ((self.amina, self.bilal), (self.bilal, self.amina)):
            self.assertEqual(self.user(one)["friends"], [other["username"]])
            self.assertEqual(self.user(one).get("incomingRequests", []), [])
            self.assertEqual(self.requests(one), [])

    def test_one_yes_answers_both(self):
        self.both_ask()
        self.assertEqual(self.accept_request(self.bilal, self.amina).status_code, 200)
        self.assert_friends_and_done()

    def test_the_other_says_yes_a_moment_later(self):
        """Their page still shows the request."""
        self.both_ask()
        self.accept_request(self.bilal, self.amina)
        self.assertEqual(self.accept_request(self.amina, self.bilal).json(), {"accepted": self.bilal["username"]})
        self.assert_friends_and_done()

    def left_over(self):
        """How the server before this one left it."""
        self.befriend(self.amina, self.bilal)
        self.app.users.update_one({"_id": self.amina["username"]},
                                  {"$set": {"incomingRequests": [self.bilal["username"]]}})

    def test_left_over_requests_go_away(self):
        self.left_over()
        carim = self.person("Carim")
        self.request(carim, self.amina)
        self.assertEqual(self.requests(self.amina), [carim["username"]], "a real one stays")
        self.assertEqual(self.user(self.amina)["incomingRequests"], [carim["username"]])

    def test_a_removed_friend_does_not_come_back_as_a_request(self):
        self.left_over()
        self.ask("POST", "/friends/remove", {"username": self.amina["username"]}, self.bilal["token"])
        self.assertEqual(self.requests(self.amina), [])
        self.assertEqual(self.requests(self.bilal), [])
        self.assertEqual(self.request(self.bilal, self.amina).status_code, 200, "they can ask again")
        self.assertEqual(self.requests(self.amina), [self.bilal["username"]])

    def test_nobody_becomes_a_friend_without_being_asked(self):
        self.assertEqual(self.accept_request(self.bilal, self.amina).status_code, 404)
        self.request(self.amina, self.bilal)
        self.assertEqual(self.accept_request(self.amina, self.bilal).status_code, 404, "not one's own request")
        self.assertEqual(self.user(self.amina)["friends"], [])


class NewAccounts(Friends):
    """Friends see only the streak until the person has chosen."""

    def seen(self, who, today):
        bilal = self.person("Bilal")
        self.befriend(who, bilal)
        self.mark(who, **{today: ["fajr"]})
        me = self.ask("GET", "/me", token=who["token"]).json()
        return self.friend(who, bilal), me, self.nudge(bilal, who, "isha").status_code

    def assert_streak_only(self, answer):
        friend, me, nudged = answer
        self.assertEqual((friend["privacy"], friend["streak"], friend["completedToday"], friend["canNudge"]),
                         ("streak_only", 1, [], []))
        self.assertIsNone(friend["today"])
        self.assertEqual((me["friendPrivacy"], me["friendsSee"]), (None, "streak_only"), "still to be asked")
        self.assertEqual(nudged, 403)

    def test_by_email(self):
        today = self.stop_clock(14, VIRGINIA)
        self.assert_streak_only(self.seen(self.person("Amina", privacy=None), today))

    def test_by_email_in_app_1_3(self):
        today = self.stop_clock(14, VIRGINIA)
        self.assert_streak_only(self.seen(self.person("Amina", offset=None, privacy=None), today))

    def test_with_apple(self):
        amina = self.apple_login("apple-1", "amina@example.test").json()
        today = self.stop_clock(14, VIRGINIA)
        self.assert_streak_only(self.seen(amina, today))

    def test_after_choosing(self):
        today = self.stop_clock(14, VIRGINIA)
        friend, me, nudged = self.seen(self.person("Amina"), today)
        self.assertEqual((friend["privacy"], friend["completedToday"], nudged), ("full", ["fajr"], 200))
        self.assertEqual((me["friendPrivacy"], me["friendsSee"]), ("full", "full"))

    def test_accounts_from_before_stay_as_they_are(self):
        """They never chose either, and friends see everything, as always."""
        amina = self.person("Amina", privacy=None)
        self.app.users.update_one({"_id": amina["username"]}, {"$unset": {"streakOnlyUntilChosen": ""}})
        today = self.stop_clock(14, VIRGINIA)
        friend, me, nudged = self.seen(amina, today)
        self.assertEqual((friend["privacy"], friend["completedToday"], nudged), ("full", ["fajr"], 200))
        self.assertEqual((me["friendPrivacy"], me["friendsSee"]), (None, "full"))

    def test_apple_finds_an_account_from_before(self):
        amina = self.person("Amina", privacy=None)
        self.app.users.update_one({"_id": amina["username"]}, {"$unset": {"streakOnlyUntilChosen": ""}})
        again = self.apple_login("apple-1", "amina@example.test").json()
        self.assertEqual(again["username"], amina["username"])
        self.assertEqual(self.ask("GET", "/me", token=again["token"]).json()["friendsSee"], "full")


class NudgesOnTheirClock(Friends):
    def setUp(self):
        super().setUp()
        self.amina = self.person("Amina", VIRGINIA)
        self.carim = self.person("Carim", LONDON)
        self.befriend(self.amina, self.carim)

    def row(self):
        return self.friend(self.carim, self.amina)

    def test_never_at_night(self):
        for hour, minute, night in ((23, 59, False), (0, 0, True), (3, 59, True), (4, 0, False)):
            self.stop_clock(hour, LONDON, minute)
            self.app.nudges_col.delete_many({})
            answer = self.nudge(self.amina, self.carim, "isha")
            self.assertEqual(answer.status_code, 403 if night else 200, (hour, minute))
            self.assertEqual(self.row()["canNudge"] == [], night, (hour, minute))
            if night:
                self.assertIn("night", answer.json()["detail"])

    def test_the_one_who_nudges_may_be_up_at_night(self):
        self.stop_clock(2, VIRGINIA)    # seven in the morning in London
        self.assertEqual(self.nudge(self.amina, self.carim, "fajr").status_code, 200)

    def test_last_nights_isha_before_dawn(self):
        """At five in the morning it is still about the evening before."""
        today = self.stop_clock(5, LONDON)
        yesterday = (Clock.stopped - timedelta(days=1)).date().isoformat()
        self.mark(self.carim, **{yesterday: ALL})
        self.assertEqual(self.row()["completedToday"], [])
        self.assertEqual(self.row()["canNudge"], ["fajr"])
        answer = self.nudge(self.amina, self.carim, "isha")
        self.assertEqual((answer.status_code, answer.json()["detail"]), (400, "They've already prayed that one"))
        self.assertEqual(self.nudge(self.amina, self.carim, "fajr").status_code, 200)
        self.mark(self.carim, **{yesterday: ALL[:4], today: ["fajr"]})
        self.assertEqual(self.row()["canNudge"], ["isha"])
        self.assertEqual(self.nudge(self.amina, self.carim, "isha").status_code, 200)
        self.assertEqual(self.row()["nudgedToday"], ["fajr", "isha"])

    def test_once_per_prayer_also_past_midnight(self):
        self.stop_clock(23, LONDON)
        self.assertEqual(self.nudge(self.amina, self.carim, "isha").status_code, 200)
        Clock.stopped += timedelta(hours=6)
        self.assertEqual(self.nudge(self.amina, self.carim, "isha").status_code, 409, "the same Isha")
        Clock.stopped += timedelta(hours=15)
        self.assertEqual(self.nudge(self.amina, self.carim, "isha").status_code, 200, "the next one")

    def test_todays_prayers_during_the_day(self):
        today = self.stop_clock(13, LONDON)
        yesterday = (Clock.stopped - timedelta(days=1)).date().isoformat()
        self.mark(self.carim, **{yesterday: ALL, today: ["fajr"]})
        self.assertEqual(self.row()["canNudge"], ALL[1:])
        self.assertEqual(self.nudge(self.amina, self.carim, "dhuhr").status_code, 200)
        self.assertEqual(self.nudge(self.amina, self.carim, "fajr").status_code, 400)

    def test_each_row_says_whose_today_it_is(self):
        london = self.stop_clock(1, LONDON)      # still the evening before in Virginia
        self.assertEqual(self.row()["today"], london)
        virginia = Clock.stopped.astimezone(timezone(timedelta(minutes=VIRGINIA))).date().isoformat()
        self.assertEqual(self.friend(self.amina, self.carim)["today"], virginia)
        self.assertNotEqual(london, virginia)

    def test_whether_our_clocks_agree(self):
        dina, elif_ = self.person("Dina", VIRGINIA), self.person("Elif", offset=None)
        for friend in (dina, elif_):
            self.befriend(friend, self.amina)
        self.stop_clock(13, LONDON)
        self.assertEqual([self.friend(who, self.amina)["sameClock"] for who in (self.carim, dina, elif_)],
                         [False, True, None])

    def test_a_friend_who_shares_only_the_streak(self):
        self.choose(self.carim, "streak_only")
        self.mark(self.carim, **{self.stop_clock(13, LONDON): ["fajr"]})
        row = self.row()
        self.assertEqual((row["completedToday"], row["nudgedToday"], row["canNudge"]), ([], [], []))
        self.assertEqual((row["today"], row["sameClock"]), (None, None))
        self.assertEqual(self.nudge(self.amina, self.carim, "isha").status_code, 403)


class Phones(Friends):
    """Nudges go to the phones where the account is logged in."""

    def setUp(self):
        super().setUp()
        self.amina, self.bilal = self.person("Amina"), self.person("Bilal")
        self.befriend(self.amina, self.bilal)
        self.sent = []
        self.app.send_push = lambda tokens, title, body: self.sent.append((sorted(tokens), body)) or len(tokens)
        self.stop_clock(14, VIRGINIA)

    def register(self, who, phone):
        self.assertEqual(self.ask("POST", "/device-token", {"token": phone}, who["token"]).json(), {"ok": True})

    def reached(self, who=None):
        """The phones that a nudge for this account goes to."""
        self.app.nudges_col.delete_many({})
        self.assertEqual(self.nudge(self.amina, who or self.bilal, "asr").status_code, 200)
        return self.sent[-1][0]

    def test_logging_out(self):
        self.register(self.bilal, "phone")
        self.assertEqual(self.reached(), ["phone"])
        self.ask("POST", "/logout", token=self.bilal["token"])
        self.assertEqual(self.reached(), [])
        self.bilal["token"] = self.log_in("Bilal")["token"]
        self.register(self.bilal, "phone")
        self.assertEqual(self.reached(), ["phone"])

    def test_the_other_phone_keeps_getting_them(self):
        tablet = self.log_in("Bilal")
        self.register(self.bilal, "phone")
        self.register(tablet, "tablet")
        self.assertEqual(self.reached(), ["phone", "tablet"])
        self.ask("POST", "/logout", token=self.bilal["token"])
        self.assertEqual(self.reached(), ["tablet"])

    def test_a_logout_that_arrives_after_the_next_login(self):
        """They logged out without internet, and back in when it was there again."""
        self.register(self.bilal, "phone")
        old, self.bilal["token"] = self.bilal["token"], self.log_in("Bilal")["token"]
        self.register(self.bilal, "phone")
        self.ask("POST", "/logout", token=old)
        self.assertEqual(self.reached(), ["phone"])
        self.assertEqual(self.ask("GET", "/me", token=old).status_code, 401)

    def test_someone_else_logs_in_on_that_phone(self):
        """Without the first one's logout ever arriving."""
        carim = self.person("Carim")
        self.befriend(carim, self.amina)
        self.register(self.bilal, "phone")
        self.register(carim, "phone")
        self.assertEqual(self.reached(), [])
        self.assertEqual(self.reached(carim), ["phone"])
        self.ask("POST", "/logout", token=self.bilal["token"])
        self.assertEqual(self.reached(carim), ["phone"], "the late logout takes nothing from them")

    def test_a_phone_gets_a_new_token(self):
        self.register(self.bilal, "old")
        self.register(self.bilal, "new")
        self.assertEqual(self.reached(), ["new"])

    def test_a_new_password_logs_out_every_phone(self):
        self.register(self.bilal, "phone")
        self.ask("POST", "/password/forgot", {"email": "bilal@example.test"})
        self.ask("POST", "/password/reset", {"email": "bilal@example.test", "code": self.emails[-1][1],
                                            "newPassword": "another-pass-1"})
        self.assertEqual(self.reached(), [])

    def test_a_deleted_account(self):
        self.register(self.bilal, "phone")
        self.assertEqual(self.ask("DELETE", "/account", token=self.bilal["token"]).status_code, 204)
        self.assertEqual(self.app.users.count_documents({"deviceTokens": "phone"}), 0)
        self.assertEqual(self.nudge(self.amina, self.bilal, "asr").status_code, 403)
        self.assertEqual(self.sent, [])


class TheOrder(Friends):
    def test_streak_then_prayers_today_then_something_fixed(self):
        me = self.person("Me")
        today = self.stop_clock(14, VIRGINIA)
        yesterday = (Clock.stopped - timedelta(days=1)).date().isoformat()
        people = {name: self.person(name) for name in ("Zaid", "Yusuf", "Amina", "Bilal")}
        for who in people.values():
            self.befriend(who, me)
        self.mark(people["Bilal"], **{yesterday: ["fajr"], today: ["fajr"]})
        self.mark(people["Yusuf"], **{today: ALL[:3]})
        for name in ("Zaid", "Amina"):
            self.mark(people[name], **{today: ["isha"]})
        friends = [f["username"] for f in self.ask("GET", "/friends", token=me["token"]).json()["friends"]]
        fixed = sorted(people[name]["username"] for name in ("Zaid", "Amina"))
        self.assertEqual(friends, [people["Bilal"]["username"], people["Yusuf"]["username"], *fixed])


class WhereSomeoneIs(Friends):
    """Someone who signed up by email in 1.3 and never logged in since. That app sends all
    its days after every mark, and never where it is."""

    def setUp(self):
        super().setUp()
        self.amina, self.bilal = self.person("Amina", offset=None), self.person("Bilal")
        self.befriend(self.amina, self.bilal)
        self.days = {}

    def tap(self, day, **marks):
        """One tap in the app: tap(day, fard="fajr") or tap(day, sunnah="fajr")."""
        rec = self.days.setdefault(day, {"fard": [], "sunnah": [], "witr": False})
        for kind, prayer in marks.items():
            rec[kind] = rec[kind] + [prayer]

    def send(self):
        r = self.ask("PUT", "/records", {"records": self.days}, self.amina["token"])
        self.assertEqual(r.status_code, 200)

    def tap_and_send(self, hour, offset, minute=0, **marks):
        day = self.stop_clock(hour, offset, minute)
        self.tap(day, **marks)
        self.send()
        return day

    def their_today(self):
        return self.friend(self.amina, self.bilal)["today"]

    def later(self, hour, offset):
        """The same place on the day after."""
        Clock.stopped += timedelta(days=1)
        there = Clock.stopped.astimezone(timezone(timedelta(minutes=offset)))
        Clock.stopped = there.replace(hour=hour)
        return Clock.stopped.date().isoformat()

    def saved(self):
        return self.ask("GET", "/me", token=self.amina["token"]).json()["tzOffset"]

    def test_a_day_that_has_not_begun_in_utc(self):
        """Fajr at half past four in Karachi: it can't be UTC there."""
        today = self.tap_and_send(4, KARACHI, fard="fajr")
        self.assertNotEqual(Clock.now(timezone.utc).date().isoformat(), today)
        self.assertEqual(self.their_today(), today)
        self.assertEqual(self.friend(self.amina, self.bilal)["completedToday"], ["fajr"])
        tomorrow = self.later(5, KARACHI)
        self.assertEqual(self.their_today(), tomorrow, "without a mark that day")
        self.assertIsNone(self.saved(), "it is still not known, so 1.5 sends it")

    def test_a_sunnah_prayer_late_in_the_evening(self):
        """Twenty to ten at night in Virginia is the next day in UTC."""
        self.tap_and_send(13, VIRGINIA, 40, fard="fajr")
        day = self.later(21, VIRGINIA)
        self.tap(day, fard="isha")
        self.send()
        self.tap(day, sunnah="isha")
        self.send()
        self.assertEqual(self.their_today(), day)
        self.assertEqual(self.friend(self.amina, self.bilal)["completedToday"], ["isha"])
        next_day = self.later(21, VIRGINIA)
        self.assertEqual(self.their_today(), next_day, "without a mark that day")

    def test_the_first_mark_of_an_account(self):
        day = self.tap_and_send(21, VIRGINIA, 40, fard="isha")
        self.assertEqual(self.their_today(), day)
        next_day = self.later(21, VIRGINIA)
        self.assertEqual(self.their_today(), next_day)

    def known(self):
        user = self.user(self.amina)
        return user.get("tzAtLeast"), user.get("tzAtMost")

    def assert_nothing_learned(self, before):
        self.assertEqual(self.known(), before)
        self.assertEqual(self.app.likely_offset(self.user(self.amina)), 0)

    def test_yesterday_changed_after_midnight_says_nothing(self):
        """In London at half past midnight, or in Virginia in the evening? Nobody knows."""
        self.tap_and_send(13, LONDON, fard="fajr")
        yesterday, before = Clock.stopped.date().isoformat(), self.known()
        self.later(0, LONDON)
        self.tap(yesterday, fard="isha")
        self.send()
        self.assert_nothing_learned(before)

    def test_a_sunnah_mark_that_waited_for_the_internet_says_nothing(self):
        self.tap_and_send(13, LONDON, fard="fajr")
        yesterday, before = Clock.stopped.date().isoformat(), self.known()
        self.tap(yesterday, sunnah="isha")      # not sent: no internet
        self.later(7, LONDON)
        self.tap(yesterday, fard="isha")        # the next morning, in History
        self.send()
        self.assert_nothing_learned(before)

    def test_a_first_mark_that_waited_says_nothing(self):
        day = self.stop_clock(13, LONDON)
        self.tap(day, fard="fajr")
        self.later(7, LONDON)
        self.tap(day, fard="isha")
        self.send()
        self.assert_nothing_learned((-720, 840))

    def test_a_journey(self):
        """From Karachi to Virginia: what was true there no longer counts."""
        self.tap_and_send(4, KARACHI, 40, fard="fajr")
        self.assertGreater(self.app.likely_offset(self.user(self.amina)), 0)
        day = self.later(21, VIRGINIA)
        self.tap(day, fard="isha")
        self.send()
        self.tap(day, sunnah="isha")
        self.send()
        self.assertEqual(self.their_today(), day)

    def test_a_phone_with_a_wrong_clock(self):
        self.stop_clock(13, LONDON)
        for day in ((Clock.stopped + timedelta(days=9)).date().isoformat(), "not-a-day"):
            self.days = {}
            self.tap(day, fard="fajr")
            self.send()
        self.assert_nothing_learned((None, None))

    def test_updating_to_1_5_repairs_it(self):
        self.tap_and_send(22, VIRGINIA, fard="isha")
        self.assertIsNone(self.saved())
        self.ask("PUT", "/time-zone", {"tzOffset": VIRGINIA}, self.amina["token"])
        self.assertEqual(self.saved(), VIRGINIA)
        Clock.stopped = Clock.stopped.replace(minute=59)
        self.assertEqual(self.friend(self.amina, self.bilal)["completedToday"], ["isha"])
        user = self.user(self.amina)
        self.assertNotIn("tzAtLeast", user)
        self.tap_and_send(4, KARACHI, fard="fajr")
        self.assertEqual(self.app.likely_offset(self.user(self.amina)), VIRGINIA, "nothing to work out any more")

    def test_logging_in_again_in_1_3_repairs_it(self):
        self.amina["token"] = self.log_in("Amina", tzOffset=0)["token"]
        self.assertEqual(self.saved(), 0, "in London, zero is right, and now it is known")

    def test_an_evening_in_virginia(self):
        """Without knowing where they are, they still get no nudge for what they prayed."""
        self.tap_and_send(13, VIRGINIA, fard="fajr")
        day = Clock.stopped.date().isoformat()
        for prayer in ALL[1:]:
            self.tap(day, fard=prayer)
        Clock.stopped = Clock.stopped.replace(hour=20)
        self.send()
        self.assertEqual(self.nudge(self.bilal, self.amina, "isha").status_code, 400)
        self.assertNotIn("isha", self.friend(self.amina, self.bilal)["canNudge"])


if __name__ == "__main__":
    unittest.main()
