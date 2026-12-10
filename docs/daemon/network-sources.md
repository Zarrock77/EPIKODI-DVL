# Daemon: network sources

Part of the [daemon documentation](README.md).

A network source is a folder of a NAS that the daemon reads over **WebDAV**, the only network
protocol ([ADR 0009](../adr/0009-network-share-protocol.md): why not SMB or NFS, and what a user
whose NAS only offers SMB does). The daemon is the only one to talk to the share: it checks it,
indexes it and streams its files, so the clients never hold its address details or its login.

Code: `mediad/library/webdav.py` (listing, walk, fingerprint), `mediad/library/credentials.py`
(logins) and, in `mediad/api/app.py`, `checked_location` and `checked_source` (the check),
`run_index` (the index) and `stream` (the stream route).

## Adding a share

`POST /sources` (local token only: the TV app) with `kind: "webdav"`, the share `url`, a `name` (1 to
64 characters), its `content` (`movies`, `series` or `mixed`) and, when the share asks for one, a
`username` and a `password` ([API](api.md)). The desktop form is described in
[sources.md](../desktop/sources.md), and what the user does in the
[user guide](../user/network-share.md).

The body rules come first and answer `422`, before any request to the share:

- `http://` or `https://` only, with a host;
- no login inside the URL (`http://user:pass@nas/...`): the URL is listed and appears in errors, so it
  must never carry a secret;
- spaces around it and trailing slashes are removed, so one share has one spelling;
- a password needs a user name: without one it would be dropped, and the share would refuse an
  empty login.

## Connection check

`POST /sources/check` takes the same body and saves nothing. `POST /sources` runs the same check
first, so a share that fails it is never saved. For a share, the daemon sends one `PROPFIND` with
`Depth: 1` and the login, off the event loop. The answer is read as it arrives, with
[time and size limits](#listing-limits):

| Outcome | Answer |
|---|---|
| The share lists the folder | `204` (`201` and the source for `POST /sources`) |
| `401` or `403`: no login, a wrong one, or one without access | `502` `share_login_refused` |
| No answer: unknown host, connection refused, timeout, TLS failure (a self-signed certificate included), or an answer not finished in 20 s | `502` `source_unreachable` |
| An answer, but not a WebDAV folder: another status (`404` for a wrong path), a body that is not XML, or more than 16 MB for one folder | `502` `not_a_share` |

The three failures answer `502` because the share failed, not the daemon. Each code tells the client
what to say ([error codes](control-api.md#error-codes)). The `detail` is one fixed sentence per code
(`SHARE_CHECK_ERRORS` in `mediad/api/app.py`), never the error text, which holds the share address and
an OS message in the system's language. The log line says the code only, never the address or the
login.

## Scanning and indexing

Adding the share starts its first index in the background; `POST /sources/{id}/index` starts another
one. The walk lists each folder with a `PROPFIND` `Depth: 1`, recursively, and keeps the video files
(by extension). Each new or changed file gets a fingerprint read with `Range` requests (its first
and last 64 KB), so a renamed file keeps its catalogue entry and its playback progress. The
comparison with the previous index, the progress fields and the incremental rules are in
[indexing.md](indexing.md); recognition then reads each file name ([catalogue.md](catalogue.md)).

- A sub folder that cannot be read is skipped and counted (`N folders skipped`); nothing in it is
  marked missing.
- A root that cannot be read (the share stopped, a login refused since) fails the index:
  `state: "failed"` with the reason in `error`.
- The walk stops at 20 folders deep (a symlink loop on the share), reported as a skipped folder.

### Listing limits

Every folder listing, for the check as for the index, is read by `_propfind` in
`mediad/library/webdav.py` within two limits, constants of that module:

- **Time**: each network read waits at most 10 s (the client timeout), and the whole answer at most
  20 s (`LIST_SECONDS`). Past it, the listing fails as `source_unreachable`: a share that sends its
  answer a byte at a time cannot hold the check, or an index, for hours.
- **Size**: at most 16 MB for one folder (`MAX_LIST_BYTES`; 10 000 entries are about 5 MB). Past it,
  the listing fails as `not_a_share`, before the rest is read: a huge answer cannot fill the
  daemon's memory.

In the index, a sub folder that fails one of these limits is skipped like any other unreadable
folder.

## Streaming

`GET /sources/{id}/stream?path=...` (local or device token) asks the share for the file with the
stored login and relays it chunk by chunk, forwarding a single `Range` header, so the player can
seek. The URL is always the saved share URL plus the quoted path: a client cannot make the daemon
fetch another host, and redirects are not followed. A share that cannot be reached answers `502`
`source_unreachable`. Details and validation rules: [streaming.md](streaming.md).

## Logins

A login is encrypted with Fernet and saved with its source (`source.credential_ref`); the key is
`secret.key` next to the database ([ADR 0008](../adr/0008-share-credential-storage.md)). Each index
run and each stream request decrypts it for that run or that request only. The check sends the login
once and keeps it nowhere. The user name and the password never appear in an answer, an error
`detail`, the log or an event. What happens when the key cannot read a login, and the leak tests:
[credentials.md](credentials.md).

## Demo share and tests

- `daemon/compose.yaml` serves the demo library read-only over WebDAV behind a login, like a NAS:
  [demo share](../demo-library/share.md), and
  [CONTRIBUTING.md](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/CONTRIBUTING.md#demo-network-share)
  for contributors.
- Offline tests (`uv run pytest`): `test_webdav.py` (listing and walking, the time and size limits of a listing), `test_source_check.py`
  (each check outcome), `test_stream_webdav.py` (streaming from a real wsgidav server in the test),
  `test_credentials.py` and `test_credential_leaks.py` (logins).
- Integration tests against the demo share (`tests/integration/`, marker `integration`): check,
  index, recognition, incremental index, `Range` streaming and a stopped share. How to run them, with
  or without Docker, and what each checks: [run and test](run-and-test.md#integration-tests-against-the-demo-share).
  The CI runs them in the job *Daemon against the demo share* ([pipeline](../ci/pipeline.md#jobs)).

## Known limits

- WebDAV only, no SMB or NFS ([ADR 0009](../adr/0009-network-share-protocol.md)).
- A self-signed HTTPS certificate is refused (`source_unreachable`); use the http address of the NAS.
- Seeking needs a share that answers `Range` requests. Every byte crosses the daemon, with one
  upstream connection per request and no cache ([streaming.md](streaming.md)).
- A login cannot be changed: remove the source and add it again. A database moved without its
  `secret.key` loses its logins ([credentials.md](credentials.md#known-limits)).
- The 20 s of a listing are checked as each piece of the answer arrives, so they can be passed by
  one read timeout (10 s), and headers sent a byte at a time are only bounded by that timeout per
  read (`shortcut:` in `webdav.py`).
- `httpx` logs each request URL at INFO, so the share address can appear in the daemon log through
  that logger (never the login).
- The rest of the daemon's limits: [known-limits.md](known-limits.md).
