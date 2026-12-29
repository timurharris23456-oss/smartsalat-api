"""
SmartSalat API — username/password accounts, per-account prayer-record sync, and
friends (via a unique 6-digit friend code). Passwords are bcrypt-hashed; sessions
are opaque bearer tokens. Backed by MongoDB.

Run:
  export MONGODB_URI="mongodb+srv://…"
  uvicorn app:app --host 0.0.0.0 --port 8000
"""

import hashlib
import html
import logging
import os
import random
import re
import secrets
import time
from collections import defaultdict, deque
from datetime import date, datetime, timedelta, timezone
from typing import Optional

import bcrypt
import httpx
import jwt
from fastapi import BackgroundTasks, Depends, FastAPI, Header, HTTPException, Request
from fastapi.responses import HTMLResponse
from pydantic import BaseModel, Field
from pymongo import MongoClient, ReplaceOne, ReturnDocument
from pymongo.errors import DuplicateKeyError

SUPPORT_EMAIL = "support@smartsalat.app"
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

# Minutes from UTC: the world's clocks run from 12 hours behind it to 14 hours ahead.
MIN_TZ_OFFSET = -12 * 60
MAX_TZ_OFFSET = 14 * 60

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
# One-time numbers handed out for Sign in with Apple, kept only as hashes.
apple_nonces = db["apple_nonces"]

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
# One account per Apple ID, whatever happens at the same moment (double taps).
users.create_index(
    "appleUserId",
    unique=True,
    partialFilterExpression={"appleUserId": {"$type": "string"}},
)
# Bearer tokens expire so a leaked session can't be used forever.
sessions.create_index("createdAt", expireAfterSeconds=SESSION_TTL_DAYS * 24 * 60 * 60)
# Nudges are only needed for same-day de-duplication; expire them after 2 days.
nudges_col.create_index("createdAt", expireAfterSeconds=2 * 24 * 60 * 60)
# Username reservations free themselves when their expiry passes.
reservations.create_index("expiresAt", expireAfterSeconds=0)
# Verification codes expire automatically once past their expiry.
verifications.create_index("expiresAt", expireAfterSeconds=0)
apple_nonces.create_index("expiresAt", expireAfterSeconds=0)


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


# ------------------------------------------------------- Sign in with Apple
#
# Logging in only needs Apple's public keys. The three settings below are for one
# more thing: telling Apple to forget someone who deletes their account. They live
# in Render env vars, never in the repo; without them everything else still works.

APPLE_TEAM_ID = os.environ.get("APPLE_TEAM_ID", "").strip()
APPLE_KEY_ID = os.environ.get("APPLE_KEY_ID", "").strip()
APPLE_PRIVATE_KEY = os.environ.get("APPLE_PRIVATE_KEY", "").replace("\\n", "\n").strip()

APPLE_ISSUER = "https://appleid.apple.com"
APPLE_CLIENT_ID = "timurmirabi.salattracker"    # our bundle id: who the token must be for
APPLE_HOST = "https://appleid.apple.com"        # where we ask; the tests use a stand-in
APPLE_NONCE_MINUTES = 15
APPLE_KEYS_LAST = 24 * 60 * 60                  # seconds to keep Apple's public keys
APPLE_KEYS_RETRY = 60                           # at most one extra look per minute

log = logging.getLogger("smartsalat")
_apple_keys: dict = {"keys": {}, "at": None}


def _fetch_apple_keys() -> None:
    with httpx.Client(timeout=10) as http:
        r = http.get(f"{APPLE_HOST}/auth/keys")
    r.raise_for_status()
    keys = {k["kid"]: jwt.PyJWK(k, algorithm="RS256").key
            for k in r.json()["keys"] if k.get("kty") == "RSA"}
    _apple_keys.update(keys=keys, at=time.monotonic())


def apple_public_key(kid: str):
    """Apple's public key with this id, or None if Apple has no such key."""
    at = _apple_keys["at"]
    age = None if at is None else time.monotonic() - at
    known = _apple_keys["keys"].get(kid)
    if age is None or age > APPLE_KEYS_LAST or (known is None and age > APPLE_KEYS_RETRY):
        try:
            _fetch_apple_keys()
        except Exception as error:
            log.warning("Couldn't fetch Apple's public keys (%s)", type(error).__name__)
            if known is None:
                raise HTTPException(status_code=503, detail="Couldn't reach Apple. Please try again in a moment.")
        known = _apple_keys["keys"].get(kid) or known
    return known


def apple_identity(identity_token: str, nonce: str) -> dict:
    """Who Apple says this is. Checks the signature, issuer, audience, expiry and
    our one-time nonce, and only then believes what the token says."""
    refused = HTTPException(status_code=401, detail="Apple sign-in couldn't be verified. Please try again.")
    try:
        kid = jwt.get_unverified_header(identity_token).get("kid")
        key = apple_public_key(kid) if isinstance(kid, str) else None
        if key is None:
            raise refused
        claims = jwt.decode(
            identity_token, key, algorithms=["RS256"],
            audience=APPLE_CLIENT_ID, issuer=APPLE_ISSUER, leeway=30,
            options={"require": ["iss", "aud", "exp", "iat", "sub"]},
        )
    except jwt.PyJWTError:
        raise refused
    subject = claims.get("sub")
    expected = hashlib.sha256(nonce.encode()).hexdigest()
    if not isinstance(subject, str) or not subject or claims.get("nonce") != expected:
        raise refused
    # Taken out as it is checked, so the same token can't be used a second time.
    used = apple_nonces.find_one_and_delete(
        {"_id": expected, "expiresAt": {"$gt": datetime.now(timezone.utc)}})
    if not used:
        raise refused
    return claims


