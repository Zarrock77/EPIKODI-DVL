# Daemon: configuration and logging

Part of the [daemon documentation](README.md).

## Configuration

Read once at startup from the environment by `mediad/config.py` (the daemon does not load `.env`
itself; the command line does it, see [run-and-test.md](run-and-test.md)). All variables are
optional, and an empty value counts as unset. A value the daemon cannot use (a port that is not a
number from 1 to 65535, an unknown log level, `MEDIAD_MDNS` other than `on` or `off`, a language that is not `xx` or `xx-YY`) stops it
before anything starts, with a message naming the variable and exit code 2.

| Variable | Default | Meaning |
|---|---|---|
| `TMDB_READ_TOKEN` | unset | TMDB "API Read Access Token" (v4). It has priority over the token shipped in the executable of the packages ([ADR 0010](../adr/0010-shipping-a-tmdb-token.md)). Without either (a run from the sources, or an executable built without the secret), nothing is asked to TMDB: scans return items with no metadata and `tmdb: "no_token"`, and the enrichment state is `no_token` ([enrichment.md](enrichment.md#provider-and-key)). |
| `MEDIAD_TMDB_LANGUAGE` | `en-US` | Language of the TMDB texts and genres, as `xx` or `xx-YY` (`fr-FR`). Its region picks the age ratings (United States when there is none). |
| `MEDIAD_LOCAL_TOKEN` | generated | Token of the desktop app. Generated and printed once when unset. |
| `MEDIAD_HOST` | `127.0.0.1` | Address to bind. Loopback stays the default; a non-loopback address is allowed now that calls are authenticated. `0.0.0.0` listens on every interface (loopback included, so the desktop app still reaches it on `127.0.0.1`) and is what a phone needs. An explicit LAN address does **not** listen on loopback: the desktop app, which asks `127.0.0.1`, would not find the daemon. With a loopback address, or with `MEDIAD_MDNS=off`, `POST /pairing` gives no QR code (`pairing_uri` is `null`, see [authentication.md](authentication.md#pairing-a-phone)). |
| (advertised address) | the bind address | What mDNS announces. For `0.0.0.0`, the address of the interface holding the default route (found with a UDP socket that sends nothing); `127.0.0.1` when the machine has no route at all. Also the `host` of the pairing QR code, computed again at each `POST /pairing`. |
| `MEDIAD_PORT` | `8000` | Port to bind, and port advertised over mDNS. |
| `MEDIAD_MDNS_NAME` | `Media daemon` | Instance name of the mDNS service, shown in the phone list. Two daemons on one network need two names ([discovery.md](discovery.md)). |
| `MEDIAD_MDNS` | `on` | `off` turns the mDNS advertisement off. Set to `off` in the Docker image. |
| `MEDIAD_DB` | `~/.mediad/mediad.db` | SQLite database file. Its folder is the daemon data folder (ADR 0005), created at startup; the path is logged. See [database.md](database.md). The folder also holds `secret.key`, the key of the share logins ([credentials.md](credentials.md)). |
| `MEDIAD_IMAGE_CACHE_MB` | `500` | Cap of the image cache (`cache/images/` in the data folder), in MB of 1,048,576 bytes; a whole number, 1 or more. Above it the least recently used images are evicted ([image-cache.md](image-cache.md)). |
| `MEDIAD_LOG_LEVEL` | `INFO` | Lowest level written to the log: `DEBUG`, `INFO`, `WARNING` or `ERROR` (any case). |
| `MEDIAD_DENO` | next to `mediad`, else `daemon/bin` | Path of the Deno binary that runs the extensions. When set, no other place is tried; without a binary, extensions cannot start (`503`). See [extension-runtime.md](extension-runtime.md#launching-deno). |
| `MEDIAD_EXIT_WITH_PARENT` | unset | `1` makes the daemon stop cleanly (mDNS unregistered) when its standard input reaches end of file. The desktop app sets it and keeps the pipe open, so an orphan daemon whose token nobody knows cannot survive a crash of the app; it also closes the pipe to stop the daemon cleanly. Leave it unset when running from a terminal or a container. |

`daemon/.env.example` lists these variables. The real `.env` is git-ignored at the repository level.

Other values are fixed in the code: the HTTP timeout to WebDAV, TMDB and its image host is 10
seconds per read (a WebDAV folder listing also has a 20 s total and a 16 MB cap, see
[listing limits](network-sources.md#listing-limits)), and the cached image sizes are `w185` and `w780`.

## Logging

The daemon logs events with the standard `logging` module, to its standard error, set up by
`mediad/logs.py` at the level of `MEDIAD_LOG_LEVEL`. Every line, uvicorn's included (it is started
without its own logging configuration), has the same format:

```
2026-10-28 09:12:03 INFO    mediad.auth: device paired: 3f9a1c2b 'Pixel' from 192.168.0.142
```

The logger name says which part wrote the line: `mediad` (API), `mediad.auth`, `mediad.db`,
`mediad.playback`, `uvicorn.error` (start and stop) and `uvicorn.access` (one line per request).
Only the generated local token goes to the standard output (see
[authentication.md](authentication.md)). The events:

| Event | Level | Example |
|---|---|---|
| Pairing code issued | INFO | `pairing code issued, valid 120 s, with a QR code` (or `no QR code`) |
| Device paired | INFO | `device paired: 3f9a1c2b 'Pixel' from 192.168.0.142` |
| Pairing refused | WARNING | `pairing refused for 'Pixel' from 192.168.0.142: wrong, expired or unavailable code` |
| Pairing blocked | WARNING | `pairing blocked for 192.168.0.142: too many wrong codes, retry in 300 s` |
| Code cancelled | WARNING | `pairing code cancelled after 30 wrong attempts` |
| Stream failed | WARNING | `stream a17c95f3: share answered 500` |
| Share login unreadable | WARNING | `index 3: the stored login cannot be decrypted` ([credentials.md](credentials.md)) |
| Wrong code of a child profile | WARNING | `wrong code for the child profile 3` |
| Request refused | WARNING | `refused GET '/sources' from 192.168.0.50 (401)` |
| Device revoked | INFO | `device revoked: 3f9a1c2b 'Pixel'` |
| Player connected or gone | INFO | `player connected` |
| Scan done | INFO | `scan a17c95f3: 12 videos, 0 skipped folders, tmdb no_token` |
| Database opened | INFO | `database /home/me/.mediad/mediad.db` |
| Copy before a migration | INFO | `database copied to /home/me/.mediad/mediad.db.bak before migrating` |
| Migration applied | INFO | `database migrated to version 1 (0001_init.sql)` |
| Database too new | ERROR | `cannot start: the database is at schema version 3, this daemon only knows up to 1: ...` |
| Damaged key file | ERROR | `cannot start: /home/me/.mediad/secret.key holds no valid key: delete it ...` |

Rules: a log line never holds a token, a pairing code, the code of a child profile, a source login (user name or password) or a media path (tests
check it), and
user-supplied text such as a device name is logged escaped (`%r`), so a line break cannot forge a
line. Nothing is written to a file: redirect the error output (`2> mediad.log`) or read `docker logs`.
