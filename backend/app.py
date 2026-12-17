"""
SmartSalat API — username/password accounts, per-account prayer-record sync, and
friends (via a unique 6-digit friend code). Passwords are bcrypt-hashed; sessions
are opaque bearer tokens. Backed by MongoDB.

Run:
  export MONGODB_URI="mongodb+srv://…"
  uvicorn app:app --host 0.0.0.0 --port 8000
"""

import hashlib
import os
import random
import re
import secrets
import time
from collections import defaultdict, deque
from datetime import date, datetime, timedelta, timezone

import bcrypt
import httpx
import jwt
from fastapi import Depends, FastAPI, Header, HTTPException, Request
from fastapi.responses import HTMLResponse
from pydantic import BaseModel
from pymongo import MongoClient, ReplaceOne
from pymongo.errors import DuplicateKeyError

SUPPORT_EMAIL = "timurharris23456@gmail.com"
OPERATOR_NAME = "Roya Qaemi"
SESSION_TTL_DAYS = 180

PRAYERS = ["fajr", "dhuhr", "asr", "maghrib", "isha"]
PRAYER_NAMES = {p: p.capitalize() for p in PRAYERS}
MONTH_RE = re.compile(r"^\d{4}-\d{2}$")

# Usernames: 3–12 chars, lowercase letters, numbers, underscore, period.
# Enforced for new sign-ups and renames; pre-existing names that don't match
# keep working (login never re-validates the format) but are prompted to pick a
# conforming name on next app open.
USERNAME_RE = re.compile(r"^[a-z0-9_.]{3,12}$")
USERNAME_RULE = "3–12 characters: lowercase letters, numbers, underscore or period."
RENAME_COOLDOWN_DAYS = 30

# Email + display name (new identity model). The username stays as a hidden
# internal id; the display name is what other users see and need not be unique.
EMAIL_RE = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")
DISPLAY_NAME_RE = re.compile(r"^[A-Za-z0-9 ]{2,20}$")
DISPLAY_NAME_RULE = "2–20 characters: letters, numbers and spaces."
MIN_PASSWORD = 8                 # new sign-ups / password changes (old ones grandfathered)
CODE_TTL_MINUTES = 10
CODE_MAX_TRIES = 5
RESEND_COOLDOWN_SECS = 60

# Email delivery (Resend). The API key + from-address live in Render env vars,
# never in the repo. Codes are returned in the API response ONLY for local test
# accounts (@zzz.test) when DEV_ECHO_CODES=true, and never for password resets.
RESEND_API_KEY = os.environ.get("RESEND_API_KEY", "")
EMAIL_FROM = os.environ.get("EMAIL_FROM", "SmartSalat <no-reply@smartsalat.app>")
DEV_ECHO_CODES = os.environ.get("DEV_ECHO_CODES") == "true"
TEST_EMAIL_SUFFIX = "@zzz.test"

client = MongoClient(os.environ["MONGODB_URI"])
db = client[os.environ.get("MONGODB_DB", "smartsalat")]
users = db["users"]
sessions = db["sessions"]
records_col = db["prayer_records"]
reports_col = db["reports"]
nudges_col = db["nudges"]
# After a rename, the old username is reserved here for a cooldown period so
# nobody else can grab it. A TTL index frees it when the reservation ends.
reservations = db["username_reservations"]
# Pending email-verification codes (sign-up, password reset, add-email).
verifications = db["verifications"]

# Friend codes must be unique among users that have one.
users.create_index(
    "friendCode",
    unique=True,
    partialFilterExpression={"friendCode": {"$type": "string"}},
)
# Email is unique among accounts that have one (sparse — old users have none).
users.create_index(
    "email",
    unique=True,
    partialFilterExpression={"email": {"$type": "string"}},
)
# Bearer tokens expire so a leaked session can't be used forever.
sessions.create_index("createdAt", expireAfterSeconds=SESSION_TTL_DAYS * 24 * 60 * 60)
# Nudges are only needed for same-day de-duplication; expire them after 2 days.
nudges_col.create_index("createdAt", expireAfterSeconds=2 * 24 * 60 * 60)
# Username reservations free themselves when their expiry passes.
reservations.create_index("expiresAt", expireAfterSeconds=0)
# Verification codes expire automatically once past their expiry.
verifications.create_index("expiresAt", expireAfterSeconds=0)


# -------------------------------------------------------- Push notifications

APNS_KEY = os.environ.get("APNS_KEY", "").replace("\\n", "\n")
APNS_KEY_ID = os.environ.get("APNS_KEY_ID", "")
APNS_TEAM_ID = os.environ.get("APNS_TEAM_ID", "")
APNS_BUNDLE_ID = os.environ.get("APNS_BUNDLE_ID", "timurmirabi.salattracker")
APNS_HOST = os.environ.get("APNS_HOST", "https://api.push.apple.com")

_apns_jwt_cache: dict = {"token": None, "iat": 0.0}


def apns_configured() -> bool:
    return bool(APNS_KEY and APNS_KEY_ID and APNS_TEAM_ID)


def _apns_auth_token() -> str:
    """A cached ES256 JWT for APNs token-based auth (valid < 1h)."""
    now = time.time()
    if _apns_jwt_cache["token"] and now - _apns_jwt_cache["iat"] < 3000:
        return _apns_jwt_cache["token"]
    token = jwt.encode(
        {"iss": APNS_TEAM_ID, "iat": int(now)},
        APNS_KEY,
        algorithm="ES256",
        headers={"kid": APNS_KEY_ID},
    )
    _apns_jwt_cache.update(token=token, iat=now)
    return token


def send_push(tokens: list[str], title: str, body: str) -> int:
    """Send an alert to each device token. Returns how many were delivered, and
    prunes tokens APNs reports as dead. No-op until APNs env vars are set."""
    if not apns_configured() or not tokens:
        return 0
    payload = {"aps": {"alert": {"title": title, "body": body}, "sound": "default"}}
    headers = {
        "authorization": f"bearer {_apns_auth_token()}",
        "apns-topic": APNS_BUNDLE_ID,
        "apns-push-type": "alert",
    }
    delivered = 0
    dead: list[str] = []
    try:
        with httpx.Client(http2=True, timeout=10) as http:
            for tok in tokens:
                try:
                    r = http.post(f"{APNS_HOST}/3/device/{tok}", json=payload, headers=headers)
                    if r.status_code == 200:
                        delivered += 1
                    elif r.status_code in (400, 410):
                        dead.append(tok)  # BadDeviceToken / Unregistered
                except Exception:
                    pass
    except Exception:
        return delivered
    if dead:
        users.update_many({}, {"$pull": {"deviceTokens": {"$in": dead}}})
    return delivered

