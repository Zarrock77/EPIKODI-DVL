# mediad: daemon POC

Proof of concept of the media center daemon (see ADR 0002). It does five things:

1. connects to a **WebDAV** share and walks it,
2. **recognizes** movie and episode file names,
3. looks them up on **TMDB** (poster, overview, rating),
4. advertises itself over **mDNS** as `_epikodi._tcp`,
5. relays play commands to the desktop app, which registers as the player on a **WebSocket**.

Not implemented yet: authentication, encrypted credentials, database, SMB.
The player channel is open (no authentication) and holds a single player. See the `shortcut:` notes in the code.

## Run

Requirements: [uv](https://docs.astral.sh/uv/). From this folder:

```bash
uv sync
uv run pytest            # 46 tests, no network and no TMDB key needed
```

No NAS at hand? Serve a fake library (empty files with realistic names) over WebDAV, then use
`http://127.0.0.1:8080/media` as the source below:

```bash
uv run python scripts/demo_webdav.py
```

Optional, for real metadata: create a free TMDB account, copy the "API Read Access Token" into a
`.env` file (see `.env.example`), then:

```bash
uv run --env-file .env python -m mediad    # serves http://127.0.0.1:8000 (docs at /docs)
```

Try it against any WebDAV server:

```bash
curl -X POST http://127.0.0.1:8000/sources -H "Content-Type: application/json" \
  -d '{"url": "http://my-nas.local/webdav/media", "username": "me", "password": "..."}'
curl -X POST http://127.0.0.1:8000/sources/<id>/scan
```

## mDNS and packaging

At startup the daemon registers `<name>._epikodi._tcp.local.` and unregisters it at shutdown. Settings
(all optional, see `.env.example`): `MEDIAD_HOST` (default `127.0.0.1`), `MEDIAD_PORT` (default `8000`),
`MEDIAD_MDNS_NAME` (default `EpiKodi daemon`). The host is advertised as is: with the default loopback
address, other devices discover the daemon but cannot reach it yet. Tests inject a fake registrar, so
they never touch the network.

Single executable (PyInstaller, dev dependency; build on each target OS):

```bash
uv run python scripts/build_exe.py    # writes dist/mediad.exe (dist/mediad on Linux and macOS)
```

Checked on Windows 11: the executable starts, answers `/health` and is discovered over mDNS.
Linux and macOS are not checked yet.

The server only listens on `127.0.0.1` because it has no authentication yet.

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
docker build -t epikodi-mediad daemon
docker run -d --name mediad -p 127.0.0.1:8000:8000 --env-file daemon/.env epikodi-mediad
```

Publish the port on `127.0.0.1` only: the daemon has no authentication yet, and inside the container it
listens on every interface. mDNS is off in the container (`MEDIAD_MDNS=off`): it cannot see the host
network, so it would advertise a wrong address; clients need the daemon address typed in. To reach a
WebDAV share running on the host, use `http://host.docker.internal:<port>` as the source URL. The image
runs as a non-root user and has a health check on `/health`. Sources are kept in memory, so they are
lost when the container restarts.
