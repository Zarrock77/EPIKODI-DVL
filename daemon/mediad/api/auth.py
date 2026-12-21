"""Local token, pairing code and device tokens (ADR 0004).

Paired devices (id, name, token hash) are kept in the database and survive a restart; codes and
failure counters live in memory. The checks are plain coroutines (no await), so the event loop
runs each one atomically and no lock is needed.
"""

import hashlib
import logging
import secrets
import sqlite3
import time
from collections.abc import Callable
from dataclasses import dataclass
from typing import Literal

from fastapi import HTTPException, WebSocketException
from starlette.requests import HTTPConnection

from ..db import open_database
from .attempts import AttemptLimit

log = logging.getLogger("mediad.auth")  # events only: never a token or a code

CODE_TTL = 120  # seconds a pairing code stays valid
IP_MAX_FAILURES = 5  # wrong codes from one address before that address is blocked
IP_BLOCK_TTL = 300  # seconds an address stays blocked
MAX_CODE_FAILURES = 30  # wrong codes from anywhere before the active code is cancelled

Role = Literal["local", "device"]


def _digest(token: str) -> bytes:
    return hashlib.sha256(token.encode()).digest()


@dataclass
class Device:
    id: str
    name: str
    token_hash: bytes  # never the token itself


class Auth:
    def __init__(
        self,
        local_token: str,
        clock: Callable[[], float] = time.monotonic,
        db: sqlite3.Connection | None = None,
    ) -> None:
        if not local_token:
            raise ValueError("the local token must not be empty")
        self._local = _digest(local_token)
        self._clock = clock
        self._db = db or open_database(None)  # the devices table comes from the migrations
        self.devices: dict[str, Device] = {
            row[0]: Device(*row) for row in self._db.execute("SELECT id, name, token_hash FROM devices")
        }
        self._code: str | None = None
        self._code_expires = 0.0
        self._failures = 0  # wrong codes from anywhere, for the active code
        # shortcut: per address, so many phones behind one NAT share a budget and a spoofed
        # X-Forwarded-For is not read; entries are dropped when they expire or on success.
        self._ip_attempts = AttemptLimit(IP_MAX_FAILURES, IP_BLOCK_TTL, clock)

    def role(self, conn: HTTPConnection) -> Role | None:
        return self.identify(conn)[0]

    def identify(self, conn: HTTPConnection) -> tuple[Role | None, Device | None]:
        """The role of the connection's token and, for a device token, its device."""
        scheme, _, token = conn.headers.get("authorization", "").partition(" ")
        if scheme.lower() != "bearer" or not token:
            return None, None
        digest = _digest(token)  # same length for every comparison
        found = None
        for device in self.devices.values():  # no early exit: the time does not reveal which one matched
            if secrets.compare_digest(digest, device.token_hash):
                found = device
        if secrets.compare_digest(digest, self._local):
            return "local", None
        return ("device", found) if found else (None, None)

    def new_code(self) -> str:
        self._code = f"{secrets.randbelow(10**6):06d}"
        self._code_expires = self._clock() + CODE_TTL
        self._failures = 0
        return self._code

    def pair(self, code: str, name: str, ip: str) -> tuple[Device, str] | None:
        """Burn the code and return the new device with its token, or None for a wrong code.

        Raises TooManyAttempts when `ip` already sent IP_MAX_FAILURES wrong codes.
        """
        self._ip_attempts.check(ip)
        if self._code is not None and self._clock() >= self._code_expires:
            self._code = None
        if self._code is None:
            return None
        if not secrets.compare_digest(code.encode(), self._code.encode()):
            self._ip_attempts.fail(ip)
            self._failures += 1
            if self._failures >= MAX_CODE_FAILURES:
                self._code = None
                log.warning("pairing code cancelled after %d wrong attempts", MAX_CODE_FAILURES)
            return None
        self._code = None
        self._ip_attempts.clear(ip)
        token = secrets.token_urlsafe(32)
        device = Device(secrets.token_hex(4), name, _digest(token))
        self._db.execute("INSERT INTO devices VALUES (?, ?, ?)", (device.id, device.name, device.token_hash))
        self.devices[device.id] = device
        return device, token

    def revoke(self, device_id: str) -> Device | None:
        self._db.execute("DELETE FROM devices WHERE id = ?", (device_id,))
        return self.devices.pop(device_id, None)


def refuse(conn: HTTPConnection, status: int) -> Exception:
    log.warning(
        "refused %s %r from %s (%d)",
        conn.scope.get("method", "WS"),
        conn.url.path,
        conn.client.host if conn.client else "?",
        status,
    )
    if conn.scope["type"] == "websocket":  # closed at the handshake, before accept
        return WebSocketException(code=1008)
    if status == 401:
        return HTTPException(401, "invalid or missing token", headers={"WWW-Authenticate": "Bearer"})
    return HTTPException(status, "this token is not allowed here")
