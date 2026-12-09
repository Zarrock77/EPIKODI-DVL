# Architecture overview

The components of the media center and how data moves between them. This page sums up
[ADR 0002](adr/0002-daemon-clients-architecture.md) (daemon and clients) with the protocol of
[ADR 0003](adr/0003-control-api-protocol.md), the authentication of
[ADR 0004](adr/0004-pairing-and-authentication.md) and the storage of
[ADR 0005](adr/0005-data-storage-and-image-cache.md); the ADRs hold the reasons, this page holds the
picture. Each flow says what works today and what is planned.

## Components

```
                       local network (HTTP + WebSocket, Bearer tokens)
  +--------------------+                                   +----------------------+
  | Mobile app         |  REST commands and reads          | Daemon (mediad)      |
  | Flutter, Android   | --------------------------------> | Python, FastAPI      |
  | remote control     | <-------- mDNS announcement ----- | library, profiles,   |
  +--------------------+                                   | playback state,      |
                                                           | extensions, API      |
  +--------------------+  REST reads, /ws/player channel   |                      |
  | Desktop app        | <-------------------------------> |   SQLite database    |
  | Flutter            |                                   |   ~/.mediad/         |
  | UI + media_kit     | <---- media stream (HTTP Range) - |                      |
  +--------------------+                                   +----------------------+
                                                              |       |        |
                                                     WebDAV share   TMDB   extensions
                                                     (media files)  (API)  (child processes,
                                                                            planned)
```

| Component | Role | Durable state it holds | Docs |
|---|---|---|---|
| Daemon (`daemon/`) | The single authority: sources, library index, metadata, paired devices, playback state; later profiles, resume and extensions. Advertises itself over mDNS (`_mediad._tcp`). | SQLite file and data folder `~/.mediad/` | [daemon](daemon/README.md) |
| Desktop app (`apps/desktop/`) | The living-room screen and **the player**: shows the library, plays full screen through libmpv (`media_kit`), registers on the daemon as the player. Starts the daemon when none answers. | None | [desktop](desktop/README.md) |
| Mobile app (`apps/mobile/`) | The remote control: finds the daemon, pairs with it, sends commands. Plays nothing. | Its device token only (secure storage) | [mobile](mobile/README.md) |
| API client (`packages/api_client/`) | Dart client of the daemon API, generated from its OpenAPI schema and used by both apps. Never edited by hand. | None | [api-client](daemon/api-client.md) |
| Extensions (`extensions/`) | Planned: child processes of the daemon, talking JSON-RPC, limited to the permissions they declare. | Their own folder | [extensions](extensions/README.md) |
| External services | A WebDAV share holds the media files; TMDB gives movie and series metadata. Both may be down: the product keeps working. | Not ours | [indexing](daemon/indexing.md) |

Rules that hold for every flow below (ADR 0002):

- Clients only talk to the daemon, through its API: never to SQLite, the share or TMDB.
- Every call carries a token, except `GET /health` and `POST /pair`.
- Commands are REST calls; WebSockets only carry the player channel and, later, events.
- The OpenAPI schema of the daemon is the contract between the three parts.

## Data flows

### 1. Start and discovery

```
Desktop app --(start, MEDIAD_LOCAL_TOKEN in env)--> Daemon --(mDNS _mediad._tcp)--> Mobile app
```

1. The desktop app calls `GET /health`. With no answer, it generates a local token and starts the
   daemon as a child process with the token in `MEDIAD_LOCAL_TOKEN`; the token is never written to
   disk. On exit it stops the daemon it started.
2. The daemon opens its database, applies the missing migrations, and announces itself over mDNS.
3. The phone browses `_mediad._tcp` and lists the daemons found. When multicast is blocked (or on an
   emulator), the address is typed by hand.

Today: works on Windows and Linux. Details: [daemon connection](desktop/daemon-connection.md),
[discovery and pairing](mobile/discovery-and-pairing.md).

### 2. Pairing a phone

```
Desktop app --POST /pairing--> Daemon --code--> shown on the TV
Mobile app  --POST /pair {code}--> Daemon --device token--> Mobile app (secure storage)
```

1. The desktop app asks `POST /pairing` (local token) and shows the 6-digit code, valid 120 s. The
   answer also carries `pairing_uri`, the content of a QR code with the daemon address and the code
   (`null` when the daemon only listens on loopback).
2. The user types the code on the phone, which sends `POST /pair`. The daemon answers with a device
   token and keeps only its SHA-256 hash, in SQLite.
3. From then on the phone sends `Authorization: Bearer <device token>`. The desktop app lists and
   revokes paired phones (`GET /devices`, `DELETE /devices/{id}`).