def apple_verified_email(claims: dict) -> str | None:
    """The email in Apple's token, if Apple has verified it. Hide My Email
    addresses count too: Apple passes their mail on."""
    email, verified = claims.get("email"), claims.get("email_verified")
    if not isinstance(email, str) or not (verified is True or verified == "true"):
        return None
    email = normalize_email(email)
    return email if EMAIL_RE.match(email) else None


def apple_configured() -> bool:
    return bool(APPLE_TEAM_ID and APPLE_KEY_ID and APPLE_PRIVATE_KEY)


def _apple_client_secret() -> str:
    """Proof for Apple that it's really us asking: a short-lived ES256 JWT."""
    now = int(time.time())
    return jwt.encode(
        {"iss": APPLE_TEAM_ID, "iat": now, "exp": now + 300,
         "aud": APPLE_ISSUER, "sub": APPLE_CLIENT_ID},
        APPLE_PRIVATE_KEY,
        algorithm="ES256",
        headers={"kid": APPLE_KEY_ID},
    )


def apple_key_status() -> str:
    """For /health: is the key there, and can it be used? Never says what it is."""
    if not apple_configured():
        return "missing"
    try:
        _apple_client_secret()
        return "ready"
    except Exception:
        return "unreadable"


def _ask_apple(path: str, form: dict) -> dict | None:
    """POST to Apple as ourselves. None if that wasn't possible: nothing a person
    is doing ever fails because of it. Tokens and keys are never logged."""
    if not apple_configured():
        return None
    try:
        with httpx.Client(timeout=5) as http:
            r = http.post(f"{APPLE_HOST}{path}", data={
                "client_id": APPLE_CLIENT_ID, "client_secret": _apple_client_secret(), **form})
        body = r.json() if r.content else {}
        if r.status_code == 200:
            return body
        log.warning("Apple answered %s to %s: %s", r.status_code, path, str(body.get("error", ""))[:40])
    except Exception as error:
        log.warning("Couldn't ask Apple for %s (%s)", path, type(error).__name__)
    return None


def apple_refresh_token(code: str, subject: str) -> str | None:
    """Trade the app's one-time code for the token that can be revoked later."""
    if not code:
        return None
    answer = _ask_apple("/auth/token", {"code": code, "grant_type": "authorization_code"})
    if not answer or not answer.get("refresh_token"):
        return None
    try:
        # Straight from Apple over HTTPS; only checking that it's the same person.
        who = jwt.decode(answer.get("id_token", ""), options={"verify_signature": False}).get("sub")
    except jwt.PyJWTError:
        who = None
    return answer["refresh_token"] if who == subject else None


def remember_apple_token(username: str, subject: str, code: str) -> None:
    token = apple_refresh_token(code, subject)
    if token:
        users.update_one({"_id": username, "appleUserId": subject},
                         {"$set": {"appleRefreshToken": token}})


def revoke_apple_token(token: str | None) -> bool:
    """Ask Apple to forget this person's link to SmartSalat, trying twice."""
    if not token:
        return False
    form = {"token": token, "token_type_hint": "refresh_token"}
    return any(_ask_apple("/auth/revoke", form) is not None for _ in range(2))


app = FastAPI(title="SmartSalat API")


class Credentials(BaseModel):
    username: str
    password: str
    # The client's minutes-from-UTC, so "today" is computed in the user's local time.
    # None from an app that doesn't send it, which must not change the saved one.
    tzOffset: Optional[int] = None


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


class PolicyBody(BaseModel):
    version: int = Field(ge=1, le=1000)


class TimeZoneBody(BaseModel):
    tzOffset: int = Field(ge=MIN_TZ_OFFSET, le=MAX_TZ_OFFSET)


class UsernameBody(BaseModel):
    newUsername: str


class SignupStartBody(BaseModel):
    email: str
    password: str


class VerifyBody(BaseModel):
    email: str
    code: str
    tzOffset: Optional[int] = None   # apps before 1.5 don't send it here


class ResendBody(BaseModel):
    email: str
    purpose: str   # "signup" or "reset"


class DisplayNameBody(BaseModel):
    displayName: str


class AuthLoginBody(BaseModel):
    identifier: str          # email or username
    password: str
    tzOffset: Optional[int] = None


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


class AppleLoginBody(BaseModel):
    identityToken: str              # signed by Apple; the only thing believed about who this is
    nonce: str                      # the one-time number from /auth/apple/nonce
    authorizationCode: str = ""     # lets the account be un-linked at Apple when it's deleted
    tzOffset: Optional[int] = None


class AppleDeleteBody(BaseModel):
    identityToken: str
    nonce: str
    authorizationCode: str = ""


# Friend-privacy modes. "full" = friends see today's prayers, profile calendar,
# and can nudge (the original behavior). "streak_only" = friends see only the
# streak number.
FRIEND_PRIVACY_MODES = {"full", "streak_only"}

# Saved with every new account: until its owner chooses, friends see only the streak.
# Accounts from before this don't have it, and stay as they are.
NEW_ACCOUNT_PRIVACY = {"streakOnlyUntilChosen": True}


