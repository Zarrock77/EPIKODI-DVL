"""Share logins encrypted in the database (ADR 0008).

A login is stored in `source.credential_ref` as `fernet:<token>`: the Fernet token of the JSON
`{"username": ..., "password": ...}`. The key is the file `secret.key` next to the database, created
at the first start where it is missing. Neither the user name nor the password is ever logged.
"""

import contextlib
import json
import os
import tempfile
from dataclasses import dataclass, field
from pathlib import Path

from cryptography.fernet import Fernet, InvalidToken
from pydantic import SecretStr

KEY_FILE = "secret.key"
SCHEME = "fernet:"


class KeyFileError(RuntimeError):
    """`secret.key` exists but holds no Fernet key: the daemon stops instead of replacing it."""


class LoginUnreadable(Exception):
    """A stored login that this key cannot decrypt: another machine, a new key or a damaged row."""


@dataclass(frozen=True)
class Login:
    username: str = field(repr=False)  # a secret too (ADR 0008): never in a repr
    password: SecretStr  # its repr is '**********'

    def httpx_auth(self) -> tuple[str, str]:
        """The `auth` argument of an httpx client (HTTP Basic or Digest is chosen by httpx)."""
        return self.username, self.password.get_secret_value()


def load_key(folder: Path | None) -> bytes:
    """The key of the data folder `folder`, created when missing; a new key in memory when None."""
    if folder is None:
        return Fernet.generate_key()
    path = folder / KEY_FILE
    if not path.exists():
        _create_key(path)
    key = path.read_bytes().strip()
    try:
        Fernet(key)
    except ValueError:
        raise KeyFileError(
            f"{path} holds no valid key: delete it to start with a new one, then add the WebDAV sources again"
        ) from None
    return key


def _create_key(path: Path) -> None:
    """Write a new key at `path`, whole or not at all, and never over an existing one.

    The key is written and flushed to a temporary file of the same folder (mode 0600), then linked to
    `path`: the link is atomic and fails when `path` exists, so a daemon starting at the same time, or a
    first start stopped half way, never leaves an empty or partial key.
    """
    fd, temporary = tempfile.mkstemp(dir=path.parent, prefix=".secret-", suffix=".tmp")
    try:
        with os.fdopen(fd, "wb") as file:
            file.write(Fernet.generate_key())
            file.flush()
            os.fsync(file.fileno())
        with contextlib.suppress(FileExistsError):  # another daemon created it first: both read that one
            os.link(temporary, path)
    finally:
        os.unlink(temporary)


class Credentials:
    def __init__(self, key: bytes) -> None:
        self._fernet = Fernet(key)

    def encrypt(self, login: Login) -> str:
        """The `credential_ref` of `login`."""
        plain = json.dumps({"username": login.username, "password": login.password.get_secret_value()})
        return SCHEME + self._fernet.encrypt(plain.encode()).decode("ascii")

    def decrypt(self, ref: str) -> Login:
        """The login of `ref`, or LoginUnreadable. The exception text never holds the token."""
        if not ref.startswith(SCHEME):
            raise LoginUnreadable("unknown login format")
        try:
            fields = json.loads(self._fernet.decrypt(ref.removeprefix(SCHEME)))
            return Login(fields["username"], SecretStr(fields["password"]))
        except (InvalidToken, ValueError, KeyError, TypeError):
            raise LoginUnreadable("the login cannot be decrypted with this key") from None
