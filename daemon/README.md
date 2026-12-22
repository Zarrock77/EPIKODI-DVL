# mediad: daemon POC

Proof of concept of the media center daemon (see ADR 0002). It does six things:

1. connects to a **WebDAV** share and walks it,
2. **recognizes** movie and episode file names,
3. looks them up on **TMDB** (poster, overview, rating),
4. advertises itself over **mDNS** as `_mediad._tcp`,
5. relays play commands to the desktop app, which registers as the player on a **WebSocket**,
6. streams a source file to the player (`GET /sources/{id}/stream`, with `Range`).

Every call is authenticated (local token or paired device token, ADR 0004). Paired devices are in a SQLite database with versioned migrations (`docs/daemon/database.md`).
Not implemented yet: encrypted credentials, the library in the database, SMB.
The player channel holds a single player. See the `shortcut:` notes in the code.

## Run

Requirements: [uv](https://docs.astral.sh/uv/). From this folder:

```bash
uv sync
uv run pytest            # 191 tests, no network and no TMDB key needed
```

No NAS at hand? Install the free demo library (`--reduced`: 286 MB; without it: 2.9 GB) and serve
it over WebDAV, then use `http://127.0.0.1:8080/media` as the source below. Without the install
step the server serves empty files with realistic names
([details](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/docs/demo-library/install.md)):

```bash
uv run python scripts/install_demo_library.py --reduced
uv run python scripts/demo_webdav.py
```

Optional, for real metadata: create a free TMDB account, copy the "API Read Access Token" into a
`.env` file (see `.env.example`), then:

```bash
uv run --env-file .env python -m mediad    # serves http://127.0.0.1:8000 (docs at /docs)
```

Every route but `/health` and `/pair` needs `Authorization: Bearer <token>`. Set `MEDIAD_LOCAL_TOKEN`, or
read the one the daemon prints at startup. A phone gets its own token with `POST /pairing` (local token)
then `POST /pair`; see `docs/daemon/authentication.md`.

Try it against any WebDAV server:

```bash
curl -X POST http://127.0.0.1:8000/sources -H "Authorization: Bearer $MEDIAD_LOCAL_TOKEN" -H "Content-Type: application/json" \
  -d '{"url": "http://my-nas.local/webdav/media", "username": "me", "password": "..."}'
curl -X POST http://127.0.0.1:8000/sources/<id>/scan -H "Authorization: Bearer $MEDIAD_LOCAL_TOKEN"
```

## mDNS and packaging

At startup the daemon registers `<name>._mediad._tcp.local.` and unregisters it at shutdown. Settings
(all optional, see `.env.example`): `MEDIAD_HOST` (default `127.0.0.1`), `MEDIAD_PORT` (default `8000`),
`MEDIAD_MDNS_NAME` (default `Media daemon`). The bind address is what is advertised, except for
`0.0.0.0` (listen on every interface), where the address of the network interface that holds the default
route is advertised. With the default loopback address, other devices discover the daemon but cannot reach it. Tests inject a fake registrar, so
they never touch the network.

Single executable (PyInstaller, dev dependency; build on each target OS):

```bash
uv run python scripts/build_exe.py    # writes dist/mediad.exe (dist/mediad on Linux and macOS)
```

With `BUNDLED_TMDB_TOKEN` set, the executable ships that TMDB token, used when `TMDB_READ_TOKEN` is
unset ([the TMDB token](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/docs/ci/packaging.md#the-tmdb-token)).

Checked on 2026-10-26 with PyInstaller 6.22.3: the executable starts, answers `/health`, creates
the SQLite file `MEDIAD_DB` with its `devices` table, and its `_mediad._tcp` announcement is seen
by a zeroconf browser. Checked again on 2026-10-28 on Windows 11 after the migrations were added: the
executable finds `migrations/`, upgrades a database created before them (devices kept, `.bak` copy
made) and refuses a newer one (exit code 1).

| OS | Python | Build time | Size of the executable |
|---|---|---|---|
| Windows 11 | 3.13.11 | 42 s | 20,743,323 bytes (`mediad.exe`) |
| Ubuntu 24.04 (WSL 2) | 3.12.3 | 19 s | 20,712,864 bytes (`mediad`) |

macOS is not checked. On Linux, mDNS was checked from inside WSL only, not from another machine.
The executable is a PyInstaller bootloader that starts the real daemon as a child process: stop the
whole process tree, not only the first process.

The server listens on `127.0.0.1` by default. To reach it from a phone, set `MEDIAD_HOST=0.0.0.0`: the desktop
app keeps reaching it on `127.0.0.1`. An explicit LAN address would stop the desktop app from finding it.

## Behaviour worth knowing

- A share that is unreachable gives a `502` with a readable message; the daemon keeps running.
- A sub folder that cannot be read (for example `403`) is skipped: the rest of the library is still
  returned, and the folder is listed in `errors`.
- A source address must be a plain `http(s)` URL without a login inside it (`422` otherwise); the login
  goes in `username` and `password`, which are never returned.
- If TMDB is down, rejects the token, or no token is set, the scan still returns every file with
  `metadata: null`, and `tmdb` says why (`unavailable` or `no_token`). After the first failure the scan stops
  asking TMDB, and a title is looked up once per scan, not once per file.
- The TMDB token is sent in an `Authorization` header, never in the URL.
- TMDB requires attribution: the scan response carries it in `attribution`, the UI must display it.

## Docker

```bash
docker build -t mediad daemon
docker run -d --name mediad -p 127.0.0.1:8000:8000 --env-file daemon/.env mediad
```

Pass `-e MEDIAD_LOCAL_TOKEN=<random hex>`, or read the generated token with `docker logs`. Inside the container the
daemon listens on every interface; publish the port on `127.0.0.1` unless you want the network to reach it. mDNS is off in the container (`MEDIAD_MDNS=off`): it cannot see the host
network, so it would advertise a wrong address; clients need the daemon address typed in. To reach a
WebDAV share running on the host, use `http://host.docker.internal:<port>` as the source URL. The image
runs as a non-root user and has a health check on `/health`. Sources, indexed files and paired devices
are in the SQLite file `MEDIAD_DB`, inside the container unless that path is on a volume. Share
logins are encrypted in that database with the key `secret.key` next to it: put the whole folder of
`MEDIAD_DB` on the volume, or the logins are lost when the container is recreated.
