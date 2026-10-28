# Daemon: configuration and logging

Part of the [daemon documentation](README.md).

## Configuration

Read from the environment (the daemon does not load `.env` itself; the command line does it, see
[run-and-test.md](run-and-test.md)). All variables are optional.

| Variable | Default | Meaning |
|---|---|---|
| `TMDB_READ_TOKEN` | unset | TMDB "API Read Access Token" (v4). Without it, scans return items with no metadata and `tmdb: "no_token"`. |
| `MEDIAD_LOCAL_TOKEN` | generated | Token of the desktop app. Generated and printed once when unset. |
| `MEDIAD_HOST` | `127.0.0.1` | Address to bind. Loopback stays the default; a non-loopback address is allowed now that calls are authenticated. `0.0.0.0` listens on every interface (loopback included, so the desktop app still reaches it on `127.0.0.1`) and is what a phone needs. An explicit LAN address does **not** listen on loopback: the desktop app, which asks `127.0.0.1`, would not find the daemon. |
| (advertised address) | the bind address | What mDNS announces. For `0.0.0.0`, the address of the interface holding the default route (found with a UDP socket that sends nothing); `127.0.0.1` when the machine has no route at all. |
| `MEDIAD_PORT` | `8000` | Port to bind, and port advertised over mDNS. |
| `MEDIAD_MDNS_NAME` | `Media daemon` | Instance name of the mDNS service. |
| `MEDIAD_MDNS` | `on` | `off` turns the mDNS advertisement off. Set to `off` in the Docker image. |
| `MEDIAD_DB` | `~/.mediad/mediad.db` | SQLite database file. Its folder is the daemon data folder (ADR 0005), created at startup; the path is logged. See [database.md](database.md). |
| `MEDIAD_EXIT_WITH_PARENT` | unset | `1` makes the daemon stop cleanly (mDNS unregistered) when its standard input reaches end of file. The desktop app sets it and keeps the pipe open, so an orphan daemon whose token nobody knows cannot survive a crash of the app. Leave it unset when running from a terminal or a container. |

`daemon/.env.example` lists these variables. The real `.env` is git-ignored at the repository level.

Other values are fixed in the code: the HTTP timeout to WebDAV and TMDB is 10 seconds, and the TMDB
poster size is `w342`.

## Logging

The daemon logs events with the standard `logging` module, to its standard output (configured in
`mediad/__main__.py`, level INFO, format `time level logger: message`). Next to uvicorn's access
lines, you get:

| Event | Level | Example |
|---|---|---|
| Pairing code issued | INFO | `pairing code issued, valid 120 s` |
| Device paired | INFO | `device paired: 3f9a1c2b 'Pixel' from 192.168.0.142` |
| Pairing refused | WARNING | `pairing refused for 'Pixel' from 192.168.0.142: wrong, expired or unavailable code` |
| Pairing blocked | WARNING | `pairing blocked for 192.168.0.142: too many wrong codes, retry in 300 s` |
| Code cancelled | WARNING | `pairing code cancelled after 30 wrong attempts` |
| Stream failed | WARNING | `stream a17c95f3: share answered 500` |
| Request refused | WARNING | `refused GET '/sources' from 192.168.0.50 (401)` |
| Device revoked | INFO | `device revoked: 3f9a1c2b 'Pixel'` |
| Player connected or gone | INFO | `player connected` |
| Scan done | INFO | `scan a17c95f3: 12 videos, 0 skipped folders, tmdb no_token` |
| Database opened | INFO | `database /home/me/.mediad/mediad.db` |
| Copy before a migration | INFO | `database copied to /home/me/.mediad/mediad.db.bak before migrating` |
| Migration applied | INFO | `database migrated to version 1 (0001_init.sql)` |

Rules: a log line never holds a token, a pairing code, a source password or a media path (a test checks it), and
user-supplied text such as a device name is logged escaped (`%r`), so a line break cannot forge a
line. Nothing is written to a file: redirect the output (`> mediad.log`) or read `docker logs`.