app = FastAPI(title="SmartSalat API")


class Credentials(BaseModel):
    username: str
    password: str
    tzOffset: int = 0   # the client's minutes-from-UTC, so "today" is computed in the user's local time


class Day(BaseModel):
    fard: list[str] = []
    sunnah: list[str] = []
    witr: bool = False


class RecordsBody(BaseModel):
    records: dict[str, Day]


class AddFriendBody(BaseModel):
    code: str


class RespondBody(BaseModel):
    username: str


class AvatarBody(BaseModel):
    avatar: str   # a base64-encoded JPEG (small, square); the app resizes before upload


class ReportBody(BaseModel):
    username: str
    reason: str = ""


class DeviceTokenBody(BaseModel):
    token: str


class NudgeBody(BaseModel):
    username: str
    prayer: str


class PrivacyBody(BaseModel):
    mode: str


class UsernameBody(BaseModel):
    newUsername: str


class SignupStartBody(BaseModel):
    email: str
    password: str


class VerifyBody(BaseModel):
    email: str
    code: str


class ResendBody(BaseModel):
    email: str
    purpose: str   # "signup" or "reset"


class DisplayNameBody(BaseModel):
    displayName: str


class AuthLoginBody(BaseModel):
    identifier: str          # email or username
    password: str
    tzOffset: int = 0


class ForgotBody(BaseModel):
    email: str


class ResetBody(BaseModel):
    email: str
    code: str
    newPassword: str


class ChangePasswordBody(BaseModel):
    currentPassword: str
    newPassword: str


class EmailStartBody(BaseModel):
    email: str


class EmailVerifyBody(BaseModel):
    code: str


# Friend-privacy modes. "full" = friends see today's prayers, profile calendar,
# and can nudge (the original behavior). "streak_only" = friends see only the
# streak number. Absence of the field is treated as "full".
FRIEND_PRIVACY_MODES = {"full", "streak_only"}


def friend_privacy(user_doc: dict) -> str:
    """The user's friend-privacy mode, defaulting to 'full' when unset."""
    return user_doc.get("friendPrivacy") or "full"


# Reject oversized avatars (base64 chars). ~256px JPEG is well under this.
MAX_AVATAR_CHARS = 400_000


# ------------------------------------------------------------------ Helpers

# In-memory sliding-window rate limiting. Per-process, which is fine for the
# single free-tier instance; it fails open for clients we can't identify.
_rate_buckets: dict[str, deque] = defaultdict(deque)


def _client_ip(request: Request) -> str:
    forwarded = request.headers.get("x-forwarded-for")
    if forwarded:
        return forwarded.split(",")[0].strip()
    return request.client.host if request.client else "unknown"


def rate_limit(request: Request, name: str, max_hits: int, window_secs: int) -> None:
    ip = _client_ip(request)
    if ip == "unknown":
        return
    key = f"{name}:{ip}"
    now = time.monotonic()
    bucket = _rate_buckets[key]
    while bucket and bucket[0] <= now - window_secs:
        bucket.popleft()
    if len(bucket) >= max_hits:
        raise HTTPException(status_code=429, detail="Too many attempts — please wait a minute and try again.")
    bucket.append(now)


def current_user(authorization: str = Header(default="")) -> str:
    if not authorization.startswith("Bearer "):
        raise HTTPException(status_code=401, detail="Not signed in")
    token = authorization.split(" ", 1)[1]
    session = sessions.find_one({"_id": token})
    if not session:
        raise HTTPException(status_code=401, detail="Session expired — sign in again")
    return session["username"]


def new_friend_code() -> str:
    """A random 6-digit code not already assigned to another user."""
    for _ in range(25):
        code = str(random.randint(100000, 999999))
        if not users.find_one({"friendCode": code}):
            return code
    raise HTTPException(status_code=500, detail="Could not allocate a friend code")


def local_today(tz_offset_minutes: int):
    """The user's current local date, given their minutes-from-UTC offset."""
    return (datetime.now(timezone.utc) + timedelta(minutes=tz_offset_minutes)).date()


def username_conflict(name: str) -> str | None:
    """None if the name is free to claim; otherwise a user-facing reason. A name
    is unavailable if a user has it, or it's an unexpired reservation."""
    if users.find_one({"_id": name}):
        return "That username is taken"
    if reservations.find_one({"_id": name, "expiresAt": {"$gt": datetime.now(timezone.utc)}}):
        return "This username isn't available"
    return None


# ---------------------------------------------------- Email identity helpers

def normalize_email(raw: str) -> str:
    return raw.strip().lower()


def display_name_of(user_doc: dict) -> str:
    """What other users see — the display name, falling back to the username
    (so friends added before display names existed still show a name)."""
    return (user_doc.get("displayName") or user_doc.get("_id") or "").strip() or user_doc.get("_id", "")


def new_username() -> str:
    """Allocate a hidden internal account id for a new (email) user."""
    for _ in range(25):
        candidate = "u" + secrets.token_hex(5)   # 'u' + 10 hex chars
        if not users.find_one({"_id": candidate}):
            return candidate
    raise HTTPException(status_code=500, detail="Could not allocate an account id")


def issue_session(username: str) -> str:
    token = secrets.token_urlsafe(24)
    sessions.insert_one({"_id": token, "username": username, "createdAt": datetime.now(timezone.utc)})
    return token


def _new_code() -> str:
    return f"{secrets.randbelow(1_000_000):06d}"


def _hash_code(code: str, email: str) -> str:
    return hashlib.sha256(f"{code}:{email.lower()}".encode()).hexdigest()


def _should_echo(email: str, purpose: str) -> bool:
    """Codes are only ever returned in the API for local test accounts, and never
    for password resets."""
    return DEV_ECHO_CODES and purpose != "reset" and email.endswith(TEST_EMAIL_SUFFIX)


def send_code_email(email: str, code: str, purpose: str) -> bool:
    """Deliver a verification code. Returns True when it was handled by dev-echo
    (the caller may include it in the response); otherwise it was emailed via
    Resend. Raises if email isn't configured and echo doesn't apply."""
    if _should_echo(email, purpose):
        return True
    if not RESEND_API_KEY:
        raise HTTPException(status_code=503, detail="Email isn't available right now. Please try again later.")
    body = (f"Your SmartSalat verification code is {code}. "
            f"It expires in {CODE_TTL_MINUTES} minutes.\n\n"
            f"If you didn't request this, you can safely ignore this email.")
    try:
        with httpx.Client(timeout=10) as http:
            r = http.post(
                "https://api.resend.com/emails",
                headers={"Authorization": f"Bearer {RESEND_API_KEY}",
                         "Content-Type": "application/json"},
                json={"from": EMAIL_FROM, "to": [email],
                      "subject": f"Your SmartSalat code is {code}", "text": body},
            )
        if r.status_code >= 400:
            raise HTTPException(status_code=502, detail="Couldn't send the email. Please try again.")
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(status_code=502, detail="Couldn't send the email. Please try again.")
    return False


