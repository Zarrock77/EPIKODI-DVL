"""Share logins encrypted in the database (ADR 0008).

A login is stored in `source.credential_ref` as `fernet:<token>`: the Fernet token of the JSON
`{"username": ..., "password": ...}`. The key is the file `secret.key` next to the database, created
at the first start where it is missing. Neither the user name nor the password is ever logged.
"""

import json
import os
from dataclasses import dataclass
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
    username: str
    password: SecretStr  # its repr is '**********'

    def httpx_auth(self) -> tuple[str, str]:
        """The `auth` argument of an httpx client (HTTP Basic or Digest is chosen by httpx)."""
        return self.username, self.password.get_secret_value()


def load_key(folder: Path | None) -> bytes:
    """The key of the data folder `folder`, created when missing; a new key in memory when None."""
    if folder is None:
        return Fernet.generate_key()
    path = folder / KEY_FILE
    try:
        # O_EXCL: an existing key is never overwritten, even by a second daemon starting at the same time.
        fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    except FileExistsError:
        pass
    else:
        with os.fdopen(fd, "wb") as file:
            file.write(Fernet.generate_key())
    key = path.read_bytes().strip()
    try:
        Fernet(key)
    except ValueError:
        raise KeyFileError(
            f"{path} holds no valid key: delete it to start with a new one, then add the WebDAV sources again"
        ) from None
    return key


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
