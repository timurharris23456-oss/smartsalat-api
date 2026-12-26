"""The policy on the website and the one in the app must say the same."""

import re
import unittest
from pathlib import Path

from server import ServerTest

# RELEASE DAY of app 1.5: the app has these new words already, and the website gets them
# that day. Then this can be emptied, and the two are compared as they are.
WAITING = [
    ("see which prayers you marked today and how many you prayed on each day,",
     "see which of the five daily prayers you marked, today and on past days,"),
    ("stops working after 180 days.\n• Technical data:",
     "stops working after 180 days.\n• Privacy policy: which version of this policy you accepted.\n• Technical data:"),
    (" We do not sell it, we do not use it for advertising, and the App contains no advertising or analytics trackers.",
     ""),
]

SWIFT = Path(__file__).resolve().parents[2] / "salattracker/salattracker/PrivacyPolicy.swift"


class Privacy(ServerTest):
    apple_settings = False

    def test_website_and_app_say_the_same(self):
        swift = SWIFT.read_text()
        date = re.search(r'effectiveDate = "(.*?)"', swift).group(1)
        self.assertEqual(self.app.PRIVACY_EFFECTIVE, date)
        sections = []
        for title, body in re.findall(r'\("([^"]+)",\n\s+"""\n(.*?)\n\s+"""\)', swift, re.S):
            text = "\n".join(line.strip() for line in body.replace("\\\n", "\x00").split("\n"))
            sections.append((title, re.sub(r"\x00\s*", "", text)))
        self.assertGreater(len(sections), 8)
        website = []
        for title, text in self.app.PRIVACY_SECTIONS:
            for old, new in WAITING:
                text = text.replace(old, new)
            website.append((title, text))
        self.assertEqual(website, sections)

    def test_past_days_need_the_policy_that_says_so(self):
        """Friends see past days from the version of the app's policy that has the words."""
        swift = SWIFT.read_text()
        self.assertIn("today and on past days", swift)
        self.assertEqual(int(re.search(r"currentVersion = (\d+)", swift).group(1)), self.app.PAST_DAYS_POLICY)

    def test_the_page(self):
        page = self.ask("GET", "/privacy")
        self.assertEqual(page.status_code, 200)
        self.assertIn("<li><strong>Email address:</strong> used to log you in", page.text)
        self.assertEqual(page.text.count('<a href="mailto:support@smartsalat.app">'), 2)
        self.assertNotIn("gmail", page.text)
        self.assertIn(self.app.OPERATOR_NAME, self.app.PRIVACY_SECTIONS[0][1])
        self.assertNotIn("•", page.text)
        for service in ("Render", "MongoDB Atlas", "Resend", "Apple"):
            self.assertIn(f"<strong>{service}:</strong>", page.text)

    def test_the_support_page(self):
        page = self.ask("GET", "/support")
        self.assertEqual(page.status_code, 200)
        self.assertIn('<a href="mailto:support@smartsalat.app?subject=SmartSalat%20Support">support@smartsalat.app</a>', page.text)
        self.assertIn("Contact: support@smartsalat.app", page.text)
        self.assertNotIn("gmail", page.text)


if __name__ == "__main__":
    unittest.main()