def start_verification(vid: str, email: str, purpose: str, extra: dict) -> tuple[str, bool]:
    """Create/replace a pending verification, enforcing the 60s resend window,
    and deliver the code. Returns (code, echoed)."""
    now = datetime.now(timezone.utc)
    existing = verifications.find_one({"_id": vid})
    if existing:
        last = existing.get("lastSentAt")
        if last is not None:
            if last.tzinfo is None:
                last = last.replace(tzinfo=timezone.utc)
            if (now - last).total_seconds() < RESEND_COOLDOWN_SECS:
                raise HTTPException(status_code=429, detail="Please wait a minute before requesting another code.")
    code = _new_code()
    doc = {
        "_id": vid, "email": email, "purpose": purpose,
        "codeHash": _hash_code(code, email),
        "tries": 0,
        "expiresAt": now + timedelta(minutes=CODE_TTL_MINUTES),
        "lastSentAt": now, "createdAt": now,
    }
    doc.update(extra)
    verifications.replace_one({"_id": vid}, doc, upsert=True)
    echoed = send_code_email(email, code, purpose)
    return code, echoed


def consume_verification(vid: str, email: str, code: str) -> dict:
    """Validate a submitted code against a pending verification. On success the
    verification is deleted and the stored doc returned; otherwise raises."""
    now = datetime.now(timezone.utc)
    v = verifications.find_one({"_id": vid})
    if not v:
        raise HTTPException(status_code=400, detail="That code has expired. Request a new one.")
    exp = v.get("expiresAt")
    if exp is not None and exp.tzinfo is None:
        exp = exp.replace(tzinfo=timezone.utc)
    if exp is not None and now >= exp:
        verifications.delete_one({"_id": vid})
        raise HTTPException(status_code=400, detail="That code has expired. Request a new one.")
    if v.get("tries", 0) >= CODE_MAX_TRIES:
        raise HTTPException(status_code=429, detail="Too many attempts. Request a new code.")
    if _hash_code(code.strip(), email) != v.get("codeHash"):
        verifications.update_one({"_id": vid}, {"$inc": {"tries": 1}})
        raise HTTPException(status_code=400, detail="Incorrect code.")
    verifications.delete_one({"_id": vid})
    return v


def streak_from_records(day_records: dict, today) -> int:
    """Consecutive days ending on `today` (the user's local date) with >=1 fard."""
    counting = {d for d, r in day_records.items() if len(r.get("fard", [])) >= 1}
    day = today
    if day.isoformat() not in counting:
        day -= timedelta(days=1)
    streak = 0
    while day.isoformat() in counting:
        streak += 1
        day -= timedelta(days=1)
    return streak


# --------------------------------------------------------------------- Auth

@app.get("/health")
def health():
    return {"ok": True, "version": "16-announcement"}


@app.get("/app-config")
def app_config():
    """Client update gate. Read from env vars at request time so the thresholds
    can be changed in Render without a code deploy. minVersion defaults to "1.0"
    so nothing is blocked until it's raised."""
    return {
        "minVersion": os.environ.get("APP_MIN_VERSION", "1.0"),
        "latestVersion": os.environ.get("APP_LATEST_VERSION", "1.3"),
        "updateUrl": os.environ.get("APP_UPDATE_URL",
                                    "https://apps.apple.com/app/id6792150403"),
    }


@app.get("/announcement")
def announcement():
    """A one-time in-app announcement, controlled entirely from Render env vars
    (read at request time, so changing them needs no deploy). The app shows the
    popup once per `id` per device. If ANNOUNCEMENT_ID is empty, no announcement
    is returned (the app shows nothing). `\\n` in the message becomes a line
    break so multi-line messages can be written on one env-var line."""
    ann_id = os.environ.get("ANNOUNCEMENT_ID", "").strip()
    if not ann_id:
        return {}
    return {
        "id": ann_id,
        "title": os.environ.get("ANNOUNCEMENT_TITLE", ""),
        "message": os.environ.get("ANNOUNCEMENT_MESSAGE", "").replace("\\n", "\n"),
        "buttonText": os.environ.get("ANNOUNCEMENT_BUTTON", ""),
        "link": os.environ.get("ANNOUNCEMENT_LINK", ""),
    }


# ------------------------------------------------------------- Public pages

_PAGE_CSS = """
  :root { color-scheme: light dark; }
  * { box-sizing: border-box; }
  body {
    margin: 0; padding: 2.5rem 1.25rem;
    font: 17px/1.6 -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
    color: #1c1c1e; background: #f7f7f8;
    display: flex; justify-content: center;
  }
  .wrap { max-width: 640px; width: 100%; }
  h1 { font-size: 1.9rem; margin: 0 0 .25rem; }
  .sub { color: #6b6b70; margin: 0 0 2rem; }
  h2 { font-size: 1.15rem; margin: 2rem 0 .5rem; }
  a { color: #1c7c54; }
  .card { background: #fff; border: 1px solid #e5e5e7; border-radius: 14px; padding: 1.1rem 1.25rem; margin: 1rem 0; }
  .card ul { margin: 0; padding-left: 1.2rem; }
  .card li { margin: .35rem 0; }
  .q { font-weight: 600; margin: 1rem 0 .2rem; }
  .q:first-child { margin-top: 0; }
  footer { color: #9a9a9f; font-size: .85rem; margin-top: 2.5rem; }
  @media (prefers-color-scheme: dark) {
    body { color: #ececf0; background: #0f0f10; }
    .sub { color: #9a9a9f; }
    .card { background: #1b1b1d; border-color: #2c2c2e; }
    a { color: #57d9a3; }
  }
"""


def _html_page(title: str, body: str) -> str:
    return (
        '<!doctype html>\n<html lang="en">\n<head>\n<meta charset="utf-8">\n'
        '<meta name="viewport" content="width=device-width, initial-scale=1">\n'
        f"<title>{title}</title>\n<style>{_PAGE_CSS}</style>\n</head>\n"
        f'<body>\n  <div class="wrap">\n{body}\n  </div>\n</body>\n</html>'
    )


