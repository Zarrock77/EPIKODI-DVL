# mediad: daemon POC

Proof of concept of the media center daemon (see ADR 0002). It does three things:

1. connects to a **WebDAV** share and walks it,
2. **recognizes** movie and episode file names,
3. looks them up on **TMDB** (poster, overview, rating).

Not implemented yet: authentication, encrypted credentials, database, WebSocket player channel,
mDNS, SMB. See the `shortcut:` notes in the code.

## Run

Requirements: [uv](https://docs.astral.sh/uv/). From this folder:

```bash
uv sync
uv run pytest            # 33 tests, no network and no TMDB key needed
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
