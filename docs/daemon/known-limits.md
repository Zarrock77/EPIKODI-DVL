# Daemon: known limits

Part of the [daemon documentation](README.md).

Each limit below is either a `shortcut:` note in the code or stated in `daemon/README.md`.

- **Authentication is over plain HTTP.** Paired devices are kept in the database (token hashes only), but
  tokens can be sniffed on the Wi-Fi (ADR 0004: HTTPS is a later issue). The pairing
  attempts are limited per client IP (5 wrong codes, 5 minutes) and globally (30), the counts live in
  memory, and phones behind one NAT share an IP budget. `POST /pair` has no other rate limit.
- **Credentials are kept in memory, in clear text.** Sources, passwords included, are lost on restart.
  Encrypted storage is needed before any persistence.
- **File name recognition is a rule table without context.** The content type of a source (#82) is
  not used yet. Absolute episode numbers (`Show - 05.mkv` outside a season folder) are read as a
  movie title; a name with no letter (`1917.mkv`, `300.mkv`) and a placeholder word followed by
  digits (`Movie 43.mkv`) come back `unknown` (to review); the compact form `101.mkv` in a season
  folder is episode 101, not season 1 episode 1.
- **Episodes resolve to their series only.** The TMDB lookup does not fetch the episode itself
  (season and episode endpoint), see issue S2-01.
- **mDNS advertises one IPv4 address.** The bind address, or for `0.0.0.0` the address of the interface
  holding the default route (`advertised_address` in `api/mdns.py`). With the default `127.0.0.1`, other
  devices discover the daemon but cannot reach it. A machine reachable on several networks announces
  only one of them, and a VPN or a virtual adapter holding the default route would make it the wrong
  one. The address is resolved once, when the app is created, so it is stale if the PC changes network.
- **No incremental scan.** Every scan walks the whole share and calls TMDB for every distinct title.
  Nothing is cached between scans.
- **The player channel is open and minimal.** Local token only, one player at a time, no ping: a player that vanishes without closing is only
  noticed when the next send fails (`409`). Only `play` goes down and only `position` goes up. The reported state is not exposed
  to the mobile app beyond `GET /player`.
- **Streaming goes through the daemon.** Every byte of a played file crosses it, with one
  upstream connection per request and no cache; the share must answer `Range` requests for seeking.
  A multi-range request is served whole. The `webdav_transport` injected by tests must handle both
  sync (scan) and async (stream) requests, as `httpx.MockTransport` does.
- **No SMB.** Only WebDAV is implemented.
- **Only paired devices are in the database.** Sources, scan results and the player state are still
  in memory; each story adds its tables as a migration ([database.md](database.md)). The `profiles`
  and `extensions` packages are empty until their stories start (`shortcut:` in their `__init__.py`).
- **Migrations go forward only.** A newer database stops an older daemon; the way back is the
  `.bak` copy made before the last migration, which loses what was written since.
- **The log goes to the standard error only.** No file and no rotation: redirect it or read
  `docker logs`.
- **Demo library is empty files.** They can be listed and recognized, not played (a real video dropped in `media-demo/` is served as-is). The real demo
  library with licensed media is issue S1-13.
- **Platforms.** The executable build, with the WebSocket route, is checked on Windows 11 only. Linux and macOS
  are not checked yet.
