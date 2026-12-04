"""Password storage with salted PBKDF2-HMAC-SHA256 (standard library only).

Stored form: ``pbkdf2_sha256$<iterations>$<salt>$<digest>`` (base64 parts).
Plain-text values from before this module are still accepted at login, only
so existing accounts keep working until they are upgraded to a hash.
"""
import base64
import binascii
import hashlib
import hmac
import os

SCHEME = "pbkdf2_sha256"
# OWASP's current recommendation for PBKDF2-HMAC-SHA256.
ITERATIONS = 600_000


def _b64(raw: bytes) -> str:
    return base64.b64encode(raw).decode("ascii")


def hash_password(password: str) -> str:
    salt = os.urandom(16)
    digest = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), salt, ITERATIONS)
    return f"{SCHEME}${ITERATIONS}${_b64(salt)}${_b64(digest)}"


def is_hashed(stored) -> bool:
    return isinstance(stored, str) and stored.startswith(SCHEME + "$")


def verify_password(password: str, stored) -> bool:
    if not isinstance(password, str) or not isinstance(stored, str) or not stored:
        return False
    if not is_hashed(stored):
        # Legacy plain text; compared in constant time until it is upgraded.
        return hmac.compare_digest(password.encode("utf-8"), stored.encode("utf-8"))
    try:
        _, rounds, salt, expected = stored.split("$")
        digest = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"),
                                     base64.b64decode(salt, validate=True), int(rounds))
        return hmac.compare_digest(digest, base64.b64decode(expected, validate=True))
    except (ValueError, binascii.Error):
        return False


def needs_upgrade(stored) -> bool:
    """True for plain text or a hash weaker than the current settings."""
    if not is_hashed(stored):
        return True
    try:
        return int(stored.split("$")[1]) < ITERATIONS
    except (IndexError, ValueError):
        return True
