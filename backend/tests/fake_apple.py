"""A stand-in for Apple's sign-in servers, on this computer only.

It signs identity tokens with its own made-up keys, hands out its public keys the
way Apple does, and remembers what it was asked. Nothing here goes online.
"""

import hashlib
import json
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qsl

import jwt
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import ec, rsa

BUNDLE_ID = "timurmirabi.salattracker"
ISSUER = "https://appleid.apple.com"


def made_up_private_key() -> str:
    """A throwaway key in the same format as Apple's .p8 file."""
    key = ec.generate_private_key(ec.SECP256R1())
    return key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8,
                             serialization.NoEncryption()).decode()


class FakeApple:
    def __init__(self, port: int = 0):
        self.signers = {"key-1": rsa.generate_private_key(public_exponent=65537, key_size=2048)}
        self.stranger = rsa.generate_private_key(public_exponent=65537, key_size=2048)
        self.asked: list = []       # (path, form)
        self.codes: dict = {}       # authorization code -> Apple user id
        self.revoked: list = []
        self.failing: set = set()   # paths that answer with an error
        apple = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def answer(self, status, body=None):
                data = b"" if body is None else json.dumps(body).encode()
                self.send_response(status)
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)

            def do_GET(self):
                apple.asked.append((self.path, {}))
                if self.path in apple.failing:
                    return self.answer(500, {})
                self.answer(200, {"keys": [apple.public_key(kid) for kid in apple.signers]})

            def do_POST(self):
                form = dict(parse_qsl(self.rfile.read(int(self.headers["Content-Length"])).decode()))
                apple.asked.append((self.path, form))
                if self.path in apple.failing:
                    return self.answer(400, {"error": "invalid_client"})
                if self.path == "/auth/revoke":
                    apple.revoked.append(form["token"])
                    return self.answer(200)
                subject = apple.codes.pop(form.get("code"), None)
                if subject is None:
                    return self.answer(400, {"error": "invalid_grant"})
                self.answer(200, {"access_token": "a", "refresh_token": f"refresh-{subject}-{form['code']}",
                                  "id_token": apple.token(subject, nonce="unused")})

        self.server = ThreadingHTTPServer(("127.0.0.1", port), Handler)
        self.url = f"http://127.0.0.1:{self.server.server_port}"
        threading.Thread(target=self.server.serve_forever, daemon=True).start()

    def close(self):
        self.server.shutdown()
        self.server.server_close()

    def public_key(self, kid: str) -> dict:
        key = jwt.algorithms.RSAAlgorithm.to_jwk(self.signers[kid].public_key())
        key = key if isinstance(key, dict) else json.loads(key)
        return {"kty": "RSA", "kid": kid, "use": "sig", "alg": "RS256", "n": key["n"], "e": key["e"]}

    def token(self, subject: str, nonce: str, email: str = "", verified="true", kid: str = "key-1",
              signer=None, algorithm: str = "RS256", **changes) -> str:
        """An identity token the way Apple makes them. `changes` replaces a claim,
        or leaves it out when it's None."""
        now = int(time.time())
        claims = {"iss": ISSUER, "aud": BUNDLE_ID, "iat": now, "exp": now + 600, "sub": subject,
                  "nonce": hashlib.sha256(nonce.encode()).hexdigest(), "nonce_supported": True}
        if email:
            claims.update(email=email, email_verified=verified)
            if email.endswith("@privaterelay.appleid.com"):
                claims["is_private_email"] = "true"
        claims.update(changes)
        claims = {k: v for k, v in claims.items() if v is not None}
        return jwt.encode(claims, signer or self.signers[kid], algorithm=algorithm, headers={"kid": kid})
