# Daemon: share logins

Part of the [daemon documentation](README.md). The decision and the options compared are in
[ADR 0008](../adr/0008-share-credential-storage.md).

## How it works

- The login of a WebDAV source (`username` and `password` of `POST /sources`) is encrypted with
  Fernet (`cryptography`) and saved in the `credential_ref` column of its `source` row, as
  `fernet:<token>`. The token holds both the user name and the password: neither is stored in clear.
  A local folder, or a share added without a user name, keeps `credential_ref` `NULL`.
- The [connection check](network-sources.md#connection-check) (`POST /sources/check`, and the same check
  at the start of `POST /sources`) sends the login once to the share and keeps it nowhere. A share that
  fails its check is not saved, so its login is never encrypted or stored.
- The key is the file `secret.key` next to the database (`MEDIAD_DB`'s folder, `~/.mediad/` by
  default). The daemon creates it at the first start where it is missing, readable by its owner only
  on Linux (`0600`); on Windows it takes the access rules of its folder: the user's profile folder for
  the default `~/.mediad/`, but with `MEDIAD_DB` elsewhere that folder's rules, which may let other
  users read it. The key is written to a temporary file, then linked in place: two daemons starting
  together read the same key, and a first start stopped half way leaves no empty key behind. A
  database in memory (the tests) gets a key in memory.
- Each index run, and each stream request, reads the row and decrypts the login on the event loop
  thread, then hands it to the WebDAV client for that run or that request only.
- Removing a source deletes its row, and its encrypted login with it.
- `GET /sources/{id}/stream` never serves `secret.key`, the database or its side files (`-wal`,
  `.bak`), even from a local source that contains the data folder: it answers `404`, as for a missing
  file ([streaming.md](streaming.md)).

Code: `mediad/library/credentials.py` (key, `Credentials.encrypt` and `decrypt`), used by
`mediad/api/app.py`.

## When the login cannot be read

A token the key cannot decrypt (the database was moved without its `secret.key`, the key file was
deleted, or the row is damaged) never stops the daemon:

- the index of that source fails, and its progress `error` says to remove the source and add it again
  with its login;
- `GET /sources/{id}/stream` answers `502` (`source_unreachable`) with the same `detail`, like a login
  the share refused;
- the log says `index 3: the stored login cannot be decrypted` (WARNING), without the token.

Changing the login of a source is not possible: remove the source and add it again.

A `secret.key` that holds no valid key stops the daemon at startup (`cannot start: ... holds no valid
key`, exit code 1). Deleting the file lets it start with a new key; the WebDAV sources must then be
added again.

## What never holds a login

The user name and the password never appear in clear in the database file, its `-wal` or its `.bak`
copy, the log (at every level, `httpx` included), any API answer (`GET /sources`, the error answers,
`/openapi.json`) or the `/ws/events` messages. In the code the password is a `SecretStr`, so a `repr`
shows `**********`, and the user name is left out of the `repr` of a login and of a source body. `tests/test_credential_leaks.py` checks all of this with easy-to-spot values, also in their
`Authorization: Basic` form,
through a whole path: index, stream, wrong password and unreachable share (both refused by the
connection check, `POST /sources/check` and `POST /sources`), restart, the share stopped (index and
stream fail with the stored login), migration backup and removal.

## Known limits

- Whoever copies the whole data folder gets the key with the database, so the logins too: the key is
  only protected by the file permissions (ADR 0008, "Consequences").
- Moving the database to another machine without `secret.key` loses the logins only.
- SQLite may keep the page of a removed source until it is reused; that page only holds the
  encrypted token.
