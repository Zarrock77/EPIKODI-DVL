# Daemon (`daemon/`)

## Purpose

The daemon (package `mediad`, proof of concept) is the single authority of the media center
backend, as described in ADR 0002. In its current state it does nine things:

1. connects to a WebDAV share, checks it and lists its tree ([network-sources.md](network-sources.md)),
2. recognizes movie and episode file names,
3. indexes them into a catalogue of movies and series, enriched from TMDB (overview, rating, cast) and
   listed page by page by the API, and keeps their images in a local cache, so the library shows
   without internet,
4. advertises itself over mDNS as `_mediad._tcp`, with its API version and a stable id
   ([discovery.md](discovery.md)),
5. relays play commands to the desktop app, which registers as the player on a WebSocket, keeps
   what it reports and broadcasts it to every client in real time,
6. authenticates every call with a local token or a device token obtained by pairing (ADR 0004),
7. streams a source file to the player, with `Range` support, so the player never reaches the share,
8. keeps the profiles of the household and the avatars they can choose ([profiles.md](profiles.md)),
9. saves where each profile stopped in each media, to resume it ([progress.md](progress.md)).

It is a Python FastAPI application served by uvicorn. Clients reach it over HTTP only.

## Files

| Path (under `daemon/mediad/`) | What it holds |
|---|---|
| `__main__.py` | Entry point (`python -m mediad`): settings, log, app, uvicorn |
| `config.py` | Settings read from the environment ([configuration.md](configuration.md)) |
| `logs.py` | Format and level of the event log ([configuration.md](configuration.md#logging)) |
| `db.py`, `migrations/` | SQLite connection and numbered migrations ([database.md](database.md)) |
| `api/` | HTTP and WebSocket routes (`app.py`, `catalogue.py`, `profiles.py`), error codes (`errors.py`), tokens and pairing (`auth.py`), the limit on wrong codes (`attempts.py`), mDNS (`mdns.py`) |
| `library/` | WebDAV client (`webdav.py`), local folder walker (`local.py`, [indexing.md](indexing.md#local-folders)), file name recognition (`recognize.py`, [recognition.md](recognition.md)), audio tags and folder rules (`music.py`, [music.md](music.md)), TMDB (`tmdb.py`) and enrichment (`enrich.py`, and `extension_metadata.py` for the metadata extensions, [enrichment.md](enrichment.md)), image cache (`images.py`, [image-cache.md](image-cache.md)), subtitle files next to a video (`subtitles.py`, [subtitles.md](subtitles.md)), share logins (`credentials.py`, [credentials.md](credentials.md)), scan diff (`index.py`, [indexing.md](indexing.md)), catalogue (`catalogue.py`, [catalogue.md](catalogue.md)), the read queries shared by the API and the extensions (`queries.py`) |
| `playback/` | Player channel (`player.py`, [player-channel.md](player-channel.md)), real-time events (`events.py`, [events.md](events.md)) |
| `profiles/` | The avatars shipped with the daemon (`avatars/`, listed in `__init__.py`, [profiles.md](profiles.md)), playback progress and resume (`progress.py`, [progress.md](progress.md)), parental control: the code of a child profile and the filter of what it sees (`parental.py`, [profiles.md](profiles.md#what-a-child-profile-sees)) |
| `extensions/` | Manifest models (`manifest.py`) and package validation (`package.py`), explained for authors in [package-format.md](../extensions/package-format.md); the Deno command (`runtime.py`), the JSON-RPC channel (`rpc.py`), the lifecycle (`manager.py`), the memory and CPU limits (`limits.py`), their end with the daemon (`orphans.py`) and the methods offered to extensions (`methods.py`), see [extension-runtime.md](extension-runtime.md); the settings (`settings.py`); the home-screen widgets (`widgets.py`), see [widgets.md](widgets.md) |

`api` is the only package that knows HTTP routes: it uses `library`, `playback`, `profiles`, `config` and `db`,
and none of them imports `api`.

## How it works

- `mediad/api/app.py` holds the HTTP API. A source (a WebDAV URL or a local folder, a name and a
  content type) is saved in the database (its WebDAV login encrypted, [credentials.md](credentials.md)), then indexed in the background ([indexing.md](indexing.md)). Paired devices are kept in the
  [database](database.md) (`MEDIAD_DB`, see [authentication.md](authentication.md)).
- An index walks the share (`library/webdav.py`, WebDAV `PROPFIND` with depth 1, recursively) or the
  folder, keeps the video files (`library/recognize.py`, by extension) and the subtitle files next to
  them ([subtitles.md](subtitles.md)), applies what changed to the
  database and recognizes each new file name ([catalogue.md](catalogue.md)). The TMDB enrichment
  follows, once per distinct title ([enrichment.md](enrichment.md)), then the metadata extensions for
  what TMDB does not know; if TMDB fails, the library stays usable without metadata.
- At startup, the daemon reads its settings, opens the database and applies the missing migrations,
  then registers the service over mDNS (`api/mdns.py`) and unregisters it at
  shutdown, even when the lifespan ends with an error ([discovery.md](discovery.md)).
- A failing sub folder on the share does not fail the index: it is skipped and counted in the index
  progress. Only an unreachable or refused root fails it. The walk stops at 20 folders
  deep (a symlink loop on the share), reported the same way.
- The player channel (`/ws/player`) holds one registered player at a time, in memory. A newer
  registration replaces the previous one; the registration and what it played are forgotten when
  the player disconnects. The socket it replaces is closed with code `1000`. Each report is
  published on `/ws/events`. See [player-channel.md](player-channel.md) and [events.md](events.md).
  The position of a library media is saved for the active profile on the way, in the database
  ([progress.md](progress.md)).
- A media file is streamed through the daemon (`GET /sources/{id}/stream`): it fetches the file from
  the WebDAV source with the source credentials and relays the body chunk by chunk, so the clients
  never hold the share password and nothing is loaded in memory. A file of a local source goes
  through the same route, read from the disk. See [streaming.md](streaming.md).

Recognition, in short: an ordered table of rules, one example each, tries the file name and its
folders (`SxxEyy`, `1x02`, season folders, years, release tags...); a name no rule knows is flagged
to review. The rules and how to add one: [recognition.md](recognition.md).

## Pages

| Page | What is in it |
|---|---|
| [api.md](api.md) | The routes, who may call them, and the error format |
| [control-api.md](control-api.md) | Control API reference: the playback commands and the remote keys with examples, the messages and events they lead to, every error code |
| [api-client.md](api-client.md) | The generated Dart client (`packages/api_client`) and how to regenerate it |
| [authentication.md](authentication.md) | Local token, device tokens, pairing code and QR code, lockout, revocation, how to test |
| [discovery.md](discovery.md) | mDNS announcement: service, TXT record (`api`, `id`), address rules, goodbye on stop, how to check it |
| [extension-runtime.md](extension-runtime.md) | Extensions: how Deno is launched, the JSON-RPC protocol and its bounds, the lifecycle, the tests |
| [widgets.md](widgets.md) | The home-screen widgets of the extensions: when they are asked, what is checked and kept, their routes |
| [network-sources.md](network-sources.md) | WebDAV shares: adding one, the connection check and its outcomes, indexing, streaming, logins, the demo share and its tests |
| [streaming.md](streaming.md) | `GET /sources/{id}/stream`: Range, validation, limits |
| [subtitles.md](subtitles.md) | External subtitle files: which video they belong to, language and flags, `GET /media/{id}/subtitles` |
| [credentials.md](credentials.md) | Share logins encrypted in the database: the key file, a login that cannot be read, the leak tests |
| [player-channel.md](player-channel.md) | `/ws/player` protocol between the daemon, the player and the remotes |
| [events.md](events.md) | `/ws/events`: the snapshot and the real-time events every client receives |
| [data-model.md](data-model.md) | Target database model: entity diagram and field dictionary |
| [recognition.md](recognition.md) | File name recognition: the rules in order, how to add one, the hard cases |
| [music.md](music.md) | Audio files: the tags read (tinytag), WebDAV ranges, embedded covers, the folder tree rules |
| [catalogue.md](catalogue.md) | What each indexed file is: movie, series, season, episode, files to review |
| [enrichment.md](enrichment.md) | TMDB details after each index run: key, language, attribution, when an item is asked, and the metadata extensions |
| [profiles.md](profiles.md) | Profiles of the household: rules, routes, child profiles, their code and what they see, avatars and their licences |
| [progress.md](progress.md) | Playback progress per profile: when it is saved, the watched rules, resume and « continue watching » |
| [image-cache.md](image-cache.md) | Posters and backdrops downloaded once, `GET /images/{id}`, the cap and the eviction, offline behaviour |
| [database.md](database.md) | SQLite file, connection settings, migrations and how to add one |
| [configuration.md](configuration.md) | Environment variables and the event log |
| [run-and-test.md](run-and-test.md) | Commands to run, test, package and containerize the daemon |
| [known-limits.md](known-limits.md) | Shortcuts and what is not verified |
