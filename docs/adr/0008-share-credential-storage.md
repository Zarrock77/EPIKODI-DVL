# ADR 0008: Share credential storage

- **Status**: proposed, to be reviewed by the group
- **Date**: 2026-12-02
- **Decision makers**: the group: Jean-Jacques Delegue (`Zarrock77`), Stanislas (`stanislas-vaudois`),
  Côme le Masne de Chermont (`comelemasnedechermont`)
- **Depends on**: ADR 0002 (the daemon is the single authority, PyInstaller executable), ADR 0005
  (section 5: the `source` row only holds a `credential_ref`)

## Context

A WebDAV source needs a login (user name and password). Until now the daemon kept it in memory, in
clear, and lost it at restart: the source row survived, but the share answered `401` until the user
added the source again (`docs/daemon/known-limits.md`). ADR 0005 (section 5) forbids a plain password
column and leaves to story #91 how the secret behind `source.credential_ref` is protected. ADR 0006
(section 5) also waits for this decision before allowing secret settings in extensions.

The story asks: credentials stored in the system keyring or encrypted, and never in clear in the
database, the logs or the API responses (tested).

## Options compared (#366)

1. **OS keyring** (`keyring` package): Windows Credential Manager, Secret Service on Linux, Keychain
   on macOS. The row holds a key name, the secret lives in the keyring.
2. **Encryption in the database with a key kept outside it** (`cryptography`, Fernet): the row holds
   the encrypted login, the key is a file of the data folder that only the user can read.
3. **Both**: the keyring where there is one, the key file elsewhere.

| Criterion | 1. Keyring | 2. Encrypted, key file | 3. Both |
|---|---|---|---|
| PyInstaller executable, Windows and Linux | Backends are found through package metadata: needs `--collect-submodules keyring.backends` and `--copy-metadata keyring`, a known source of "no backend" failures in frozen apps | A hook ships with PyInstaller (`pyinstaller-hooks-contrib`); one native library, no metadata lookup | The constraints of both |
| No desktop session (Linux server, Docker image) | Fails: no Secret Service, `keyring` raises `NoKeyringError`; the only fallbacks (`keyrings.alt`) store in clear or ask for a password at each start | Works: the key file lives in the data folder, which is the Docker volume | Works, through the key file |
| Daemon started before the session is unlocked | A locked Secret Service either blocks or pops a prompt, which a background daemon cannot answer | Works | Depends on which store holds the secret |
| What a copy of the database (or `-wal`, `.bak`) exposes | Nothing | Nothing: only encrypted text | Nothing |
| What a copy of the whole data folder exposes | Nothing | Everything: the key is next to the database | Nothing or everything, depending on the machine |
| A process of the same user | Reads the keyring of an unlocked session | Reads the key file | Same |
| Licence of what is added (the repository is "all rights reserved") | `keyring` MIT, `jaraco.*` MIT, `SecretStorage` BSD-3-Clause, `jeepney` MIT, `pywin32-ctypes` BSD-3-Clause | `cryptography` Apache-2.0 or BSD-3-Clause, `cffi` MIT-0, `pycparser` BSD-3-Clause | All of them |
| Secret missing (database moved to another machine, keyring wiped) | The name points to nothing: the share refuses the login | The key file differs: the text cannot be decrypted, the share refuses the login | Same, with two causes to explain |
| Code and tests | One backend per OS, each tested only on its OS; CI runners have no keyring | One code path on every OS, tested as is with a temporary key | Two paths and the rule that picks one |