SUPPORT_BODY = f"""    <h1>SmartSalat Support</h1>
    <p class="sub">Track your daily prayers, prayer times, Qibla, and streaks with friends.</p>

    <div class="card">
      <p style="margin:0 0 .4rem"><strong>Need help?</strong> Email us and we'll get back to you, usually within 2&ndash;3 days.</p>
      <p style="margin:0"><a href="mailto:{SUPPORT_EMAIL}?subject=SmartSalat%20Support">{SUPPORT_EMAIL}</a></p>
    </div>

    <h2>Frequently asked questions</h2>
    <div class="card">
      <p class="q">How do I mark a prayer as prayed?</p>
      <p style="margin:0">On the home screen, tap a prayer to mark it complete. Your streak counts any day you pray at least one fard prayer.</p>

      <p class="q">Why don't my prayer times match another app?</p>
      <p style="margin:0">Times are calculated from your device's location. Make sure location access is enabled in Settings so the app can pinpoint your area.</p>

      <p class="q">How do I add a friend?</p>
      <p style="margin:0">Open Settings to find your friend code, share it, and enter a friend's code to send them a request. They accept, and you'll see each other's streaks.</p>

      <p class="q">How do I delete my account?</p>
      <p style="margin:0">Open Settings and tap "Delete Account". This permanently removes your account, prayer history, and friends.</p>

      <p class="q">Is my data private?</p>
      <p style="margin:0">Yes. We collect only what's needed to sync your account and connect you with friends you choose. See our <a href="/privacy">Privacy Policy</a>.</p>
    </div>

    <footer>SmartSalat &middot; Contact: {SUPPORT_EMAIL}</footer>"""


@app.get("/support", response_class=HTMLResponse)
def support():
    return _html_page("SmartSalat — Support", SUPPORT_BODY)


PRIVACY_EFFECTIVE = "July 11, 2026"

PRIVACY_SECTIONS = [
    ("Overview",
     'SmartSalat ("the App", "we", "us") helps you track your daily prayers, view '
     "prayer times, find the Qibla direction, and share prayer streaks with friends. "
     "This Privacy Policy explains what information the App collects, how it is used, "
     "and the choices you have. By creating an account or using the App, you agree to "
     f"this policy. The App is operated by {OPERATOR_NAME}."),
    ("Information You Provide",
     "<ul><li><strong>Account details:</strong> a username and password you choose. Your "
     "password is stored only as a secure cryptographic hash (bcrypt) — we never store or "
     "see your actual password.</li>"
     "<li><strong>Prayer activity:</strong> the prayers you mark as completed (Fard, Sunnah, "
     "and Witr) and the streaks calculated from them.</li>"
     "<li><strong>Friends:</strong> a friend code generated for your account, and the friend "
     "connections and friend requests you create.</li></ul>"),
    ("Information Collected Automatically",
     "<ul><li><strong>Location:</strong> with your permission, the App uses your device's "
     "location to calculate accurate prayer times and the Qibla direction. Your location is "
     "used and stored only on your device — it is NOT sent to or stored on our servers. You "
     "may instead choose a city manually, or decline location access.</li>"
     "<li><strong>Notifications:</strong> if you allow them, prayer-time reminders are "
     "scheduled locally on your device. No data is sent to us to deliver them.</li>"
     "<li><strong>Session token:</strong> when you sign in, a session token is stored on your "
     "device so you stay signed in.</li></ul>"),
    ("How We Use Your Information",
     "We use your information only to provide the App's features: to track your prayers and "
     "streaks, sync your data across your devices through your account, calculate prayer times "
     "and Qibla direction, send the prayer-time notifications you enable, and let your friends "
     "see your streak. We do not use your information for advertising."),
    ("How Your Information Is Shared",
     "<ul><li><strong>With friends:</strong> people you connect with can see your username, "
     "your current streak, and which prayers you have completed today.</li>"
     "<li><strong>Service providers:</strong> your account and prayer data are stored using "
     "MongoDB Atlas (database) and our server is hosted on Render. These providers process data "
     "solely on our behalf to operate the App.</li>"
     "<li>We do NOT sell your data, and the App contains no third-party advertising or analytics "
     "trackers.</li>"
     "<li>We may disclose information if required by law.</li></ul>"),
    ("Data Storage & Security",
     "Your account and prayer data are stored on our backend; other data (such as your saved "
     "location and session token) is stored locally on your device. Passwords are hashed with "
     "bcrypt, and data is transmitted over encrypted HTTPS connections. No method of storage or "
     "transmission is 100% secure, but we take reasonable measures to protect your information."),
    ("Your Choices & Data Deletion",
     "<ul><li>You can turn location and notification permissions on or off at any time in iOS "
     "Settings.</li>"
     "<li>You can permanently delete your account and all associated data at any time from within "
     'the App: open Settings and tap "Delete Account". This immediately removes your account, '
     "prayer records, friend connections, and session from our servers.</li>"
     f'<li>You may also request deletion by contacting us at <a href="mailto:{SUPPORT_EMAIL}">{SUPPORT_EMAIL}</a>.</li></ul>'),
    ("Children's Privacy",
     "The App is not directed to children under 13, and we do not knowingly collect personal "
     "information from children under 13. If you believe a child has provided us information, "
     "please contact us and we will delete it."),
    ("Changes to This Policy",
     "We may update this Privacy Policy from time to time. Changes take effect when posted, and "
     "material changes will require you to accept the updated policy before continuing to use the App."),
    ("Contact",
     "If you have any questions about this Privacy Policy or your data, contact us at "
     f'<a href="mailto:{SUPPORT_EMAIL}">{SUPPORT_EMAIL}</a>.'),
]


@app.get("/privacy", response_class=HTMLResponse)
def privacy():
    parts = [
        "    <h1>Privacy Policy</h1>",
        f'    <p class="sub">SmartSalat &middot; Effective {PRIVACY_EFFECTIVE}</p>',
    ]
    for title, html in PRIVACY_SECTIONS:
        parts.append(f'    <h2>{title}</h2>\n    <div class="card">{html}</div>')
    parts.append(f"    <footer>Operated by {OPERATOR_NAME} &middot; {SUPPORT_EMAIL}</footer>")
    return _html_page("SmartSalat — Privacy Policy", "\n".join(parts))


@app.post("/register", status_code=201)
def register(creds: Credentials, request: Request):
    rate_limit(request, "register", max_hits=5, window_secs=300)
    username = creds.username.strip().lower()
    if not USERNAME_RE.match(username):
        raise HTTPException(status_code=400, detail=USERNAME_RULE)
    if len(creds.password) < 6:
        raise HTTPException(status_code=400, detail="Password must be at least 6 characters")
    if conflict := username_conflict(username):
        raise HTTPException(status_code=409, detail=conflict)
    friend_code = new_friend_code()
    users.insert_one({
        "_id": username,
        "passwordHash": bcrypt.hashpw(creds.password.encode(), bcrypt.gensalt()),
        "friendCode": friend_code,
        "friends": [],
        "tzOffset": creds.tzOffset,
        "createdAt": datetime.now(timezone.utc),
    })
    return {"username": username, "friendCode": friend_code}


