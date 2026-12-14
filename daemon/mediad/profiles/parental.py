"""Parental control (#131): the maximum ratings of a child profile, and the code that protects it.

The rules are in docs/daemon/profiles.md. The code is never stored nor logged: only its hash is.
"""

import hashlib
import secrets
import sqlite3

# The maximum ratings a child profile can have: the ones of the catalogue below 18 (library/tmdb.py).
MAX_AGE_RATINGS = (0, 10, 12, 16)
_SALT_BYTES = 16


def _scrypt(pin: str, salt: bytes) -> bytes:
    # About 16 MB and 50 ms per try: slow on purpose, a code of 4 digits has only 10,000 values.
    return hashlib.scrypt(pin.encode(), salt=salt, n=2**14, r=8, p=1, dklen=32)


def hash_pin(pin: str) -> bytes:
    """What `profile.pin_hash` holds: a random salt, then the hash of the code with it."""
    salt = secrets.token_bytes(_SALT_BYTES)
    return salt + _scrypt(pin, salt)


def pin_matches(pin: str, pin_hash: bytes) -> bool:
    return secrets.compare_digest(_scrypt(pin, pin_hash[:_SALT_BYTES]), pin_hash[_SALT_BYTES:])


def valid_pin(pin: str) -> bool:
    return len(pin) == 4 and pin.isascii() and pin.isdigit()


def replace_pin(db: sqlite3.Connection, name: str, pin: str) -> bool:
    """Give the child profile called `name` a new code, the old one being forgotten. False: no such child."""
    changed = db.execute("UPDATE profile SET pin_hash = ? WHERE name = ? AND is_child = 1", (hash_pin(pin), name))
    return changed.rowcount == 1