Today: works, checked on the Android emulator (discovery itself was checked on a real phone).
Details: [authentication](daemon/authentication.md).

### 3. Adding a source and building the library

```
Desktop app --POST /sources--> Daemon --PROPFIND--> WebDAV share
                               Daemon --search----> TMDB
                               Daemon --rows------> SQLite (media)
```

1. The desktop app registers a WebDAV URL and its credentials (`POST /sources`, local token only:
   the password never reaches the phone).
2. Indexing (`POST /sources/{id}/index`, started when the source is added) runs in the background:
   it walks the share, keeps the video files, writes them to SQLite and on the next run only applies
   what changed (added, modified, deleted, renamed).
3. Each new file name is recognized (movie or episode) into the catalogue, then TMDB is asked for
   its details, once per distinct title. If TMDB fails, the library is still listed, without
   metadata.

Sources are in the database, with their WebDAV login encrypted (ADR 0008). The desktop
grids read the catalogue (`GET /movies`, `GET /series`), so the library shows offline; the images
come with the image cache (ADR 0005). Details: [indexing](daemon/indexing.md), [data model](daemon/data-model.md).

### 4. Playing on the TV

```
Desktop app (media_kit) --GET /sources/{id}/stream, Range--> Daemon --GET, Range--> WebDAV share
                        <------------- bytes, chunk by chunk ------------------
```

1. The user picks an item on the TV. The desktop app opens the daemon stream URL of that file in
   `media_kit`, with its token in the HTTP headers.
2. The daemon fetches the file from the share with the source credentials and relays it chunk by
   chunk, forwarding `Range` so that seeking works. The player never reaches the share.
3. The desktop app reports what plays on the player channel (step 3 of the next flow). A media that
   cannot be played shows a message on the TV, saying what happened and what to do, and is reported
   as an error.

Today: works; MP4, MKV and WebM were checked on Windows, and seeking takes under a second on
loopback. Details: [streaming](daemon/streaming.md), [playback](desktop/playback.md),
[format checks](desktop/format-checks.md).

### 5. Remote control from the phone

```
Mobile app --POST /player/pause--> Daemon --{"type":"pause"} on /ws/player--> Desktop app
Mobile app <--GET /player-------- Daemon <--{"type":"started"}, ...---------- Desktop app
```

1. On start, the desktop app opens `/ws/player` with the local token: this registers it as the only
   player.
2. The phone sends a command as a REST call (`POST /player/play`, `/pause`, `/resume`). The daemon
   relays it on the player channel, or answers `409` when no player is connected.
3. The player applies it and reports what happens: the media that starts (`started`), its position
   about once per second, its pauses (`paused`, `resumed`), its stop with the reason (`stopped`), an
   error, and the volume. It sends its state again after a reconnection. The daemon keeps the state,
   which the phone reads with `GET /player`.

Today: the API and the channel work; the phone only uses pause and resume, in its latency benchmark
(median 190 ms, p95 252 ms in debug builds, against a 200 ms target). Planned (ADR 0003): remote
keys (`POST /remote/key`) to drive the whole TV interface, `seek` and `volume`, and a `/ws/events`
channel so the phone shows what plays without polling. Details:
[player channel](daemon/player-channel.md) (its [desktop side](desktop/player-channel.md)),
[latency benchmark](mobile/latency-benchmark.md).

### 6. Extensions (planned)

The daemon starts each extension as a child process and talks to it in JSON-RPC. Every call is
checked against the permissions the extension declared and the user granted, with a timeout and
quotas; a failing extension is stopped without stopping the daemon. Designed in #134, built in #135
and #137; the guide will be in [extensions](extensions/README.md).

## Where state lives

| State | Where | Survives a restart |
|---|---|---|
| Library index, sources, paired devices (token hashes) | Daemon, SQLite (`MEDIAD_DB`) | Yes |
| WebDAV logins | Daemon, SQLite, encrypted with the key file `secret.key` (ADR 0008) | Yes |
| Pairing code, registered player, what plays (media, position, volume) | Daemon, memory | No |
| Local token | Environment of the daemon and of the desktop app | No, new on each start |
| Device token | Phone, secure storage | Yes |
| Media files | WebDAV share, never copied | Not ours |

## Known gaps against the target

Plain HTTP on the local network (HTTPS later, ADR 0004), library shown from a
scan rather than from the database, no profiles, resume or extensions yet. Each one is a
`shortcut:` in the code, listed in the known limits of the [daemon](daemon/known-limits.md),
[desktop](desktop/known-limits.md) and [mobile](mobile/known-limits.md) docs.
