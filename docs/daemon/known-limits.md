# Daemon: known limits

Part of the [daemon documentation](README.md).

Each limit below is either a `shortcut:` note in the code, stated in `daemon/README.md`, or accepted in an ADR.

- **Authentication is over plain HTTP.** Paired devices are kept in the database (token hashes only), but
  tokens and pairing codes can be read by anyone sniffing the Wi-Fi (accepted in ADR 0004,
  HTTPS is a later issue). The pairing attempts are limited per client IP (5 wrong codes, 5 minutes) and
  globally (30), the counts live in memory, and phones behind one NAT share an IP budget
  (`shortcut:` in `api/auth.py`). `POST /pair` has no other rate limit.
- **Share logins are only as safe as the data folder.** They are encrypted in the database, but the key
  file `secret.key` sits next to it: a copy of the whole folder exposes them, and a database moved
  without its key loses them. A login cannot be changed: remove the source and add it again. A share whose check fails is
  not saved, so its login is never stored. See [credentials.md](credentials.md#known-limits).
- **Music is indexed, not browsable yet.** Tracks, albums and artists are stored from the tags and the
  folders, without a route until #116; an evicted embedded cover stays missing until its file is read
  again. See [music.md](music.md#known-limits).
- **File name recognition is a rule table without context.** See the limits of
  [recognition.md](recognition.md#known-limits).
- **Subtitle files are recognised by name only**, in the folder of the video, and a short part of the
  name is taken for a language code unchecked. See [subtitles.md](subtitles.md#known-limits).
- **The image cache keeps unused images until they are evicted**, caches TMDB images only, and
  cannot fetch again offline what it evicted. See [image-cache.md](image-cache.md#known-limits).
- **mDNS advertises one IPv4 address**, resolved once at startup, and a hard kill leaves the service
  in the phones' lists for up to 75 min. See [discovery.md](discovery.md#known-limits).
- **The player channel is open and minimal.** Local token only, one player at a time, no ping: a player that vanishes without closing is only
  noticed when the next send fails (`409`). A seek or volume delta starts from the last report, so two
  deltas sent before the player reports the first one give the same value. A track id is not checked
  against the reported tracks. The desktop app
  still sends only `position` (#294 adds the other reports), so until then the events carry no title.
- **Events are not replayed.** `/ws/events` keeps nothing for a client that was away: it gets a new
  snapshot when it reconnects. The queue is only the item that plays until the queue routes (#125).
- **Streaming goes through the daemon.** Every byte of a played file crosses it, with one
  upstream connection per request and no cache; the share must answer `Range` requests for seeking.
  A multi-range request is served whole from a share, as `multipart/byteranges` from a local folder.
  A local file deleted between the daemon's check and its answer fails inside Starlette, and the server error
  log then holds the path ([streaming.md](streaming.md#local-sources)). The `webdav_transport` injected by tests must handle both
  sync (scan) and async (stream) requests, as `httpx.MockTransport` does.
- **No SMB.** Only WebDAV shares and local folders are implemented: the choice, and what a user whose
  NAS only offers SMB does, are in [ADR 0009](../adr/0009-network-share-protocol.md). How network
  sources work and their own limits: [network-sources.md](network-sources.md#known-limits).
- **A self-signed HTTPS certificate is refused**: such a share fails its check as
  `source_unreachable`; use the http address of the NAS ([ADR 0009](../adr/0009-network-share-protocol.md)).
- **Not everything is in the database yet.** Paired devices, sources, indexed files, the catalogue,
  the profiles, the playback progress and the share logins (encrypted) are; the index progress and the player state are still in memory.
  Each story adds its tables as a migration ([database.md](database.md)). Extensions run, with
  the limits of [extension-runtime.md](extension-runtime.md#known-limits): no CPU or memory cap but
  the heap, and no restart after a failure (#144).
- **The count of wrong codes is forgotten at a restart.** The limit of attempts on the code of a child
  profile (and on the pairing code) is in memory (`shortcut:` in `mediad/api/attempts.py`), so restarting
  DVL gives 5 new tries out of 10,000 codes ([profiles.md](profiles.md#child-profiles-and-their-code)).
- **Five wrong codes also block the parent.** The count is per child profile, not per person: whoever types
  5 wrong codes on the TV (the child, for example) keeps everyone in that profile for 5 minutes, the right
  code included. Accepted for a family: the block ends by itself, and a restart of DVL ends it at once.
- **The code of a child profile is sent in clear text** (the header `X-Profile-Pin`, or `pin` in the body), over
  HTTP like the tokens. The routes that take it need the local token, so it stays on the loopback of the
  computer while the TV app runs next to the daemon. To revisit with HTTPS if a phone may send it one
  day, or if the app and the daemon run on two machines.
- **Checking a code holds the daemon for 50 to 200 ms** (`shortcut:` in `mediad/api/profiles.py`): the hash is slow
  on purpose and runs on the event loop. A blocked code is not hashed, so wrong codes cost 5 hashes per profile
  every 5 minutes at most.
- **The parental control stops at the files of the computer.** It filters what the API gives. Someone
  who can open the folders of the library plays the files with another program, and someone who can
  open the database, or run `mediad set-child-code`, replaces the code. The answer is an account of the
  system that cannot open them, not DVL ([user page](../user/profiles.md#what-it-does-not-protect-from)).
- **A saved progress publishes no event.** A client reads the catalogue or `GET /continue-watching`
  again after `playback.stopped`, and the desktop app saves nothing until it sends a `media_id`
  (#286). See [progress.md](progress.md#known-limits).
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