The licences of option 2 all allow shipping inside a closed executable, as long as their notices go
with it. The daemon executable ships no notice of its Python dependencies yet (ADR 0007 covers the
Dart packages through Flutter's `NOTICES`); that gap is the same for FastAPI, uvicorn or httpx, and is
closed for all of them at once by the packaging work, not by this decision.

## Decision

**Option 2: share logins are encrypted in the database with Fernet, and the key is a file of the
data folder.**

- **Key**: `secret.key`, next to the database file (`MEDIAD_DB`'s folder, `~/.mediad/` by default).
  It holds a Fernet key (32 random bytes, URL-safe base64). The daemon creates it at the first start
  where it is missing: the key is written to a temporary file of the same folder, then linked in
  place, so it never overwrites one and never leaves an empty or partial key (two daemons starting
  together, a first start stopped half way). Mode `0600` on Linux. On Windows the file inherits the
  ACL of its folder: for the default `~/.mediad/`, the user's profile folder (the user, `SYSTEM` and
  the administrators); with `MEDIAD_DB` elsewhere, that folder's rules, which may let other users read
  it. A database in memory (tests) gets a key in memory.
- **What is encrypted**: the whole login, user name included, as one Fernet token of the UTF-8 JSON
  `{"username": ..., "password": ...}`. The user name is treated as a secret too: it is never logged
  nor returned, so the leak tests (#368) check both.
- **Format of `credential_ref`**: `fernet:<token>`. The prefix names the scheme, so another one (for
  example the keyring holding the key, see below) can be added later without a migration. A local
  folder, or a share without a login, keeps `credential_ref` `NULL`. The column already exists
  (migration `0005_source.sql`): no migration is added.
- **Use**: the login is decrypted when a share is read (index, fingerprint, stream) and kept no longer
  than that request. It never reaches a log, an API answer, an event or an exception text; in the
  code the password is a `SecretStr`, so its `repr` hides it.
- **Never served**: a local source may contain the data folder (the user's home folder, a whole
  drive). `GET /sources/{id}/stream`, open to a paired phone, answers `404` for `secret.key`, the
  database and its side files (`-wal`, `.bak`), so a phone cannot fetch the key and the encrypted
  logins together.
- **Removal**: removing a source deletes its row, and its encrypted login with it. SQLite may keep the
  freed page until it is reused, but that page only holds encrypted text.
- **Secret missing**: a token that does not decrypt (other machine, new key, damaged row) never stops
  the daemon. The share is answered as a refused login, with a `detail` telling the user to remove the
  source and add it again with its login (changing the login of a source is out of scope of #91).
- **Damaged key file**: a `secret.key` that does not hold a Fernet key stops the daemon at startup
  with a message naming the file (exit code 1, like a database too new). Deleting the file starts again
  from "secret missing": the shares must be added again, nothing else is lost.
- **Extensions**: ADR 0006 (section 5) can store secret settings the same way when an extension story
  needs them; this ADR does not enable them.

## Alternatives considered

| Option | Why not |
|---|---|
| OS keyring only (option 1) | No keyring in the Docker image or on a headless Linux server, a locked session blocks the daemon, and PyInstaller needs extra metadata to find a backend |
| Keyring with a key file fallback (option 3) | Two code paths, each tested on one OS only, for a gain (the key out of the data folder) that only matters when the data folder is copied without the keyring |
| The key in the keyring, the logins encrypted in the database | Still fails without a keyring; kept as a later upgrade, the `fernet:` format allows it without touching the rows |
| A key derived from a password the user types at each start | The daemon starts unattended, launched by the desktop app or a container |
| SQLCipher (the whole database encrypted) | A native build to bundle with PyInstaller on both OS, to protect one column |
| Windows DPAPI through `ctypes` | Windows only; Linux would still need another way |
| The login in clear in a separate file | Not encrypted: the story asks for a keyring or encryption |
| Our own encryption with the standard library (HMAC as a stream cipher) | Home-made cryptography; Fernet is a reviewed, authenticated format |

## Consequences

Positive:
- A WebDAV share keeps working after a restart, on Windows, Linux and in the Docker image, with one
  code path tested in CI.
- A copy of the database, its `-wal` or its `.bak` (sent with a bug report, for example) holds no login.
- A wrong or missing key costs the logins only, never the library, the profiles or the progress.

Negative:
- One dependency with a native part (`cryptography`, about 4 MB in the executable).
- Whoever copies the whole data folder (a backup, a stolen disk) gets the key and the logins: the key
  is only protected by the file permissions. Disk encryption (BitLocker, LUKS) covers this case.
- Moving the database to another machine without `secret.key` loses the logins: the shares are added
  again. Moving the whole data folder keeps them.

## To validate

- The packaged executable (PyInstaller) reads and writes a login on Windows; Linux is checked with the
  other packaging checks (#54).
- The leak tests (#368) pass on Ubuntu and Windows: no password or user name in the database bytes, the
  logs, the API answers or the events.

## Related decisions

- ADR 0005: data storage (section 5, what stays out of the database).
- ADR 0006: extension runtime (section 5, no secret setting in the first version).
- ADR 0007: packaging (the notices shipped in the packages).