def friend_privacy(user_doc: dict) -> str:
    """The user's friend-privacy mode. For someone who never chose: 'streak_only' on a
    new account, 'full' on one from before new accounts were asked first."""
    return user_doc.get("friendPrivacy") or (
        "streak_only" if user_doc.get("streakOnlyUntilChosen") else "full")


# The first version of the privacy policy that says friends also see which prayers
# someone marked on past days.
PAST_DAYS_POLICY = 3


def shares_past_days(user_doc: dict) -> bool:
    """Whether friends may see which prayers the user marked on past days, not only how
    many. They must share their prayers and have accepted a policy that says so. Apps
    before 1.5 never send what was accepted, so their users share only the counts."""
    return friend_privacy(user_doc) == "full" and (user_doc.get("policyVersion") or 0) >= PAST_DAYS_POLICY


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


def current_session(authorization: str = Header(default="")) -> dict:
    if not authorization.startswith("Bearer "):
        raise HTTPException(status_code=401, detail="Not signed in")
    token = authorization.split(" ", 1)[1]
    session = sessions.find_one({"_id": token})
    if not session:
        raise HTTPException(status_code=401, detail="Session expired — sign in again")
    return session


def current_user(session: dict = Depends(current_session)) -> str:
    return session["username"]


def new_friend_code() -> str:
    """A random 6-digit code not already assigned to another user."""
    for _ in range(25):
        code = str(random.randint(100000, 999999))
        if not users.find_one({"friendCode": code}):
            return code
    raise HTTPException(status_code=500, detail="Could not allocate a friend code")


def local_now(user_doc: dict) -> datetime:
    """The date and time where the user is."""
    return datetime.now(timezone.utc) + timedelta(minutes=likely_offset(user_doc))


def real_offset(minutes: int | None) -> int | None:
    """The offset an app sent while logging in, or None if it sent none or one that no
    place on Earth has. Nobody is kept from logging in because of it."""
    return minutes if minutes is not None and MIN_TZ_OFFSET <= minutes <= MAX_TZ_OFFSET else None


def first_offset(minutes: int | None) -> dict:
    """What a new account starts with. Without an offset from the app it is 0 as always,
    but not marked as known."""
    offset = real_offset(minutes)
    return {"tzOffset": 0} if offset is None else {"tzOffset": offset, "tzKnown": True}


def save_offset(username: str, minutes: int | None) -> None:
    """Keep the user's offset current so "today" is right for their friends."""
    offset = real_offset(minutes)
    if offset is not None:
        users.update_one({"_id": username}, {"$set": {"tzOffset": offset, "tzKnown": True},
                                             "$unset": {"tzAtLeast": "", "tzAtMost": ""}})


def known_offset(user_doc: dict) -> int | None:
    """The offset an app sent, or None. A 0 that isn't marked as known can also come from
    a sign-up in an app before 1.5, which doesn't send where it is."""
    offset = user_doc.get("tzOffset")
    return offset if offset or user_doc.get("tzKnown") else None


def likely_offset(user_doc: dict) -> int:
    """The known offset. Without one it is UTC as always, moved only as far as what is
    certain about them requires (learn_zone)."""
    known = known_offset(user_doc)
    if known is not None:
        return known
    return min(max(0, user_doc.get("tzAtLeast", MIN_TZ_OFFSET)), user_doc.get("tzAtMost", MAX_TZ_OFFSET))


def same_clock(one: dict, other: dict) -> bool | None:
    offsets = known_offset(one), known_offset(other)
    return None if None in offsets else offsets[0] == offsets[1]


# Every offset in use on Earth, in minutes: whole hours and a few in between.
OFFSETS = sorted([h * 60 for h in range(-12, 15)] +
                 [-570, -210, -150, 210, 270, 330, 345, 390, 525, 570, 630, 765, 825])


def _changes(old: dict, new: dict) -> tuple[int, int]:
    """How many marks differ between two versions of a day, and how many are sunnah."""
    sunnah = len(set(old.get("sunnah", [])) ^ set(new.get("sunnah", [])))
    fard = len(set(old.get("fard", [])) ^ set(new.get("fard", [])))
    return sunnah + fard + (bool(old.get("witr")) != bool(new.get("witr"))), sunnah


