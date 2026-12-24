# SmartSalat API

Username/password accounts + per-account prayer-record sync, backed by MongoDB.
This is what makes "log in anywhere and your data is there" work — accounts and
records live on the server, not the phone.

## Endpoints
| Method | Path        | Auth   | Purpose                                  |
|--------|-------------|--------|------------------------------------------|
| POST   | `/register` | —      | Create an account (bcrypt-hashed password) |
| POST   | `/login`    | —      | Returns a bearer `token`                 |
| POST   | `/logout`   | Bearer | Invalidates the current session          |
| GET    | `/records`  | Bearer | The account's prayer records             |
| PUT    | `/records`  | Bearer | Upsert the account's records             |
| GET    | `/health`   | —      | Liveness check                           |
| POST   | `/auth/apple/nonce` | — | One-time number for one sign-in with Apple |
| POST   | `/auth/apple` | —    | Log in or sign up with Apple's identity token |
| POST   | `/auth/apple/delete-account` | Bearer | Delete the account after confirming with Apple |

Collections used in the `smartsalat` DB: `users`, `sessions`, `prayer_records`.

## Run locally (for the iOS Simulator)

```bash
cd backend
pip3 install -r requirements.txt
export MONGODB_URI="mongodb+srv://USER:PASS@cluster.xxxx.mongodb.net"
uvicorn app:app --host 0.0.0.0 --port 8000
```

The iOS Simulator reaches this at `http://localhost:8000` (already configured in
the app's `APIClient`).

## For a real device / production
- **Deploy** it (Render, Railway, Fly.io) and point the app's `APIClient.baseURL`
  at the HTTPS URL.
- Add the host's IP to Atlas → Network Access.
- Hardening still to do: HTTPS/TLS (required off-simulator), token expiry,
  rate-limiting on `/login`, and storing the app's token in the Keychain
  (currently UserDefaults for the demo).

## Continue with Apple
Logging in needs no settings: the server checks Apple's token against Apple's public
keys. Three environment variables let it also tell Apple to end the link when an
account is deleted. Set them on the host, never in this repo:

| Variable            | What it is                                                     |
|---------------------|----------------------------------------------------------------|
| `APPLE_TEAM_ID`     | The 10-character Team ID                                       |
| `APPLE_KEY_ID`      | The 10-character ID of a key with Sign in with Apple turned on |
| `APPLE_PRIVATE_KEY` | The whole text of that key's `.p8` file                        |

`/health` then says `"appleKey": "ready"`. It says `"missing"` while they aren't set,
and `"unreadable"` if the key wasn't pasted completely. Everything else works either way.

## Tests
They run the real server on an in-memory database, with a stand-in for Apple. Nothing
goes online.

```bash
pip3 install -r tests/requirements.txt
cd tests && python3 -m unittest
```
