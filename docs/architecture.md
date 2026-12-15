# Architecture overview

The components of the media center and how data moves between them. This page sums up
[ADR 0002](adr/0002-daemon-clients-architecture.md) (daemon and clients) with the protocol of
[ADR 0003](adr/0003-control-api-protocol.md), the authentication of
[ADR 0004](adr/0004-pairing-and-authentication.md) and the storage of
[ADR 0005](adr/0005-data-storage-and-image-cache.md); the ADRs hold the reasons, this page holds the
picture. Each flow says what works today and what is planned.

## Components

On the local network, with Bearer tokens: the phone sends REST commands and reads to the daemon,
which announces itself over mDNS; the desktop app reads over REST, holds the `/ws/player` channel
and receives the media stream (HTTP `Range`). The daemon alone reaches the WebDAV share, TMDB and
the extensions (child processes it starts).

```mermaid
flowchart TB
  accTitle: Components
  accDescr: The mobile and desktop apps talk to the daemon on the local network. The daemon reaches the WebDAV share, TMDB and the extensions.
  mobile["Mobile app<br/>Flutter, Android<br/>remote control"]
  desktop["Desktop app<br/>Flutter<br/>UI + media_kit"]
  daemon["Daemon (mediad)<br/>Python, FastAPI<br/>library, profiles, playback state,<br/>extensions, API<br/>SQLite database in ~/.mediad/"]
  mobile -->|REST commands and reads| daemon
  daemon -->|mDNS announcement| mobile
  desktop <-->|"REST reads, /ws/player channel"| daemon
  daemon -->|"media stream (HTTP Range)"| desktop
  daemon --> share["WebDAV share<br/>media files"]
  daemon --> tmdb["TMDB<br/>API"]
  daemon --> ext["Extensions<br/>child processes"]
```

| Component | Role | Durable state it holds | Docs |
|---|---|---|---|
| Daemon (`daemon/`) | The single authority: sources, library index, metadata, paired devices, playback state, profiles, resume position, extensions. Advertises itself over mDNS (`_mediad._tcp`). | SQLite file and data folder `~/.mediad/` | [daemon](daemon/README.md) |
| Desktop app (`apps/desktop/`) | The living-room screen and **the player**: shows the library, plays full screen through libmpv (`media_kit`), registers on the daemon as the player. Starts the daemon when none answers. | None | [desktop](desktop/README.md) |
| Mobile app (`apps/mobile/`) | The remote control: finds the daemon, pairs with it, sends commands. Plays nothing. | Its device token only (secure storage) | [mobile](mobile/README.md) |
| API client (`packages/api_client/`) | Dart client of the daemon API, generated from its OpenAPI schema and used by both apps. Never edited by hand. | None | [api-client](daemon/api-client.md) |
| Extensions (`extensions/`) | Child processes of the daemon (Deno), talking JSON-RPC, limited to the permissions they declare; the 3 delivered extensions are still to do. | Their own folder | [extensions](extensions/README.md) |
| External services | A WebDAV share holds the media files; TMDB gives movie and series metadata. Both may be down: the product keeps working. | Not ours | [indexing](daemon/indexing.md) |

Rules that hold for every flow below (ADR 0002):

- Clients only talk to the daemon, through its API: never to SQLite, the share or TMDB.
- Every call carries a token, except `GET /health` and `POST /pair`.
- Commands are REST calls; WebSockets only carry the player channel and the events (`/ws/events`).
- The OpenAPI schema of the daemon is the contract between the three parts.

## Data flows

### 1. Start and discovery

```mermaid
sequenceDiagram
  accTitle: Start and discovery
  accDescr: The desktop app starts the daemon with a local token, the daemon announces itself and the phone finds it.
  participant D as Desktop app
  participant M as Daemon
  participant P as Mobile app
  D->>M: GET /health (no answer)
  D->>M: start, MEDIAD_LOCAL_TOKEN in env
  M-->>P: mDNS _mediad._tcp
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

```mermaid
sequenceDiagram
  accTitle: Pairing a phone
  accDescr: The desktop app asks for a code and shows it, the phone sends it and receives a device token.
  participant D as Desktop app
  participant M as Daemon
  participant P as Mobile app
  D->>M: POST /pairing
  M-->>D: code, shown on the TV
  P->>M: POST /pair {code}
  M-->>P: device token (kept in secure storage)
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

```mermaid
sequenceDiagram
  accTitle: Adding a source and building the library
  accDescr: The desktop app adds a source, the daemon walks the share, writes the rows to SQLite, then asks TMDB and writes the metadata.
  participant D as Desktop app
  participant M as Daemon
  participant W as WebDAV share
  participant T as TMDB
  participant S as SQLite
  D->>M: POST /sources
  M->>W: PROPFIND
  M->>S: rows (media)
  M->>T: search
  M->>S: metadata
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

```mermaid
sequenceDiagram
  accTitle: Playing on the TV
  accDescr: The player asks the daemon for a byte range, the daemon asks the share and relays the bytes chunk by chunk.
  participant D as Desktop app (media_kit)
  participant M as Daemon
  participant W as WebDAV share
  D->>M: GET /sources/{id}/stream, Range
  M->>W: GET, Range
  W-->>M: bytes, chunk by chunk
  M-->>D: bytes, chunk by chunk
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

```mermaid
sequenceDiagram
  accTitle: Remote control from the phone
  accDescr: The phone sends a command to the daemon, which relays it to the desktop app. The desktop app reports back and the phone reads the state.
  participant P as Mobile app
  participant M as Daemon
  participant D as Desktop app
  P->>M: POST /player/pause
  M->>D: {"type":"pause"} on /ws/player
  D->>M: {"type":"paused"}, ...
  P->>M: GET /player
  M-->>P: what plays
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
(median 190 ms, p95 252 ms in debug builds, against a 200 ms target). The daemon also offers remote
keys (`POST /remote/key`), `seek`, `volume`, tracks and subtitles, and a `/ws/events` channel so a
client shows what plays without polling ([events](daemon/events.md)); the phone does not use them yet. Details:
[player channel](daemon/player-channel.md) (its [desktop side](desktop/player-channel.md)),
[latency benchmark](mobile/latency-benchmark.md).

### 6. Extensions

```mermaid
sequenceDiagram
  accTitle: Calling an extension
  accDescr: The daemon starts an extension as a child process, then checks each call against the permissions it declared.
  participant M as Daemon
  participant E as Extension (Deno process)
  M->>E: start, with its permissions
  E->>M: JSON-RPC call
  M-->>E: result, or refusal if not permitted
```

The daemon starts each extension as a child process, at startup for those that were running before
the stop, and talks to it in JSON-RPC. Every call is checked against the permissions the extension
declared and the user granted, with a timeout and quotas; a failing extension is stopped without
stopping the daemon. Today: the runtime, the package format and the API (`/extensions`) work; the
delivered extensions are still to do. Details: [extension runtime](daemon/extension-runtime.md),
[extension guide](extensions/README.md).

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

Plain HTTP on the local network (HTTPS later, ADR 0004); the three delivered extensions are still to
do; the phone uses only pause and resume. The limits written in the code (`shortcut:`) are listed
in the known limits of the [daemon](daemon/known-limits.md), [desktop](desktop/known-limits.md) and
[mobile](mobile/known-limits.md) docs.