@app.post("/login")
def login(creds: Credentials, request: Request):
    rate_limit(request, "login", max_hits=10, window_secs=60)
    username = creds.username.strip().lower()
    user = users.find_one({"_id": username})
    if not user or not bcrypt.checkpw(creds.password.encode(), user["passwordHash"]):
        raise HTTPException(status_code=401, detail="Wrong username or password")
    # Once an email is verified, the legacy username endpoint is closed: the user
    # has migrated and should sign in by email on the current app version.
    if user.get("emailVerified"):
        raise HTTPException(status_code=403,
                            detail="Please update the app and sign in with your email.")
    # Backfill a friend code for accounts created before codes existed.
    friend_code = user.get("friendCode")
    if not friend_code:
        friend_code = new_friend_code()
        users.update_one({"_id": username}, {"$set": {"friendCode": friend_code}})
    # Keep the user's timezone offset current so friend "today" is accurate.
    users.update_one({"_id": username}, {"$set": {"tzOffset": creds.tzOffset}})
    token = secrets.token_urlsafe(24)
    sessions.insert_one({
        "_id": token,
        "username": username,
        "createdAt": datetime.now(timezone.utc),
    })
    return {"token": token, "username": username, "friendCode": friend_code}


@app.post("/logout", status_code=204)
def logout(authorization: str = Header(default="")):
    if authorization.startswith("Bearer "):
        sessions.delete_one({"_id": authorization.split(" ", 1)[1]})
    return None


@app.get("/me")
def me(username: str = Depends(current_user)):
    user = users.find_one({"_id": username}) or {}
    return {
        "username": username,                       # hidden internal id
        "friendCode": user.get("friendCode", ""),
        "avatar": user.get("avatar"),
        # null when the user has never chosen — the app prompts them to pick.
        "friendPrivacy": user.get("friendPrivacy"),
        "email": user.get("email"),
        "emailVerified": bool(user.get("emailVerified")),
        "displayName": user.get("displayName"),
    }


# ----------------------------------------------------- Email auth (new flow)

@app.post("/signup/start")
def signup_start(body: SignupStartBody, request: Request):
    rate_limit(request, "signup", max_hits=5, window_secs=300)
    email = normalize_email(body.email)
    if not EMAIL_RE.match(email):
        raise HTTPException(status_code=400, detail="Enter a valid email address.")
    if len(body.password) < MIN_PASSWORD:
        raise HTTPException(status_code=400, detail=f"Password must be at least {MIN_PASSWORD} characters.")
    if users.find_one({"email": email}):
        raise HTTPException(status_code=409, detail="That email is already registered.")
    pwd_hash = bcrypt.hashpw(body.password.encode(), bcrypt.gensalt())
    code, echoed = start_verification(f"signup:{email}", email, "signup", {"passwordHash": pwd_hash})
    return {"sent": True, **({"devCode": code} if echoed else {})}


@app.post("/signup/verify")
def signup_verify(body: VerifyBody, request: Request):
    rate_limit(request, "verify", max_hits=20, window_secs=300)
    email = normalize_email(body.email)
    v = consume_verification(f"signup:{email}", email, body.code)
    if users.find_one({"email": email}):
        raise HTTPException(status_code=409, detail="That email is already registered.")
    username = new_username()
    users.insert_one({
        "_id": username,
        "email": email,
        "emailVerified": True,
        "passwordHash": v["passwordHash"],
        "friendCode": new_friend_code(),
        "friends": [],
        "tzOffset": 0,
        "createdAt": datetime.now(timezone.utc),
    })
    token = issue_session(username)
    return {"token": token, "username": username, "friendCode": users.find_one({"_id": username})["friendCode"],
            "email": email, "needsDisplayName": True}


@app.post("/verify/resend")
def verify_resend(body: ResendBody, request: Request):
    rate_limit(request, "signup", max_hits=5, window_secs=300)
    email = normalize_email(body.email)
    purpose = body.purpose.strip().lower()
    if purpose not in ("signup", "reset"):
        raise HTTPException(status_code=400, detail="Invalid request")
    existing = verifications.find_one({"_id": f"{purpose}:{email}"})
    if not existing:
        # Nothing pending (e.g. expired). For reset, stay quiet; for signup, say so.
        if purpose == "reset":
            return {"sent": True}
        raise HTTPException(status_code=400, detail="Start over — that request expired.")
    extra = {k: existing[k] for k in ("passwordHash", "username") if k in existing}
    code, echoed = start_verification(f"{purpose}:{email}", email, purpose, extra)
    return {"sent": True, **({"devCode": code} if echoed else {})}


@app.post("/display-name")
def set_display_name(body: DisplayNameBody, username: str = Depends(current_user)):
    name = " ".join(body.displayName.split())   # trim ends + collapse inner runs of spaces
    if not DISPLAY_NAME_RE.match(name):
        raise HTTPException(status_code=400, detail=DISPLAY_NAME_RULE)
    users.update_one({"_id": username}, {"$set": {"displayName": name}})
    return {"displayName": name}


@app.post("/auth/login")
def auth_login(body: AuthLoginBody, request: Request):
    rate_limit(request, "login", max_hits=10, window_secs=60)
    identifier = body.identifier.strip()
    if "@" in identifier:
        # Email login requires a verified email on the account.
        user = users.find_one({"email": normalize_email(identifier)})
        if user and not user.get("emailVerified"):
            user = None
        if not user or not bcrypt.checkpw(body.password.encode(), user["passwordHash"]):
            raise HTTPException(status_code=401, detail="Wrong email or password")
    else:
        # Username login is a one-time migration path: allowed only while the
        # account has no verified email. Once it does, the username can no longer
        # be used to sign in — they must use their email.
        user = users.find_one({"_id": identifier.lower()})
        if not user or not bcrypt.checkpw(body.password.encode(), user["passwordHash"]):
            raise HTTPException(status_code=401, detail="Wrong username or password")
        if user.get("emailVerified"):
            raise HTTPException(status_code=403, detail="Please sign in with your email.")
    username = user["_id"]
    friend_code = user.get("friendCode")
    if not friend_code:
        friend_code = new_friend_code()
        users.update_one({"_id": username}, {"$set": {"friendCode": friend_code}})
    users.update_one({"_id": username}, {"$set": {"tzOffset": body.tzOffset}})
    token = issue_session(username)
    return {
        "token": token, "username": username, "friendCode": friend_code,
        "email": user.get("email"), "emailVerified": bool(user.get("emailVerified")),
        "displayName": user.get("displayName"),
        "needsEmailSetup": not (user.get("email") and user.get("emailVerified")),
    }