def learn_zone(username: str, sent: dict[str, dict]) -> None:
    """Narrow down where someone is whose app never said it: they signed up by email
    before 1.5 and have stayed logged in. Those apps send all their days after every mark,
    and two things about that are certain, so nothing here is a guess:

    - Nobody can mark a day that hasn't begun where they are.
    - Sunnah prayers can only be marked on the day itself, and so can the very first mark
      of an account. Only when it is the one thing that changed: then nothing from
      another day waited to be sent with it.

    Fard marks say nothing more, because yesterday can be changed too. The exact offset
    comes when they log in again or update."""
    user = users.find_one({"_id": username}) or {}
    days = {}
    for day, rec in sent.items():
        try:
            days[date.fromisoformat(day)] = rec
        except ValueError:
            pass
    if not user or not days or known_offset(user) is not None:
        return
    newest = max(days)
    # Minutes until that day begins in UTC; less than none once it has begun.
    begins = datetime.combine(newest, datetime.min.time(), timezone.utc) - datetime.now(timezone.utc)
    earliest = -(-begins // timedelta(minutes=1))
    latest = MAX_TZ_OFFSET

    before = {r["date"]: r for r in records_col.find({"userId": username})}
    changes = {day: _changes(before.get(day.isoformat(), {}), rec) for day, rec in days.items()}
    if sum(total for total, _ in changes.values()) == 1 and (not before or changes[newest][1] == 1):
        # With two minutes for a slow connection.
        latest = earliest + 24 * 60 + 2
    possible = [offset for offset in OFFSETS if earliest <= offset <= latest]
    if not possible:
        return    # nowhere on Earth: their phone's clock is wrong
    low = max(possible[0], user.get("tzAtLeast", MIN_TZ_OFFSET))
    high = min(possible[-1], user.get("tzAtMost", MAX_TZ_OFFSET))
    if low > high:    # they have travelled: only the newest counts
        low, high = possible[0], possible[-1]
    users.update_one({"_id": username}, {"$set": {"tzAtLeast": low, "tzAtMost": high}})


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


def password_matches(user: dict, password: str) -> bool:
    """False for an account without a password (one made with Apple)."""
    stored = user.get("passwordHash")
    return bool(stored) and bcrypt.checkpw(password.encode(), stored)


def ensure_friend_code(user: dict) -> str:
    """The account's friend code, made now for accounts older than friend codes."""
    code = user.get("friendCode")
    if not code:
        code = new_friend_code()
        users.update_one({"_id": user["_id"]}, {"$set": {"friendCode": code}})
    return code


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
    return {"ok": True, "version": "21-friends", "appleKey": apple_key_status()}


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
      <p style="margin:0">Open SalatStreaks and tap the add-friend button to see your friend code. Share it, and enter a friend's code to send them a request. They accept, and you'll see each other's streaks.</p>

      <p class="q">How do I delete my account?</p>
      <p style="margin:0">Open Settings and tap "Delete Account". This permanently removes your account, prayer history, and friends.</p>

      <p class="q">Is my data private?</p>
      <p style="margin:0">Yes. We collect only what's needed to sync your account and connect you with friends you choose. See our <a href="/privacy">Privacy Policy</a>.</p>
    </div>

    <footer>SmartSalat &middot; Contact: {SUPPORT_EMAIL}</footer>"""


@app.get("/support", response_class=HTMLResponse)
def support():
    return _html_page("SmartSalat — Support", SUPPORT_BODY)


PRIVACY_EFFECTIVE = "January 1, 2027"
PRIVACY_EMAIL = "support@smartsalat.app"

# Word for word what the app shows (PrivacyPolicy.swift); tests/test_privacy.py checks.
PRIVACY_SECTIONS = [
    ("Overview", """\
SmartSalat ("the App", "we", "us") helps you track your daily prayers, see \
prayer times, find the Qibla and share prayer streaks with friends. This \
policy explains what we collect, why, who handles it and what you can do \
about it. By creating an account or using the App, you agree to it. The \
App is operated by Roya Qaemi."""),
    ("Information You Give Us", """\
• Email address: used to log you in, to check that the address is yours \
and to reset your password. If you use Continue with Apple, we get the \
address Apple shares with us. That can be a private Hide My Email address, \
or none at all.
• Password: only if you sign up with email or set one later. We store a \
secure hash of it (bcrypt), never the password itself.
• Continue with Apple: we get a user ID that Apple creates for us, your \
email address as described above and, the first time, your name. The name \
fills in your display name on your device, and you can change it before it \
is sent to us. We also keep a token from Apple for one purpose: to end the \
link between your Apple ID and SmartSalat when you delete your account. We \
never see your Apple ID password.
• Display name and photo: the name your friends see, and a profile photo \
if you add one. The App only gets the photo you pick, not your photo \
library, and we store a small copy of it. Older accounts also have a \
username.
• Prayer activity: the prayers you mark as done (Fard, Sunnah and Witr), \
their dates, and the streaks worked out from them. This can reveal your \
religion, so we use it only to run the App.
• Friends: your friend code, your friends and friend requests, the nudges \
you send and your "What friends see" choice.
• Reports: if you report a friend's photo, we store who reported whom and \
when, so we can look into it."""),
    ("Information Collected Automatically", """\
• Location: if you allow it, your location is used on your device to \
calculate prayer times and the Qibla direction. It is saved on your device \
and never sent to our servers. To show the name of your city, or when you \
search for a city, your iPhone asks Apple's map service, which receives that \
location or the text you typed. You can pick a city yourself or say no to \
location; times may then be approximate.
• Time zone: your phone's time difference from UTC, so that "today" is \
right for you and your friends. The App sends it when you sign up or log \
in, and updates it when you open the App.
• Notifications: prayer reminders and the streak reminder are scheduled on \
your device. If you allow notifications, we also store a device token from \
Apple so that your friends' nudges can reach you.
• Login session: a random token keeps you logged in. It is kept in your \
device's Keychain and stops working after 180 days.
• Privacy policy: which version of this policy you accepted.
• Dates: when you created your account and when your prayers were last \
saved.
• Technical data: our server uses your IP address for a short time to \
limit repeated attempts, and our hosting provider may process it whenever \
the App connects, as with any online service."""),
    ("How We Use Your Information", """\
We use this information only to run the App: to log you in, keep your \
prayers and streaks in sync, calculate prayer times and the Qibla \
direction, send you codes, reminders and nudges, show your friends what \
you share with them, and keep accounts safe."""),
    ("Who Can See It", """\
• Friends: people you are friends with see your display name, photo, streak \
and rank. If "What friends see" is set to Full, they also see which of the \
five daily prayers you marked, today and on past days, and they can nudge \
you. With Streak only, they see none of that. A new account shares only the \
streak until you choose. An older account that never chose counts as Full. \
Your name is shown when you send a friend request or a nudge. Your \
email address is never shown to other users.
• Widgets: anyone who can see your screen can see the widgets you add to \
your Home Screen or Lock Screen, for example your streak and today's \
prayers. The SalatStreaks widget also shows what your friends share with \
you, and your friends' widgets can show what you share with them.
• Render: hosts our server.
• MongoDB Atlas: stores our database, with your account, prayer activity \
and friends.
• Resend: sends our emails. It receives your email address and the code we \
send you.
• Apple: provides Continue with Apple, delivers nudges and looks up \
places, as described above.
• These companies handle data to provide their service to us, and may do \
so in the United States or other countries.
• When you share a picture of your streak or your friend code, it goes \
only where you send it.
• We may disclose information if the law requires it."""),
    ("Storage & Security", """\
Your account and prayer data are stored in our database. Your location, your \
settings, a copy of your profile, a copy of your prayer records and a copy \
of what your friends share with you are stored on your device, where the App \
and its widgets use them. If you back up your iPhone, for example to iCloud, \
these copies can be in the backup. Data travels over encrypted connections \
(HTTPS), passwords are hashed, and login tokens are kept in the Keychain. No \
system is 100% secure, but we take reasonable measures to protect your \
information."""),
    ("Your Choices & Data Deletion", """\
• Delete your account at any time in the App: open Settings and tap Delete \
Account. This immediately and permanently removes your account, email \
address, name, photo, prayer records, friend connections, device token and \
login sessions from our database. If you use Continue with Apple, we also \
ask Apple to end the link.
• A few things go a little later: nudges are deleted after about 2 days, \
emailed codes after about 10 minutes, and a username you gave up can stay \
reserved for 30 days. Reports are kept for as long as we need them to deal \
with the problem.
• The copies on your device are removed when you delete the App.
• Change your name, photo and what friends see at any time in the App's \
Settings.
• Turn location and notifications on or off in iPhone Settings. You can \
also stop using your Apple ID with SmartSalat there. That signs you out \
but does not delete your account.
• To ask for a copy of your data, a correction or deletion, email us at \
support@smartsalat.app."""),
    ("Children's Privacy", """\
The App is not directed to children under 13, and we do not knowingly \
collect personal information from children under 13. If you believe a \
child has given us information, please contact us and we will delete it."""),
    ("Changes to This Policy", """\
We may update this policy from time to time. The date at the top shows the \
latest version. If something important changes, the App asks you to accept \
the new version before you go on."""),
    ("Contact", """\
If you have questions about this policy or your data, email us at \
support@smartsalat.app."""),
]


