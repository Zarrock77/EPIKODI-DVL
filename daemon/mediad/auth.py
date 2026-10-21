"""Local token, pairing code and device tokens (ADR 0004).

Everything lives in memory. The checks are plain coroutines (no await), so the event loop
runs each one atomically and no lock is needed.
"""

import hashlib
import logging
import secrets
import time
from collections.abc import Callable
from dataclasses import dataclass
from typing import Literal

from fastapi import HTTPException, WebSocketException
from starlette.requests import HTTPConnection

log = logging.getLogger("mediad.auth")  # events only: never a token or a code

CODE_TTL = 120  # seconds a pairing code stays valid
MAX_CODE_FAILURES = 5

Role = Literal["local", "device"]


def _digest(token: str) -> bytes:
    return hashlib.sha256(token.encode()).digest()


@dataclass
class Device:
    id: str
    name: str
    token_hash: bytes  # never the token itself


class Auth:
    def __init__(self, local_token: str, clock: Callable[[], float] = time.monotonic) -> None:
        if not local_token:
            raise ValueError("the local token must not be empty")
        self._local = _digest(local_token)
        self._clock = clock
        self.devices: dict[str, Device] = {}
        self._code: str | None = None
        self._code_expires = 0.0
        self._failures = 0

    def role(self, conn: HTTPConnection) -> Role | None:
        scheme, _, token = conn.headers.get("authorization", "").partition(" ")
        if scheme.lower() != "bearer" or not token:
            return None
        digest = _digest(token)  # same length for every comparison
        is_device = False
        for device in self.devices.values():  # no early exit: the time does not reveal which one matched
            is_device |= secrets.compare_digest(digest, device.token_hash)
        if secrets.compare_digest(digest, self._local):
            return "local"
        return "device" if is_device else None

    def new_code(self) -> str:
        self._code = f"{secrets.randbelow(10**6):06d}"
        self._code_expires = self._clock() + CODE_TTL
        self._failures = 0
        return self._code

    def pair(self, code: str, name: str) -> tuple[Device, str] | None:
        """Burn the code and return the new device with its token, or None for a wrong code."""
        if self._code is not None and self._clock() >= self._code_expires:
            self._code = None
        if self._code is None:
            return None
        if not secrets.compare_digest(code.encode(), self._code.encode()):
            self._failures += 1
            if self._failures >= MAX_CODE_FAILURES:
                self._code = None
                log.warning("pairing code cancelled after %d wrong attempts", MAX_CODE_FAILURES)
            return None
        self._code = None
        token = secrets.token_urlsafe(32)
        device = Device(secrets.token_hex(4), name, _digest(token))
        self.devices[device.id] = device
        return device, token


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