@app.post("/password/forgot")
def password_forgot(body: ForgotBody, request: Request):
    rate_limit(request, "forgot", max_hits=5, window_secs=300)
    email = normalize_email(body.email)
    user = users.find_one({"email": email}) if EMAIL_RE.match(email) else None
    if user and user.get("emailVerified"):
        start_verification(f"reset:{email}", email, "reset", {"username": user["_id"]})
    # Always report success so the endpoint can't be used to probe which emails exist.
    return {"sent": True}


@app.post("/password/reset")
def password_reset(body: ResetBody):
    email = normalize_email(body.email)
    if len(body.newPassword) < MIN_PASSWORD:
        raise HTTPException(status_code=400, detail=f"Password must be at least {MIN_PASSWORD} characters.")
    v = consume_verification(f"reset:{email}", email, body.code)
    username = v.get("username")
    if not username or not users.find_one({"_id": username}):
        raise HTTPException(status_code=400, detail="That request is no longer valid.")
    users.update_one({"_id": username},
                     {"$set": {"passwordHash": bcrypt.hashpw(body.newPassword.encode(), bcrypt.gensalt())}})
    sessions.delete_many({"username": username})   # sign out everywhere; require fresh login
    return {"ok": True}


@app.put("/password")
def change_password(body: ChangePasswordBody, username: str = Depends(current_user)):
    user = users.find_one({"_id": username}) or {}
    if not bcrypt.checkpw(body.currentPassword.encode(), user.get("passwordHash", b"")):
        raise HTTPException(status_code=401, detail="Current password is incorrect.")
    if len(body.newPassword) < MIN_PASSWORD:
        raise HTTPException(status_code=400, detail=f"Password must be at least {MIN_PASSWORD} characters.")
    users.update_one({"_id": username},
                     {"$set": {"passwordHash": bcrypt.hashpw(body.newPassword.encode(), bcrypt.gensalt())}})
    return {"ok": True}


@app.post("/email/start")
def email_start(body: EmailStartBody, request: Request, username: str = Depends(current_user)):
    """Existing (username-only) users attach + verify an email to their account."""
    rate_limit(request, "signup", max_hits=5, window_secs=300)
    email = normalize_email(body.email)
    if not EMAIL_RE.match(email):
        raise HTTPException(status_code=400, detail="Enter a valid email address.")
    other = users.find_one({"email": email})
    if other and other["_id"] != username:
        raise HTTPException(status_code=409, detail="That email is already registered.")
    code, echoed = start_verification(f"email:{username}", email, "email", {"username": username})
    return {"sent": True, **({"devCode": code} if echoed else {})}


@app.post("/email/verify")
def email_verify(body: EmailVerifyBody, username: str = Depends(current_user)):
    vid = f"email:{username}"
    v = verifications.find_one({"_id": vid})
    if not v:
        raise HTTPException(status_code=400, detail="That code has expired. Request a new one.")
    email = v["email"]
    other = users.find_one({"email": email})
    if other and other["_id"] != username:
        verifications.delete_one({"_id": vid})
        raise HTTPException(status_code=409, detail="That email is already registered.")
    consume_verification(vid, email, body.code)
    users.update_one({"_id": username}, {"$set": {"email": email, "emailVerified": True}})
    return {"email": email, "emailVerified": True}


@app.put("/privacy")
def set_privacy(body: PrivacyBody, username: str = Depends(current_user)):
    """Set the user's friend-privacy mode ('full' or 'streak_only')."""
    mode = body.mode.strip().lower()
    if mode not in FRIEND_PRIVACY_MODES:
        raise HTTPException(status_code=400, detail="Invalid privacy mode")
    users.update_one({"_id": username}, {"$set": {"friendPrivacy": mode}})
    return {"friendPrivacy": mode}


@app.get("/username-available")
def username_available(username: str, caller: str = Depends(current_user)):
    """Live availability check for the rename UI."""
    name = username.strip().lower()
    if name == caller:
        return {"available": False, "reason": "This is already your username"}
    if not USERNAME_RE.match(name):
        return {"available": False, "reason": USERNAME_RULE}
    if conflict := username_conflict(name):
        return {"available": False, "reason": conflict}
    return {"available": True, "reason": None}