def _policy_html(text: str) -> str:
    """Plain text to HTML: bullets become a list, with the words before a colon in
    bold, and our address can be tapped."""
    lines = [html.escape(line, quote=False) for line in text.split("\n")]
    if text.startswith("•"):
        items = []
        for line in lines:
            lead, colon, rest = line.removeprefix("• ").partition(": ")
            short = colon and len(lead) <= 30
            items.append(f"<li><strong>{lead}:</strong> {rest}</li>" if short else f"<li>{line.removeprefix('• ')}</li>")
        body = f"<ul>{''.join(items)}</ul>"
    else:
        body = " ".join(lines)
    return body.replace(PRIVACY_EMAIL, f'<a href="mailto:{PRIVACY_EMAIL}">{PRIVACY_EMAIL}</a>')


@app.get("/privacy", response_class=HTMLResponse)
def privacy():
    parts = [
        "    <h1>Privacy Policy</h1>",
        f'    <p class="sub">SmartSalat &middot; Effective {PRIVACY_EFFECTIVE}</p>',
    ]
    for title, text in PRIVACY_SECTIONS:
        parts.append(f'    <h2>{html.escape(title)}</h2>\n    <div class="card">{_policy_html(text)}</div>')
    parts.append(f"    <footer>Operated by {OPERATOR_NAME} &middot; {PRIVACY_EMAIL}</footer>")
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
        **first_offset(creds.tzOffset),
        "createdAt": datetime.now(timezone.utc),
    })
    return {"username": username, "friendCode": friend_code}


@app.post("/login")
def login(creds: Credentials, request: Request):
    rate_limit(request, "login", max_hits=10, window_secs=60)
    username = creds.username.strip().lower()
    user = users.find_one({"_id": username})
    if not user or not password_matches(user, creds.password):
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
    save_offset(username, creds.tzOffset)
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
        session = sessions.find_one_and_delete({"_id": authorization.split(" ", 1)[1]})
        if session:
            forget_phone(session["username"], session.get("deviceToken"))
    return None


def forget_phone(username: str, device_token: str | None) -> None:
    """No more nudges for this account on a phone that logged out. Unless it has logged in
    again since: an app without internet sends its logout later."""
    if device_token and not sessions.find_one({"username": username, "deviceToken": device_token}):
        users.update_one({"_id": username}, {"$pull": {"deviceTokens": device_token}})


