# Daemon: known limits

Part of the [daemon documentation](README.md).

Each limit below is either a `shortcut:` note in the code or stated in `daemon/README.md`.

- **Authentication is in memory and over plain HTTP.** Paired devices are lost on restart (phones pair
  again), and tokens can be sniffed on the Wi-Fi (ADR 0004: HTTPS is a later issue). The pairing
  attempts are limited per client IP (5 wrong codes, 5 minutes) and globally (30), the counts live in
  memory, and phones behind one NAT share an IP budget. `POST /pair` has no other rate limit.
- **Credentials are kept in memory, in clear text.** Sources, passwords included, are lost on restart.
  Encrypted storage is needed before any persistence.
- **File name recognition is regex-based.** It covers the common patterns only. It will be replaced
  by a dedicated parser (`guessit` or a rule table) with a hard-case test set (issue S1-02).
- **Episodes resolve to their series only.** The TMDB lookup does not fetch the episode itself
  (season and episode endpoint), see issue S2-01.
- **mDNS advertises the bind address as is.** With the default `127.0.0.1`, other devices discover the
  daemon but cannot reach it. `0.0.0.0` is not advertisable either. Only IPv4 addresses are advertised.
  The address is resolved when the app is created.
- **No incremental scan.** Every scan walks the whole share and calls TMDB for every distinct title.
  Nothing is cached between scans.
- **The player channel is open and minimal.** Local token only, one player at a time, no ping: a player that vanishes without closing is only
  noticed when the next send fails (`409`). Only `play` goes down and only `position` goes up. The reported state is not exposed
  to the mobile app beyond `GET /player`.
- **Streaming goes through the daemon.** Every byte of a played file crosses it, with one
  upstream connection per request and no cache; the share must answer `Range` requests for seeking.
  A multi-range request is served whole. The `webdav_transport` injected by tests must handle both
  sync (scan) and async (stream) requests, as `httpx.MockTransport` does.
- **No database, no SMB.** Only WebDAV is implemented.
- **Demo library is empty files.** They can be listed and recognized, not played. The real demo
  library with licensed media is issue S1-13.
- **Platforms.** The executable build, with the WebSocket route, is checked on Windows 11 only. Linux and macOS
  are not checked yet.