@app.put("/username")
def change_username(body: UsernameBody, username: str = Depends(current_user)):
    """Rename the account. Validates the new name, enforces a 30-day cooldown,
    renames every reference atomically, reserves the old name, and returns a
    fresh auth token (the old one is invalidated)."""
    new = body.newUsername.strip().lower()
    if new == username:
        raise HTTPException(status_code=400, detail="That's already your username")
    if not USERNAME_RE.match(new):
        raise HTTPException(status_code=400, detail=USERNAME_RULE)

    user = users.find_one({"_id": username})
    if not user:
        raise HTTPException(status_code=404, detail="No such user")

    # A "forced" rename is one away from a name that no longer satisfies the rule
    # (e.g. the allowed length shrank). It bypasses the 30-day cooldown and does
    # not start one — the user shouldn't be penalised for a required change.
    forced = USERNAME_RE.match(username) is None

    # Normal renames are limited to once every 30 days.
    if not forced:
        changed_at = user.get("usernameChangedAt")
        if changed_at is not None:
            if changed_at.tzinfo is None:
                changed_at = changed_at.replace(tzinfo=timezone.utc)
            now = datetime.now(timezone.utc)
            unlock = changed_at + timedelta(days=RENAME_COOLDOWN_DAYS)
            if now < unlock:
                days = (unlock - now).days + 1
                raise HTTPException(status_code=429,
                                    detail=f"You can change your username again in {days} day(s).")

    if conflict := username_conflict(new):
        raise HTTPException(status_code=409, detail=conflict)

    now = datetime.now(timezone.utc)
    new_token = secrets.token_urlsafe(24)

    # Atomic rename: create the new identity, repoint every reference, reserve
    # the old name, delete the old identity. All-or-nothing via a transaction.
    with client.start_session() as s:
        with s.start_transaction():
            fresh = users.find_one({"_id": username}, session=s)
            if not fresh:
                raise HTTPException(status_code=404, detail="No such user")
            if users.find_one({"_id": new}, session=s):
                raise HTTPException(status_code=409, detail="That username is taken")

            new_doc = dict(fresh)
            new_doc["_id"] = new
            # A normal rename starts the cooldown; a forced one leaves the
            # existing value untouched so it doesn't start (or reset) one.
            if not forced:
                new_doc["usernameChangedAt"] = now
            # Delete the old doc first so the unique friendCode index doesn't clash.
            users.delete_one({"_id": username}, session=s)
            users.insert_one(new_doc, session=s)

            # Rename the user inside every other user's arrays.
            users.update_many({"friends": username}, {"$set": {"friends.$[e]": new}},
                              array_filters=[{"e": username}], session=s)
            users.update_many({"incomingRequests": username},
                              {"$set": {"incomingRequests.$[e]": new}},
                              array_filters=[{"e": username}], session=s)

            # Prayer records: _id and userId both embed the username — recreate.
            recs = list(records_col.find({"userId": username}, session=s))
            if recs:
                records_col.delete_many({"userId": username}, session=s)
                for r in recs:
                    r["_id"] = f"{new}:{r['date']}"
                    r["userId"] = new
                records_col.insert_many(recs, session=s)

            # Nudges: the user may be nudger or target; _id embeds both.
            nd = list(nudges_col.find({"$or": [{"nudger": username}, {"target": username}]},
                                      session=s))
            if nd:
                nudges_col.delete_many({"$or": [{"nudger": username}, {"target": username}]},
                                       session=s)
                for n in nd:
                    if n.get("nudger") == username:
                        n["nudger"] = new
                    if n.get("target") == username:
                        n["target"] = new
                    n["_id"] = f"{n['nudger']}:{n['target']}:{n['prayer']}:{n['date']}"
                nudges_col.insert_many(nd, session=s)

            # Reports (plain fields).
            reports_col.update_many({"reporter": username}, {"$set": {"reporter": new}}, session=s)
            reports_col.update_many({"reported": username}, {"$set": {"reported": new}}, session=s)

            # Invalidate old sessions; issue a fresh token for the new name.
            sessions.delete_many({"username": username}, session=s)
            sessions.insert_one({"_id": new_token, "username": new, "createdAt": now}, session=s)

            # Reserve the old username for the cooldown period. A forced rename
            # skips this: the old name is itself invalid, so no one can claim it.
            if not forced:
                reservations.replace_one(
                    {"_id": username},
                    {"_id": username,
                     "expiresAt": now + timedelta(days=RENAME_COOLDOWN_DAYS),
                     "reservedFor": new},
                    upsert=True, session=s,
                )

    return {"token": new_token, "username": new, "friendCode": new_doc.get("friendCode", "")}


@app.put("/avatar")
def set_avatar(body: AvatarBody, username: str = Depends(current_user)):
    """Set or replace the user's profile picture (base64-encoded JPEG)."""
    if len(body.avatar) > MAX_AVATAR_CHARS:
        raise HTTPException(status_code=413, detail="Image is too large")
    users.update_one({"_id": username}, {"$set": {"avatar": body.avatar}})
    return {"ok": True}


@app.delete("/avatar", status_code=204)
def delete_avatar(username: str = Depends(current_user)):
    """Remove the user's profile picture."""
    users.update_one({"_id": username}, {"$unset": {"avatar": ""}})
    return None


@app.delete("/account", status_code=204)
def delete_account(username: str = Depends(current_user)):
    """Permanently delete the account and everything tied to it."""
    records_col.delete_many({"userId": username})
    sessions.delete_many({"username": username})
    # Remove this user from everyone else's friends lists and pending requests.
    users.update_many(
        {"$or": [{"friends": username}, {"incomingRequests": username}]},
        {"$pull": {"friends": username, "incomingRequests": username}},
    )
    users.delete_one({"_id": username})
    return None


# ------------------------------------------------------------------ Records

@app.get("/records")
def get_records(username: str = Depends(current_user)):
    out: dict[str, dict] = {}
    for doc in records_col.find({"userId": username}):
        out[doc["date"]] = {
            "fard": doc.get("fard", []),
            "sunnah": doc.get("sunnah", []),
            "witr": doc.get("witr", False),
        }
    return {"records": out}


@app.put("/records")
def put_records(body: RecordsBody, username: str = Depends(current_user)):
    ops = []
    for day, rec in body.records.items():
        fard = [p for p in PRAYERS if p in set(rec.fard)]
        sunnah = [p for p in PRAYERS if p in set(rec.sunnah)]
        doc = {
            "_id": f"{username}:{day}",
            "userId": username,
            "date": day,
            "fard": fard,
            "sunnah": sunnah,
            "witr": rec.witr,
            "prayedCount": len(fard),
            "complete": len(fard) == len(PRAYERS),
            "countsForStreak": len(fard) >= 1,
            "updatedAt": datetime.now(timezone.utc),
        }
        ops.append(ReplaceOne({"_id": doc["_id"]}, doc, upsert=True))
    if ops:
        records_col.bulk_write(ops, ordered=False)
    return {"saved": len(ops)}


# ------------------------------------------------------------------ Friends

@app.post("/friends/add")
def add_friend(body: AddFriendBody, username: str = Depends(current_user)):
    """Send a friend request (the recipient must accept)."""
    code = body.code.strip()
    target = users.find_one({"friendCode": code})
    if not target:
        raise HTTPException(status_code=404, detail="No one has that friend code")
    tname = target["_id"]
    if tname == username:
        raise HTTPException(status_code=400, detail="That's your own code")
    me_doc = users.find_one({"_id": username}) or {}
    if tname in me_doc.get("friends", []):
        raise HTTPException(status_code=400, detail="You're already friends")
    if username in target.get("incomingRequests", []):
        raise HTTPException(status_code=400, detail="Request already sent")
    users.update_one({"_id": tname}, {"$addToSet": {"incomingRequests": username}})
    return {"requested": tname}


@app.get("/friends/requests")
def friend_requests(username: str = Depends(current_user)):
    """People who have requested to be your friend. `requests` stays a list of
    usernames (stable ids, for old apps); `names` maps each to its display name."""
    user = users.find_one({"_id": username}) or {}
    requesters = user.get("incomingRequests", [])
    names = {u["_id"]: display_name_of(u)
             for u in users.find({"_id": {"$in": requesters}})}
    return {"requests": requesters, "names": names}


@app.post("/friends/accept")
def accept_friend(body: RespondBody, username: str = Depends(current_user)):
    requester = body.username.strip().lower()
    user = users.find_one({"_id": username}) or {}
    if requester not in user.get("incomingRequests", []):
        raise HTTPException(status_code=404, detail="No such friend request")
    users.update_one(
        {"_id": username},
        {"$pull": {"incomingRequests": requester}, "$addToSet": {"friends": requester}},
    )
    users.update_one({"_id": requester}, {"$addToSet": {"friends": username}})
    return {"accepted": requester}