@app.get("/me")
def me(username: str = Depends(current_user)):
    user = users.find_one({"_id": username}) or {}
    return {
        "username": username,                       # hidden internal id
        "friendCode": user.get("friendCode", ""),
        "avatar": user.get("avatar"),
        # null when the user has never chosen — the app prompts them to pick.
        "friendPrivacy": user.get("friendPrivacy"),
        # What friends see now, chosen or not.
        "friendsSee": friend_privacy(user),
        # The privacy policy they accepted; null until an app says so.
        "policyVersion": user.get("policyVersion"),
        # Minutes from UTC as saved here, null if no app ever said it. The app sends its
        # own if that's another one.
        "tzOffset": known_offset(user),
        "email": user.get("email"),
        "emailVerified": bool(user.get("emailVerified")),
        "displayName": user.get("displayName"),
        # How they can log in, so the app offers only what works for them.
        "hasPassword": bool(user.get("passwordHash")),
        "usesApple": bool(user.get("appleUserId")),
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
    try:
        users.insert_one({
            "_id": username,
            "email": email,
            "emailVerified": True,
            "passwordHash": v["passwordHash"],
            "friendCode": new_friend_code(),
            "friends": [],
            **first_offset(body.tzOffset),
            **NEW_ACCOUNT_PRIVACY,
            "createdAt": datetime.now(timezone.utc),
        })
    except DuplicateKeyError:   # "Continue with Apple" made it a moment ago
        raise HTTPException(status_code=409, detail="That email is already registered.")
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
        if not user or not password_matches(user, body.password):
            raise HTTPException(status_code=401, detail="Wrong email or password")
    else:
        # Username login is a one-time migration path: allowed only while the
        # account has no verified email. Once it does, the username can no longer
        # be used to sign in — they must use their email.
        user = users.find_one({"_id": identifier.lower()})
        if not user or not password_matches(user, body.password):
            raise HTTPException(status_code=401, detail="Wrong username or password")
        if user.get("emailVerified"):
            raise HTTPException(status_code=403, detail="Please sign in with your email.")
    username = user["_id"]
    friend_code = user.get("friendCode")
    if not friend_code:
        friend_code = new_friend_code()
        users.update_one({"_id": username}, {"$set": {"friendCode": friend_code}})
    save_offset(username, body.tzOffset)
    token = issue_session(username)
    return {
        "token": token, "username": username, "friendCode": friend_code,
        "email": user.get("email"), "emailVerified": bool(user.get("emailVerified")),
        "displayName": user.get("displayName"),
        "needsEmailSetup": not (user.get("email") and user.get("emailVerified")),
    }


# ------------------------------------------------------- Continue with Apple

@app.post("/auth/apple/nonce")
def apple_nonce(request: Request):
    """A one-time number for one Apple sign-in. The app gives Apple its SHA-256,
    Apple signs that into the identity token, and we take it back only once."""
    rate_limit(request, "apple-nonce", max_hits=60, window_secs=300)
    nonce = secrets.token_urlsafe(32)
    now = datetime.now(timezone.utc)
    apple_nonces.insert_one({
        "_id": hashlib.sha256(nonce.encode()).hexdigest(),
        "expiresAt": now + timedelta(minutes=APPLE_NONCE_MINUTES),
    })
    return {"nonce": nonce, "expiresIn": APPLE_NONCE_MINUTES * 60}


def apple_account(subject: str, email: str | None, tz_offset: int | None) -> dict:
    """The account for this Apple ID: the one it already has, else the one with
    the same verified email, else a new one. Two requests at the same moment end
    up with the same account: the unique indexes let only one of them make it."""
    for _ in range(5):
        user = users.find_one({"appleUserId": subject})
        if user:
            return user
        try:
            if email:
                # Verified on both sides, and not already someone else's Apple ID.
                user = users.find_one_and_update(
                    {"email": email, "emailVerified": True, "appleUserId": {"$exists": False}},
                    {"$set": {"appleUserId": subject}},
                    return_document=ReturnDocument.AFTER,
                )
                if user:
                    return user
                other = users.find_one({"email": email})
                if other and other.get("appleUserId") == subject:
                    return other
                if other and other.get("emailVerified"):
                    raise HTTPException(status_code=409, detail=(
                        "This email's account is connected to a different Apple ID. "
                        "Log in with your email instead."))
                if other:
                    email = None    # never verified there, so it's not proof: leave that account alone
            user = {
                "_id": new_username(),
                "appleUserId": subject,
                "friendCode": new_friend_code(),
                "friends": [],
                **first_offset(tz_offset),
                **NEW_ACCOUNT_PRIVACY,
                "createdAt": datetime.now(timezone.utc),
            }
            if email:
                user.update(email=email, emailVerified=True)
            users.insert_one(user)
            return user
        except DuplicateKeyError:
            continue    # made or connected a moment ago by another request: look again
    raise HTTPException(status_code=503, detail="Please try again in a moment.")


@app.post("/auth/apple")
def apple_login(body: AppleLoginBody, request: Request, background: BackgroundTasks):
    """Log in or sign up with Apple. Everything about the person comes from the
    verified token, never from the app."""
    rate_limit(request, "apple", max_hits=20, window_secs=60)
    claims = apple_identity(body.identityToken, body.nonce)
    subject = claims["sub"]
    user = apple_account(subject, apple_verified_email(claims), body.tzOffset)
    username = user["_id"]
    friend_code = ensure_friend_code(user)
    save_offset(username, body.tzOffset)
    # After the answer, so nobody waits for it and it can't stop anyone logging in.
    background.add_task(remember_apple_token, username, subject, body.authorizationCode)
    return {
        "token": issue_session(username), "username": username, "friendCode": friend_code,
        "email": user.get("email"), "emailVerified": bool(user.get("emailVerified")),
        "displayName": user.get("displayName"),
        "needsDisplayName": not user.get("displayName"),
        "hasPassword": bool(user.get("passwordHash")), "usesApple": True,
    }


@app.post("/auth/apple/delete-account", status_code=204)
def apple_delete_account(body: AppleDeleteBody, request: Request, username: str = Depends(current_user)):
    """Delete the signed-in account after its owner confirmed with Apple."""
    rate_limit(request, "apple", max_hits=20, window_secs=60)
    claims = apple_identity(body.identityToken, body.nonce)
    user = users.find_one({"_id": username}) or {}
    if user.get("appleUserId") != claims["sub"]:
        raise HTTPException(status_code=403, detail="That's a different Apple ID from the one on this account.")
    revoke_apple_token(apple_refresh_token(body.authorizationCode, claims["sub"]))
    erase_account(username)
    return None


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
    users.update_one({"_id": username}, {"$set": {"deviceTokens": []}})   # and no nudges there until then
    return {"ok": True}


@app.put("/password")
def change_password(body: ChangePasswordBody, username: str = Depends(current_user)):
    user = users.find_one({"_id": username}) or {}
    if not password_matches(user, body.currentPassword):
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


@app.put("/privacy/accepted")
def accept_policy(body: PolicyBody, username: str = Depends(current_user)):
    """Save which version of the privacy policy the user accepted in the app. It never
    goes down: another phone that still shows an older policy doesn't undo it."""
    user = users.find_one_and_update({"_id": username}, {"$max": {"policyVersion": body.version}},
                                     return_document=ReturnDocument.AFTER) or {}
    return {"policyVersion": user.get("policyVersion")}


@app.put("/time-zone")
def set_time_zone(body: TimeZoneBody, username: str = Depends(current_user)):
    """Save the user's minutes from UTC, for someone who stays logged in while the
    clocks change or they travel. Friends see their "today" by it."""
    save_offset(username, body.tzOffset)
    return {"tzOffset": body.tzOffset}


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
    user = users.find_one({"_id": username}) or {}
    if user.get("appleUserId") and not user.get("passwordHash"):
        # Only reachable from an app that knows /auth/apple/delete-account.
        raise HTTPException(status_code=403, detail="Please confirm with Apple to delete this account.")
    erase_account(username)
    return None


def erase_account(username: str) -> None:
    user = users.find_one({"_id": username}) or {}
    # Told first, while we still have the token; the account goes either way.
    revoke_apple_token(user.get("appleRefreshToken"))
    records_col.delete_many({"userId": username})
    sessions.delete_many({"username": username})
    # Remove this user from everyone else's friends lists and pending requests.
    users.update_many(
        {"$or": [{"friends": username}, {"incomingRequests": username}]},
        {"$pull": {"friends": username, "incomingRequests": username}},
    )
    users.delete_one({"_id": username})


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
    learn_zone(username, {day: {"fard": rec.fard, "sunnah": rec.sunnah, "witr": rec.witr}
                          for day, rec in body.records.items()})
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
    # Two people who asked each other: the second request used to stay when they became
    # friends. Those go away here.
    friends = user.get("friends", [])
    if left_over := [r for r in user.get("incomingRequests", []) if r in friends]:
        users.update_one({"_id": username}, {"$pull": {"incomingRequests": {"$in": left_over}}})
    requesters = [r for r in user.get("incomingRequests", []) if r not in left_over]
    names = {u["_id"]: display_name_of(u)
             for u in users.find({"_id": {"$in": requesters}})}
    return {"requests": requesters, "names": names}


@app.post("/friends/accept")
def accept_friend(body: RespondBody, username: str = Depends(current_user)):
    requester = body.username.strip().lower()
    user = users.find_one({"_id": username}) or {}
    if requester in user.get("friends", []):   # they asked each other, and the other was faster
        users.update_one({"_id": username}, {"$pull": {"incomingRequests": requester}})
        return {"accepted": requester}
    if requester not in user.get("incomingRequests", []):
        raise HTTPException(status_code=404, detail="No such friend request")
    # Both may have asked. One yes answers both requests.
    for one, other in ((username, requester), (requester, username)):
        users.update_one({"_id": one}, {"$pull": {"incomingRequests": other}, "$addToSet": {"friends": other}})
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
    # With any request left over from when they became friends: it would come back now.
    for one, other in ((username, friend), (friend, username)):
        users.update_one({"_id": one}, {"$pull": {"friends": other, "incomingRequests": other}})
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
def register_device_token(body: DeviceTokenBody, session: dict = Depends(current_session)):
    """Store the caller's APNs device token so they can receive push nudges. A phone gets
    those of one account: the one that is logged in on it now."""
    token, username = body.token.strip(), session["username"]
    if token:
        users.update_many({"_id": {"$ne": username}, "deviceTokens": token}, {"$pull": {"deviceTokens": token}})
        users.update_one({"_id": username}, {"$addToSet": {"deviceTokens": token}})
        sessions.update_one({"_id": session["_id"]}, {"$set": {"deviceToken": token}})
        if session.get("deviceToken") != token:   # iOS gave this phone a new one
            forget_phone(username, session.get("deviceToken"))
    return {"ok": True}


# Nobody is nudged from midnight until this hour where they are.
NIGHT_ENDS = 4
# Before this hour, Dhuhr to Isha are still the ones of the day before.
NEW_PRAYERS_FROM = 10


def prayer_day(here: datetime, prayer: str) -> str:
    """The day a nudge for this prayer is about, where the friend is."""
    before = prayer != "fajr" and here.hour < NEW_PRAYERS_FROM
    return (here.date() - timedelta(days=before)).isoformat()


def is_night(user_doc: dict) -> bool:
    """Whether it is night where they are. False if no app ever said where that is."""
    return known_offset(user_doc) is not None and local_now(user_doc).hour < NIGHT_ENDS


def has_prayed(here: datetime, day_records: dict, prayer: str) -> bool:
    """The one a nudge would be about, or already today's."""
    return any(prayer in day_records.get(day, {}).get("fard", [])
               for day in (prayer_day(here, prayer), here.date().isoformat()))


@app.post("/nudge")
def nudge(body: NudgeBody, username: str = Depends(current_user)):
    """Nudge a friend to pray a specific prayer.

    Enforced here, all on the friend's own clock: at most one nudge per friend per
    prayer per day, never for a prayer they've already marked, and never at night. The "only during that prayer's current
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

    if is_night(target_doc):
        raise HTTPException(status_code=403, detail="It's night where your friend is. Try again later.")
    here = local_now(target_doc)
    day = prayer_day(here, prayer)
    day_records = {r["date"]: r for r in records_col.find(
        {"_id": {"$in": [f"{target}:{d}" for d in {day, here.date().isoformat()}]}})}
    if has_prayed(here, day_records, prayer):
        raise HTTPException(status_code=400, detail="They've already prayed that one")

    # One nudge per (nudger, target, prayer, day) — enforced atomically by _id.
    try:
        nudges_col.insert_one({
            "_id": f"{username}:{target}:{prayer}:{day}",
            "nudger": username,
            "target": target,
            "prayer": prayer,
            "date": day,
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
        here = local_now(fdoc)
        today = here.date()
        # A "streak_only" friend exposes just the streak number — never today's
        # prayers or which prayers you've nudged them for.
        if privacy == "streak_only":
            completed_today: list = []
            nudged_today: list = []
            can_nudge: list = []
        else:
            completed_today = day_records.get(today.isoformat(), {}).get("fard", [])
            sent = nudged.get(name, {})
            nudged_today = [p for p in PRAYERS if p in sent.get(prayer_day(here, p), [])]
            can_nudge = [] if is_night(fdoc) else [p for p in PRAYERS if not has_prayed(here, day_records, p)]
        friends.append({
            "username": name,                       # stable id for actions
            "displayName": display_name_of(fdoc),   # what's shown
            "streak": streak_from_records(day_records, today),
            "completedToday": completed_today,
            "avatar": fdoc.get("avatar"),
            "nudgedToday": nudged_today,
            "privacy": privacy,
            # Which day "today" is for them, whether their clock shows the same time as
            # mine (null if that isn't known), and what they can be nudged for right now.
            "today": None if privacy == "streak_only" else today.isoformat(),
            "sameClock": None if privacy == "streak_only" else same_clock(user, fdoc),
            "canNudge": can_nudge,
        })
    # The same order for everyone: streak, prayers today, then something that never changes.
    friends.sort(key=lambda f: (-f["streak"], -len(f["completedToday"]), f["username"]))
    return {"friends": friends}


@app.get("/friends/calendar")
def friend_calendar(username: str, month: str, viewer: str = Depends(current_user)):
    """A month of a user's daily fard prayers. Allowed for yourself or a friend.
    `month` is YYYY-MM; returns {date: count} for days with >=1 prayer and the month
    total. Only for someone who agreed to it (shares_past_days), it also returns
    "prayers", {date: [prayers]} for the same days. Older apps read only the counts."""
    if not MONTH_RE.match(month):
        raise HTTPException(status_code=400, detail="month must be YYYY-MM")
    target = username.strip().lower()
    target_doc = users.find_one({"_id": target}) or {}
    if target != viewer:
        me = users.find_one({"_id": viewer}) or {}
        if target not in me.get("friends", []):
            raise HTTPException(status_code=403, detail="You can only view your friends")
        # A "streak_only" friend doesn't expose their daily prayer calendar.
        if friend_privacy(target_doc) == "streak_only":
            raise HTTPException(status_code=403, detail="This friend only shares their streak")

    days: dict[str, int] = {}
    prayers: dict[str, list[str]] = {}
    total = 0
    for rec in records_col.find({"userId": target, "date": {"$regex": f"^{month}-"}}):
        fard = rec.get("fard", [])
        if fard:
            days[rec["date"]] = len(fard)
            prayers[rec["date"]] = [p for p in PRAYERS if p in fard]
            total += len(fard)
    answer = {"username": target, "month": month, "days": days, "total": total}
    if shares_past_days(target_doc):
        answer["prayers"] = prayers
    return answer
