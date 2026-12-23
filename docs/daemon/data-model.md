# Daemon: data model

Part of the [daemon documentation](README.md). Why it is built this way: [ADR 0005](../adr/0005-data-storage-and-image-cache.md).

This is the target model shared by the scan, enrichment, profiles and extension stories. Each story
adds its tables as a numbered migration (`daemon/mediad/migrations/`); a table is only created by the
story that uses it. Today `devices` (`0001_init.sql`), `source` and a reduced `media` (`0002_media.sql`, `0003_media_fingerprint.sql`, `0005_source.sql`, see [indexing.md](indexing.md)), the identity columns of `movie`, `series`, `season` and `episode` (`0004_catalogue.sql`, see [catalogue.md](catalogue.md)), and `profile`, `profile_setting` and `active_profile` (`0006_profiles.sql`, see [profiles.md](profiles.md)), the metadata columns with the genres and the cast (`0007_metadata.sql`, see [enrichment.md](enrichment.md)), `progress` (`0008_progress.sql`, see [progress.md](progress.md)), `image` (`0009_images.sql`, see [image-cache.md](image-cache.md)), `daemon` (`0010_daemon.sql`, see [discovery.md](discovery.md)), `subtitle` (`0011_subtitle.sql`, see [subtitles.md](subtitles.md)) `artist`, `album`, `track` and `album_genre` (`0012_music.sql`, see [music.md](music.md)), `extension` and `extension_permission` (`0013_extensions.sql`, see [extension-runtime.md](extension-runtime.md)), the `fetched_at` dates of the TMDB data (`0014_tmdb_fetched_at.sql`, see [enrichment.md](enrichment.md#how-long-tmdb-data-is-kept)), the videos of source extensions (`0015_extension_sources.sql`, see [indexing.md](indexing.md#videos-of-an-extension)), and `extension_setting` (`0016_extension_setting.sql`, see [extension-runtime.md](extension-runtime.md#settings)) exist. `0005_source.sql` dropped the `media` rows written before
it (their source ids were in memory) and the `movie`, `series`, `season` and `episode` rows
recognised from them: adding the sources again rebuilds the index and the catalogue. How migrations
run: [database.md](database.md).

## Entity diagrams

Three diagrams, one per area, so that each stays readable. Only the keys and a few main fields are
drawn; every field and link is also in the dictionary below, which is the text alternative. When the
model changes, edit the diagram with it ([diagram rules](../diagrams.md)).

### Library

```mermaid
erDiagram
    accTitle: Library entities
    accDescr: A source contains media files. A media file is a movie, an episode, a track or a podcast episode. Series have seasons and episodes, artists have albums and tracks, genres link movies, series and albums.
    source ||--o{ media : contains
    media |o--o| movie : "is a"
    media |o--o| episode : "is a"
    media |o--o| track : "is a"
    media |o--o| podcast_episode : "plays"
    series ||--o{ season : has
    season ||--o{ episode : has
    artist ||--o{ album : releases
    album ||--o{ track : has
    artist ||--o{ track : performs
    podcast ||--o{ podcast_episode : has
    genre }o--o{ movie : "movie_genre"
    genre }o--o{ series : "series_genre"
    genre }o--o{ album : "album_genre"

    source {
        int id PK
        text kind
        text url
    }
    media {
        int id PK
        int source_id FK
        text path
        text fingerprint
    }
    movie {
        int id PK
        int media_id FK
        text title
        int age_rating
    }
    series {
        int id PK
        text title
        int age_rating
    }
    season {
        int id PK
        int series_id FK
        int number
    }
    episode {
        int id PK
        int season_id FK
        int media_id FK
        int number
    }
    artist {
        int id PK
        text name
    }
    album {
        int id PK
        int artist_id FK
        text title
    }
    track {
        int id PK
        int album_id FK
        int artist_id FK
        int media_id FK
    }
    podcast {
        int id PK
        text feed_url
    }
    podcast_episode {
        int id PK
        int podcast_id FK
        int media_id FK
        text guid
    }
    genre {
        int id PK
        text name
    }
```

The genre links are junction tables (`movie_genre`, `series_genre`, `album_genre`), drawn as
many-to-many links. Images are not drawn: `movie`, `series`, `season`, `album` and `podcast` point to `image`
through their image columns (`poster_image_id`, `cover_image_id`, `image_id`...; see the dictionary).

### Profiles

```mermaid
erDiagram
    accTitle: Profiles entities
    accDescr: A profile keeps playback progress, favourites, playlists and settings. A playlist lists media.
    profile ||--o{ progress : keeps
    media ||--o{ progress : "resumed at"
    profile ||--o{ favourite : marks
    profile ||--o{ playlist : owns
    playlist ||--o{ playlist_item : lists
    media ||--o{ playlist_item : "listed in"
    profile ||--o{ profile_setting : has

    profile {
        int id PK
        text name
        int is_child
        int max_age_rating
    }
    progress {
        int profile_id PK, FK
        int media_id PK, FK
        int position_ms
        int watched
    }
    favourite {
        int profile_id PK, FK
        text item_kind PK
        int item_id PK
    }
    playlist {
        int id PK
        int profile_id FK
        text name
    }
    playlist_item {
        int id PK
        int playlist_id FK
        int media_id FK
        int position
    }
    profile_setting {
        int profile_id PK, FK
        text key PK
        text value
    }
    media {
        int id PK
    }
```

`favourite` points to an item of several kinds (`item_kind`, `item_id`), so it has no foreign key to
the library: see the cleaning rules.

### Extensions and devices

```mermaid
erDiagram
    accTitle: Extensions and devices entities
    accDescr: An extension has granted permissions. Paired devices stand alone.
    extension ||--o{ extension_permission : granted
    extension ||--o{ extension_setting : set

    extension {
        text id PK
        text name
        text version
        text state
    }
    extension_permission {
        text extension_id PK, FK
        text permission PK
    }
    extension_setting {
        text extension_id PK, FK
        text setting_id PK
        text value
    }
    devices {
        text id PK
        text name
        blob token_hash
    }
```

`devices` (ADR 0004) links to nothing. Neither does `daemon` (one row, the daemon id), which is not drawn.

## Conventions

- Every table has `id INTEGER PRIMARY KEY` unless stated. Foreign keys are `<table>_id`.
- Dates: ISO 8601 text in UTC. Durations and positions: integers in ms (`_ms`). Sizes: bytes.
  Booleans: `0`/`1`. Text is stored as given; sort keys (`sort_title`, `sort_name`) are lower case
  without leading articles.
- `locked = 1` on a catalogue row means a user correction: enrichment never overwrites it (#104).
- `age_rating` is an age (`0`, `10`, `12`, `16`, `18`); `NULL` means unknown.

## Field dictionary

### Library

| Table | Field | Meaning |
|---|---|---|
| `source` | `kind` | `local` (folder), `webdav`, or `extension` (the videos of a `source` extension) |
| | `extension_id` | For `extension` only (unique): the source is created with the extension and deleted with it; its `url` is empty |
| | `url` | Folder path or share URL, never with a login inside |
| | `name` | Label shown to the user |
| | `content` | What the user says the source holds: `movies`, `series` or `mixed`. A hint only: video and audio files are indexed whatever it says, so a music folder is `mixed` (#98, [music.md](music.md)) |
| | `credential_ref` | The encrypted login, `fernet:<token>` ([credentials.md](credentials.md), ADR 0008); `NULL` without login |
| | `last_scan_at` | End of the last complete scan (index without a skipped folder) |
| `media` | `source_id` | Source holding the file; `NULL` for a remote podcast episode |
| | `path` | Path inside the source, as a scan returns it (unique with `source_id`); for a video of an extension, the id the extension gives it |
| | `url`, `license`, `author` | A video of an extension only: the `https` address the player opens, its licence and author. `NULL` for a file |
| | `remote_url` | Media URL when there is no source (podcast enclosure) |
| | `kind` | `video` or `audio` |
| | `size`, `mtime` | Size and modification date reported by the source |
| | `fingerprint` | Hash of the size and the first and last 64 KB, to spot a moved or replaced file |
| | `duration_ms` | Length once known (tags or player) |
| | `status` | `ok` or `missing` (not seen in the last scan; kept so progress is not lost) |
| | `added_at` | First time the file was seen |
| | `recognized_path` | Path the catalogue rows were recognised from; `NULL` until the first recognition |
| | `to_review` | `1` when no recognition rule knew the file: it has no catalogue row and waits for a user correction (#104) |
| `subtitle` | `media_id`, `path` | A subtitle file next to a video (unique pair); its language and flags are read from `path` ([subtitles.md](subtitles.md)) |
| `movie` | `media_id` | The file (unique) |
| | `title`, `sort_title`, `original_title`, `year` | Identity |
| | `overview`, `runtime_ms`, `age_rating` | Details shown and used by parental control |
| | `rating` | TMDB vote average, or the rating of an extension, 0 to 10 (`NULL` without votes) |
| | `tmdb_id`, `poster_image_id`, `backdrop_image_id` | Provider id and cached images ([image-cache.md](image-cache.md)) |
| | `metadata_extension`, `attribution` | For details given by a metadata extension: its id and the notice to show with them, kept when it is removed; `NULL` for TMDB (`0017_extension_metadata.sql`, [enrichment.md](enrichment.md#metadata-extensions)) |
| | `match` | `NULL` (not asked yet), `auto`, `none` (not found) or `manual`; see [enrichment.md](enrichment.md) |
| | `fetched_at` | When TMDB was last asked for it (ISO 8601 UTC): refreshed after 150 days, deleted after 180; `NULL` for details given by an extension ([ADR 0011](../adr/0011-keeping-tmdb-data-6-months-at-most.md)) |
| | `locked` | User correction |
| `series` | `title`, `sort_title`, `year`, `overview`, `age_rating`, `rating`, `tmdb_id`, `metadata_extension`, `attribution`, `poster_image_id`, `backdrop_image_id`, `match`, `fetched_at`, `locked` | One TV series |
| `season` | `series_id`, `number`, `title`, `overview`, `poster_image_id`, `match`, `fetched_at` | Season `0` holds the specials; `match` goes back to `NULL` when an episode joins it |
| `episode` | `season_id`, `media_id`, `number`, `title`, `overview`, `air_date`, `age_rating`, `tmdb_id`, `locked` | One episode file; `age_rating` `NULL` inherits the series one (not stored yet: TMDB gives none) |
| `artist` | `name`, `sort_name`, `mbid` | MusicBrainz id when enriched (#101) |
| `album` | `artist_id`, `title`, `sort_title`, `year`, `mbid`, `cover_image_id`, `locked` | `artist_id` is the album artist (`NULL` when unknown); one album per album artist and title |
| `track` | `album_id`, `artist_id`, `media_id`, `title`, `disc`, `number`, `duration_ms`, `mbid`, `lyrics` | From the audio tags (#98); `lyrics` text when available (#126) |
| `genre` | `name` | Unique; linked through `movie_genre`, `series_genre`, `album_genre` (two ids each) |
| `movie_cast`, `series_cast` | `movie_id` or `series_id`, `position`, `name`, `character` | Main cast in billing order (position `0` first), from TMDB |
| `podcast` | `feed_url`, `title`, `author`, `description`, `image_id`, `last_fetched_at` | One subscription (#127) |
| `podcast_episode` | `podcast_id`, `guid`, `title`, `published_at`, `duration_ms`, `media_id` | `guid` unique per podcast; `media_id` points to a remote or downloaded `media` |
| `image` | `url` | Provider URL at the original size (unique); see [image-cache.md](image-cache.md) |
| | `thumb_file`, `large_file` | File names in `cache/images/`, `NULL` when evicted or never fetched |
| | `bytes`, `last_used_at` | Size of the files on disk (`0` when evicted) and last request, for the cap and the eviction order |
| | `fetched_at` | When the files of a TMDB image were downloaded; `NULL` without files, for an embedded cover and for a poster given by an extension ([image-cache.md](image-cache.md#how-long-tmdb-images-are-kept)) |

### Profiles

| Table | Field | Meaning |
|---|---|---|
| `profile` | `name` | Shown on the profile screen; unique whatever the case (`COLLATE NOCASE`) |
| | `avatar` | Name of an avatar shipped with the daemon, `NULL` for the initial of the name ([profiles.md](profiles.md)); not an `image` row |
| | `is_child`, `max_age_rating` | Parental control (#131) |
| | `pin_hash` | Salt and `scrypt` hash of the code of a child profile, never the code ([profiles.md](profiles.md#child-profiles-and-their-code)) |
| | `created_at` | |
| `progress` | `profile_id`, `media_id` | Primary key of the table (one row per profile and file); deleted with either |
| | `position_ms` | Where to resume; `0` for none (under 30 s, or watched). Rules in [progress.md](progress.md) |
| | `duration_ms` | Length as the player reported it; `0` when unknown |
| | `watched`, `watched_at` | Seen to the end (past 90 %, or the player reported `ended`), and the last time; marking by the user comes later |
| | `updated_at` | Last save; also gives the history and "continue watching" |
| `favourite` | `profile_id`, `item_kind`, `item_id` | `item_kind` is `movie`, `series`, `album`, `artist`, `track` or `podcast`; primary key of the three |
| `playlist` | `profile_id`, `name`, `created_at` | |
| `playlist_item` | `playlist_id`, `position`, `media_id` | Order inside the playlist |
| `profile_setting` | `profile_id`, `key`, `value` | Per-profile settings (theme, subtitle style), value as JSON text; a key without a row has its default ([profiles.md](profiles.md#settings-of-a-profile)) |
| `active_profile` | `profile_id` | The profile active for every client; one row (`id` = 1), `NULL` until the TV chooses one |

### Extensions and devices

| Table | Field | Meaning |
|---|---|---|
| `extension` | `id` | Text identifier from the manifest (primary key) |
| | `name`, `version`, `type`, `api_version`, `author` | Copied from the validated manifest (#135) |
| | `path` | Install folder |
| | `state` | `installed`, `running`, `stopped` or `failed` (ADR 0006, section 7) |
| | `installed_at` | |
| | `titles_missed` | `1` when unknown titles may have been marked not found without this extension (just installed, stopped, failed): a metadata extension is asked for them when it starts ([enrichment.md](enrichment.md#metadata-extensions)) |
| | `failure_reason`, `failure_detail`, `failed_at` | Its last failure, `NULL` before the first one; kept once it runs again. Created by `0018_extension_failure.sql` ([extension-runtime.md](extension-runtime.md#failures)) |
| `extension_permission` | `extension_id`, `permission`, `granted_at` | One row per permission accepted by the user (#142); deleted with its extension. Created by `0013_extensions.sql` ([extension-runtime.md](extension-runtime.md)) |
| `extension_setting` | `extension_id`, `setting_id`, `value` | The value the user gave to a setting of the manifest, as JSON (a text or a number); a setting without a row has its default. The same for every profile, in clear (no secret setting, ADR 0006 section 5); deleted with its extension. Created by `0016_extension_setting.sql` ([extension-runtime.md](extension-runtime.md#settings)) |
| `devices` | `id`, `name`, `token_hash` | Paired phones (ADR 0004, issue #26); text id |
| `daemon` | `id` | The daemon id: 32 hexadecimal characters, created once by the migration, one row ([discovery.md](discovery.md)) |

## Cleaning rules

- Deleting a source deletes its `media`, then their `movie`, `episode` and `track` rows (cascade);
  `progress` rows of those files go too. Today the `source` to `media` cascade (`0005_source.sql`), the `media` to `movie` and `episode`
  cascades (`0004_catalogue.sql`), the `media` to `subtitle` cascade (`0011_subtitle.sql`), the `media` and `profile` to `progress` cascades (`0008_progress.sql`)
  and the `media` to `track` cascade (`0012_music.sql`) exist.
- `favourite` and `playlist_item` cannot be foreign keys to several tables: the daemon deletes the
  rows that point to a deleted item in the same transaction.
- A file not seen by a scan is marked `missing`, not deleted, until the user removes the source or a
  later scan finds it moved (same `fingerprint`), in which case the row is updated and the progress
  kept.