@app.post("/friends/decline")
def decline_friend(body: RespondBody, username: str = Depends(current_user)):
    requester = body.username.strip().lower()
    users.update_one({"_id": username}, {"$pull": {"incomingRequests": requester}})
    return {"declined": requester}


@app.post("/friends/remove")
def remove_friend(body: RespondBody, username: str = Depends(current_user)):
    """Remove a mutual friendship from both users' friend lists."""
    friend = body.username.strip().lower()
    users.update_one({"_id": username}, {"$pull": {"friends": friend}})
    users.update_one({"_id": friend}, {"$pull": {"friends": username}})
    return {"removed": friend}


@app.post("/friends/report")
def report_user(body: ReportBody, username: str = Depends(current_user)):
    """Record a report about another user's content (e.g. an objectionable
    profile photo) for the developer to review."""
    reported = body.username.strip().lower()
    reports_col.insert_one({
        "reporter": username,
        "reported": reported,
        "reason": body.reason[:500],
        "createdAt": datetime.now(timezone.utc),
    })
    return {"reported": reported}


# ----------------------------------------------------------- Push & nudges

@app.post("/device-token")
def register_device_token(body: DeviceTokenBody, username: str = Depends(current_user)):
    """Store the caller's APNs device token so they can receive push nudges."""
    token = body.token.strip()
    if token:
        users.update_one({"_id": username}, {"$addToSet": {"deviceTokens": token}})
    return {"ok": True}


@app.post("/nudge")
def nudge(body: NudgeBody, username: str = Depends(current_user)):
    """Nudge a friend to pray a specific prayer.

    Enforced here: at most one nudge per friend per prayer per day, and never
    for a prayer they've already marked. The "only during that prayer's current
    time window" rule is enforced in the app, which knows each user's location
    and prayer times — the server stores no prayer times, so it can't re-check
    the window. Rejections use clear messages the app can show or ignore quietly.
    """
    prayer = body.prayer.strip().lower()
    if prayer not in PRAYERS:
        raise HTTPException(status_code=400, detail="Unknown prayer")

    target = body.username.strip().lower()
    me = users.find_one({"_id": username}) or {}
    if target not in me.get("friends", []):
        raise HTTPException(status_code=403, detail="You can only nudge your friends")

    target_doc = users.find_one({"_id": target})
    if not target_doc:
        raise HTTPException(status_code=404, detail="No such user")

    # A friend who only shares their streak can't be nudged.
    if friend_privacy(target_doc) == "streak_only":
        raise HTTPException(status_code=403, detail="This friend isn't accepting nudges")

    # "Today" and "missed" are evaluated in the friend's own timezone.
    today = local_today(target_doc.get("tzOffset", 0)).isoformat()
    record = records_col.find_one({"_id": f"{target}:{today}"}) or {}
    if prayer in record.get("fard", []):
        raise HTTPException(status_code=400, detail="They've already prayed that one")

    # One nudge per (nudger, target, prayer, day) — enforced atomically by _id.
    try:
        nudges_col.insert_one({
            "_id": f"{username}:{target}:{prayer}:{today}",
            "nudger": username,
            "target": target,
            "prayer": prayer,
            "date": today,
            "createdAt": datetime.now(timezone.utc),
        })
    except DuplicateKeyError:
        raise HTTPException(status_code=409, detail="You've already nudged them for this prayer today")

    nudger_name = display_name_of(me) if me else username.capitalize()
    delivered = send_push(
        target_doc.get("deviceTokens", []),
        "SmartSalat",
        f"{nudger_name} nudged you to pray {PRAYER_NAMES[prayer]}.",
    )
    return {"nudged": target, "prayer": prayer, "delivered": delivered}


@app.get("/friends")
def list_friends(username: str = Depends(current_user)):
    user = users.find_one({"_id": username}) or {}
    friend_names = user.get("friends", [])
    if not friend_names:
        return {"friends": []}

    by_user: dict[str, dict] = {}
    for rec in records_col.find({"userId": {"$in": friend_names}}):
        by_user.setdefault(rec["userId"], {})[rec["date"]] = rec

    # Each friend's "today" is computed in their own timezone.
    friend_docs = {u["_id"]: u for u in users.find({"_id": {"$in": friend_names}})}

    # Which prayers the caller has already nudged each friend for (by date).
    nudged: dict[str, dict[str, list]] = {}
    for n in nudges_col.find({"nudger": username, "target": {"$in": friend_names}}):
        nudged.setdefault(n["target"], {}).setdefault(n["date"], []).append(n["prayer"])

    friends = []
    for name in friend_names:
        fdoc = friend_docs.get(name, {})
        privacy = friend_privacy(fdoc)
        day_records = by_user.get(name, {})
        today = local_today(fdoc.get("tzOffset", 0))
        # A "streak_only" friend exposes just the streak number — never today's
        # prayers or which prayers you've nudged them for.
        if privacy == "streak_only":
            completed_today: list = []
            nudged_today: list = []
        else:
            completed_today = day_records.get(today.isoformat(), {}).get("fard", [])
            nudged_today = nudged.get(name, {}).get(today.isoformat(), [])
        friends.append({
            "username": name,                       # stable id for actions
            "displayName": display_name_of(fdoc),   # what's shown
            "streak": streak_from_records(day_records, today),
            "completedToday": completed_today,
            "avatar": fdoc.get("avatar"),
            "nudgedToday": nudged_today,
            "privacy": privacy,
        })
    friends.sort(key=lambda f: f["streak"], reverse=True)
    return {"friends": friends}


@app.get("/friends/calendar")
def friend_calendar(username: str, month: str, viewer: str = Depends(current_user)):
    """A month of a user's daily fard-prayer counts. Allowed for yourself or a
    friend. `month` is YYYY-MM; returns {date: count} for days with >=1 prayer
    plus the month total."""
    if not MONTH_RE.match(month):
        raise HTTPException(status_code=400, detail="month must be YYYY-MM")
    target = username.strip().lower()
    if target != viewer:
        me = users.find_one({"_id": viewer}) or {}
        if target not in me.get("friends", []):
            raise HTTPException(status_code=403, detail="You can only view your friends")
        # A "streak_only" friend doesn't expose their daily prayer calendar.
        target_doc = users.find_one({"_id": target}) or {}
        if friend_privacy(target_doc) == "streak_only":
            raise HTTPException(status_code=403, detail="This friend only shares their streak")

    days: dict[str, int] = {}
    total = 0
    for rec in records_col.find({"userId": target, "date": {"$regex": f"^{month}-"}}):
        count = len(rec.get("fard", []))
        if count > 0:
            days[rec["date"]] = count
            total += count
    return {"username": target, "month": month, "days": days, "total": total}
