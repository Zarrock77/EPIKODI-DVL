# Daemon: known limits

Part of the [daemon documentation](README.md).

Each limit below is either a `shortcut:` note in the code, stated in `daemon/README.md`, or accepted in an ADR.

- **Authentication is over plain HTTP.** Paired devices are kept in the database (token hashes only), but
  tokens and pairing codes can be read by anyone sniffing the Wi-Fi (accepted in ADR 0004,
  HTTPS is a later issue). The pairing attempts are limited per client IP (5 wrong codes, 5 minutes) and
  globally (30), the counts live in memory, and phones behind one NAT share an IP budget
  (`shortcut:` in `api/auth.py`). `POST /pair` has no other rate limit.
- **A revoked device keeps an open WebSocket.** shortcut: `DELETE /devices/{id}` refuses the token from
  its next request on, but nothing closes a connection opened before; to upgrade with task #260 once
  `/ws/events` exists (#261). No device can open a WebSocket today (`/ws/player` is local only).
- **Share logins are kept in memory, in clear text.** Sources are saved in the database, but the
  `username` and `password` of a WebDAV source are not (`source.credential_ref` stays `NULL`): after a
  restart the share answers `401` until the source is added again. Encrypted storage (#91) is needed
  before the login is saved.
- **File name recognition is a rule table without context.** See the limits of
  [recognition.md](recognition.md#known-limits).
- **No images from TMDB yet.** The enrichment stores the TMDB file paths of the posters and backdrops;
  the image cache (#279) downloads and serves them. See [enrichment.md](enrichment.md#known-limits).
- **mDNS advertises one IPv4 address.** The bind address, or for `0.0.0.0` the address of the interface
  holding the default route (`advertised_address` in `api/mdns.py`). With the default `127.0.0.1`, other
  devices discover the daemon but cannot reach it. A machine reachable on several networks announces
  only one of them, and a VPN or a virtual adapter holding the default route would make it the wrong
  one. The mDNS address is resolved once, when the app is created, so it is stale if the PC changes network;
  the QR code address is resolved again at each `POST /pairing`, with the same one-address rule.
- **No incremental scan.** Every scan walks the whole share and calls TMDB for every distinct title.
  Nothing is cached between scans.
- **The player channel is open and minimal.** Local token only, one player at a time, no ping: a player that vanishes without closing is only
  noticed when the next send fails (`409`). Only `play`, `pause` and `resume` go down. The desktop app
  still sends only `position` (#294 adds the other reports), so until then the events carry no title.
- **Events are not replayed.** `/ws/events` keeps nothing for a client that was away: it gets a new
  snapshot when it reconnects. The queue is only the item that plays until the queue routes (#125).
- **Streaming goes through the daemon.** Every byte of a played file crosses it, with one
  upstream connection per request and no cache; the share must answer `Range` requests for seeking.
  A multi-range request is served whole from a share, as `multipart/byteranges` from a local folder.
  A local file deleted between the daemon's check and its answer fails inside Starlette, and the server error
  log then holds the path ([streaming.md](streaming.md#local-sources)). The `webdav_transport` injected by tests must handle both
  sync (scan) and async (stream) requests, as `httpx.MockTransport` does.
- **No SMB.** Only WebDAV shares and local folders are implemented.
- **Not everything is in the database yet.** Paired devices, sources, indexed files, the catalogue
  and the profiles are; share logins, the index progress and the player state are still in memory.
  Each story adds its tables as a migration ([database.md](database.md)). The `extensions` package
  is empty until its story starts (`shortcut:` in its `__init__.py`).
- **The active profile is not announced yet.** Changing it sends no `profile.changed` event and the
  `snapshot` has no `profile_id`, until `/ws/events` exists (#261; `shortcut:` in
  `mediad/api/profiles.py`). A phone reads `GET /profiles/active` instead ([profiles.md](profiles.md)).
- **Profile names ignore the case of ASCII letters only.** SQLite `NOCASE` folds A to Z, so
  « Élodie » and « élodie » can both exist (`shortcut:` in `mediad/migrations/0006_profiles.sql`).
- **Migrations go forward only.** A newer database stops an older daemon; the way back is the
  `.bak` copy made before the last migration, which loses what was written since.
- **The log goes to the standard error only.** No file and no rotation: redirect it or read
  `docker logs`.
- **The fake demo library is empty files.** Without the [installed demo library](../demo-library/install.md),
  `demo_webdav.py` serves empty files that can be listed and recognized, not played.
- **Platforms.** The executable build, with the WebSocket route, is checked on Windows 11 only. Linux and macOS
  are not checked yet.
