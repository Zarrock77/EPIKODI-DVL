# Daemon: profiles

Part of the [daemon documentation](README.md). User story #130, tasks #299 (profiles), #300
(active profile) and #303 (separation of the data); user story #131 (parental control), tasks #453 (child
profiles and their code), #454 (what a child profile sees) and #457 (tests through the API).

The page for a parent is [Profiles and parental control](../user/profiles.md); the screens of the TV are in
[desktop profiles](../desktop/profiles.md).

Each member of the household has a profile. The daemon owns them (ADR 0002, rule 1): resume points,
favourites and settings are kept per profile (ADR 0005), and clients only show what the API returns.

## Rules

- **There is always at least one adult profile.** The migration `0006_profiles.sql` creates
  « Profile 1 », an adult one, once, on a fresh install and on a database migrated from an older
  version. Deleting the last profile is refused (`409`, `last_profile`), and so is deleting the last
  adult profile or making it a child (`409`, `last_adult_profile`). Per-profile data always has a
  profile to belong to, and a household is never left with child profiles only.
- **Name**: spaces around it are removed, then 1 to 30 characters. Two profiles cannot have the same
  name, whatever the case (`409`, `name_taken`); a profile may change the case of its own name. The
  case is ignored for ASCII letters only (SQLite `NOCASE`).
- **Avatar**: `null` shows the initial of the name (the default), or the name of an image shipped
  with the daemon (see below). Another value is refused (`400`, `unknown_avatar`).
- **Deleting a profile deletes its data**: every per-profile table refers to `profile` with
  `ON DELETE CASCADE` (today `profile_setting` and `progress`; `favourite` and `playlist` come with
  their stories).
- **Who may do what**: any token reads the profiles, the active profile and the avatars, so the
  phone can show who is watching; creating, changing, deleting and activating a profile needs the
  local token (the TV). See the permission table of ADR 0004.

## Active profile

There is one TV, so one active profile, and it applies to every client.

- The TV activates a profile with `POST /profiles/{profile_id}/activate`; every client reads it with
  `GET /profiles/active`. It is kept in the database (table `active_profile`), so after a restart the
  last profile is still active and the profile screen can preselect it (#301).
- **Per-profile routes use the active profile on the daemon side**, whichever client calls: a phone
  never sends a profile id (ADR 0003, section 4). They read it with `active_profile_id`
  (`mediad/api/profiles.py`); `GET /continue-watching` is the first one. The progress shown in the
  catalogue and saved from the player is the one of the active profile too ([progress.md](progress.md)).
- **Before the TV chose a profile** (a fresh install), there is no active profile: `GET
  /profiles/active` and every per-profile route answer `409` `no_active_profile`. A client then asks
  the user to choose a profile on the TV.
- **Deleting the active profile** makes the oldest remaining profile active, in the same transaction.
  Deleting another profile leaves the active one as it is.
- **Every client is told**: the event `profile.changed` carries the active profile when it is another
  one, or when it was itself changed (renamed, or made a child); the `snapshot` of `/ws/events` gives it
  too, `null` before the TV chose one ([events.md](events.md)).

## Child profiles and their code

A child profile has a **maximum rating** (`max_age_rating`: 0, 10, 12 or 16) and a **code** of 4 digits.
The rules are in the daemon, so no client can go around them.

| Action | Without the code |
|---|---|
| Enter a child profile | allowed |
| Leave it (activate any other profile, child or adult) | refused: the code of the profile to leave |
| Create, change or delete a profile **while a child profile is active** | refused, even with the code: leave it first (`403` `child_profile_active`) |
| Change a child profile (name, avatar, rating, code, or make it an adult) or delete it, from an adult profile | refused: the code of that child profile |
| Change its theme and its subtitle settings | allowed, from any profile |

The active profile is kept across restarts, so the code is also needed on « Who is watching? » when the
app starts again in a child profile.

**Sending the code.** One way for every protected route: the header `X-Profile-Pin` (a `DELETE` has no
body). The answers:

| Status, `code` | When |
|---|---|
| `403` `pin_required` | No code was sent: the client asks for it, then sends the same request again. Not counted as a wrong code |
| `403` `wrong_pin` | Not the code |
| `429` `too_many_attempts` | 5 wrong codes for this profile: for 5 minutes its code is not looked at, right or wrong. `Retry-After` gives the seconds left |

The right code sets the count back to 0. The count is the one of the pairing code
(`AttemptLimit`, `mediad/api/attempts.py`), per child profile here. It is in memory.

**Setting the code.** `pin` in the body of `POST` and `PATCH /profiles`. A new child profile needs one
(`422` without it). On a change, `null` keeps the code the child profile has: it can never be read back.
A child profile made an adult loses its rating and its code.

**Storing it.** `profile.pin_hash` holds a random salt of 16 bytes, then the `scrypt` hash of the code
(standard library, `mediad/profiles/parental.py`). The code is in no answer, no log and not in the
database. A code of 4 digits has 10,000 values: the slow hash and the limit of attempts make guessing
long, they do not make it impossible for someone who copies the database
([known-limits.md](known-limits.md)).

**A forgotten code** is replaced on the computer of the daemon, by the program itself. It asks for the
new code twice, without showing it:

```
mediad set-child-code "Tom"                    # the installed program
uv run python -m mediad set-child-code "Tom"   # from the sources, in daemon/
```

It opens the database of `MEDIAD_DB` (the default one when unset) and works while the daemon runs. The
old code is not asked: who can run it can open the database anyway.

## What a child profile sees

Decided by the Product Owner on 2026-12-09, and the same for the TV, a phone and an extension, since the
daemon filters.

| Content | Child profile |
|---|---|
| A movie or a series with an age rating up to the maximum | shown |
| An episode | as its series: TMDB rates no episode |
| A movie or a series above the maximum | hidden |
| A movie or a series **without a rating** (TMDB has none, or was never asked) | hidden |
| A video that was not recognised (`to_review`), or not in the catalogue yet | hidden: it has no rating at all |
| Music: tracks, albums and their covers | shown, all of it: music has no age rating |

An adult profile sees everything, and so does every client before the TV chose a profile.

**Hidden means as if it were not in the library**: not in a list, not counted in a `total`, and a `404` by
its id, with the same answer as an unknown one. Its subtitles, its images and its files are hidden too:
`GET /sources/{id}/stream` looks its `path` up in the index, so a child profile only gets the files the
index knows, by their exact path. An image is shown when something the profile may see uses it.

**A play command** (`POST /player/play`) carries a free URL or file path, so it is checked too. A child
profile only plays a file of the index it may see, named by its real location: the folder or the address
of its source, then its path. A video of an extension has no file: it is played from the address the
extension gave, written exactly as in the index. Everything else is the `404` of an unknown media: a file above the rating,
another spelling, another server. The stream URL of the daemon is refused as well, as the daemon cannot tell
which addresses lead to itself; the `media_id` of #163 will be the way to play an item from a phone. An
adult profile plays any URL, as before.

**What stays open to any token** under a child profile, on purpose, as it gives no content:
`GET /sources` (names and addresses), `POST` and `GET /sources/{id}/index` (start an index, counts of files),
`GET /player` (what plays now) and the other playback commands and keys, which act on what the TV
shows, and `GET /extensions` with `GET /extensions/{id}/settings` (the installed extensions and their settings),
`GET /widgets` with `GET /extensions/{id}/assets/{name}` (their home-screen cards and the images of these;
a card is not filtered, see [widgets.md](widgets.md)). The `GET` ones are listed in `NO_CONTENT` of
`tests/test_parental_control.py`.

Without a TMDB token nothing has a rating, so a child profile has no movie and no series, only the music.

**The rule is in one place**, `mediad/profiles/parental.py`, as SQL conditions that read the active profile
themselves:

| Function | For a query on |
|---|---|
| `rating_allowed(column)` | movies or series, by their `age_rating` |
| `media_allowed(column)` | files, by their `media.id` |
| `image_allowed(column)` | images, by their `image.id` |
| `path_allowed(db, source, path)` | one file to stream |
| `location_allowed(db, url)` | one play command, by the real location of the file |

**Rule for every new route that gives content** (genres and years #116, search #117, favourites #118, the
extension API #459): put one of these conditions in its query, and in the query of its `total`. Never
filter afterwards in Python (the pages and the totals would be wrong) nor in a client. Then add the route
to the `CONTENT` table of `tests/test_parental_control.py`, or to `NO_CONTENT` when it gives nothing of the
library: a `GET` route in neither table fails the tests.

## Data kept per profile

History, favourites, lists, progress and settings belong to one profile: two members of the
household never see each other's, and deleting a profile leaves the others' data as it was. The
switch on the TV ([desktop profiles](../desktop/profiles.md#switching-profile-from-the-app)) only
changes the active profile; the daemon then answers every client for that profile.

| Data | Where | State |
|---|---|---|
| Playback progress and watched mark | `progress` | Read through the catalogue and `GET /continue-watching` ([progress.md](progress.md)) |
| History (« Continue watching ») | `progress`, last saved first | Same table |
| Settings of a profile | `profile_setting` | `GET` and `PATCH /profiles/{profile_id}/settings`, see [below](#settings-of-a-profile) |
| Favourites, lists | `favourite`, `playlist` | Come with #118 |

**Rule for every new per-profile table** (favourites and lists of #118 first):

- a `profile_id` column that refers to `profile` with `ON DELETE CASCADE`, so the data goes with its
  profile and only with it;
- its routes read the profile with `active_profile_id` on the daemon side and never take a profile
  id from the client, so a phone acts on the active profile;
- before the TV chose a profile they answer `409` `no_active_profile`;
- a test in the style of the ones below: two profiles do not see each other's data, through the TV
  and a phone, and deleting one keeps the other's.

## Routes

| Method | Path | Answer |
|---|---|---|
| GET | `/profiles` | `{"items": [...]}` in creation order: `id`, `name`, `avatar`, `avatar_url`, `created_at`, `is_child`, `max_age_rating` (`null` for an adult) |
| POST | `/profiles` | Body `name`, and optional `avatar`, `is_child`, `max_age_rating` and `pin`. `201` with the profile |
| PATCH | `/profiles/{profile_id}` | Same body: what the profile should be. `200` with the profile. Code of a child profile |
| DELETE | `/profiles/{profile_id}` | `204`; `409` `last_profile` or `last_adult_profile`. Code of a child profile |
| GET | `/profiles/active` | The active profile; `409` `no_active_profile` before the TV chose one |
| POST | `/profiles/{profile_id}/activate` | Make the profile active for every client. `200` with the profile. Code of the child profile that is left |
| GET | `/profiles/{profile_id}/settings` | Every setting of the profile, defaults included. Any token |
| PATCH | `/profiles/{profile_id}/settings` | Body: some keys. `200` with every setting. Local token |
| GET | `/avatars` | `{"items": [...]}`: `name`, `label` (spoken name), `url` |
| GET | `/avatars/{name}` | The SVG image (`image/svg+xml`), cached a week by the client |

A change sends every field, as the generated Dart client always does: a missing `avatar` means `null`,
the initial, and a missing `is_child` means an adult profile. Only `pin` is different: `null` keeps the
code. A client uses `avatar_url` and `url` as returned, with its token, and never
builds them. An unknown profile or avatar is a `404`.

## Settings of a profile

User story #154, task #386. The settings that follow a member of the household: the theme of the TV
and the subtitle style (#122). They are a closed list, typed and validated by the daemon
(`ProfileSettings` in `mediad/api/profiles.py`); a client cannot store a key of its own.

| Key | Type and rule | Default |
|---|---|---|
| `theme` | Id of a theme the desktop app ships: `veillee` or `repere` ([themes](../desktop/themes.md)) | `veillee` |
| `subtitle_size` | Percent of the Subtitle text style (ui-spec 4), 50 to 200 | `100` |
| `subtitle_color` | `#RRGGBB` or `#RRGGBBAA`, upper case | `#FFFFFF` |
| `subtitle_background` | `#RRGGBB` or `#RRGGBBAA`, upper case | `#000000C7` (`scrim`, black at 78 %) |
| `subtitle_delay_ms` | Milliseconds, -60000 to 60000; positive shows the subtitles later | `0` |

- `GET` answers every key, with its default when the profile never set it. Any token reads them,
  so a phone can show them.
- `PATCH` is a partial change: only the keys in the body change, and `null` resets a key to its
  default (its row is deleted). An unknown key or a wrong value is a `422` and nothing is saved. It
  needs the local token, like every other change of a profile.
- The generated Dart client sends every key of `ProfileSettingsChange`, `null` included, so a call
  through it resets the keys it does not set. A client that changes one key sends that key only, in
  a raw request (the desktop app does for `theme`, and sends the four `subtitle_*` keys together); a
  key never sent keeps following the daemon default.
- The desktop app offers a smaller set of subtitle values than the daemon accepts (sizes 75 to 200 %,
  four colours, three backgrounds, -5 s to +5 s); it reads any other value as the nearest one it
  offers ([desktop settings](../desktop/settings.md#subtitles)).
- A change of at least one key publishes `profile.settings_changed` with the `profile_id` on
  `/ws/events` ([events.md](events.md)), so the TV applies a change made from another client.
- The values are stored as JSON text in `profile_setting`, one row per key that was set. A key the model no longer has is ignored when read. Adding a key is an additive
  change (ADR 0003, section 5): a new field with a default.
- The theme list is fixed in the daemon (`THEMES`). `shortcut:` a theme shipped by an extension
  (#149) has to be added to it.
- Per profile id, unlike the other per-profile routes that use the active profile: the TV changes
  the settings of the profile it shows, and a phone reads those of the active one through
  `GET /profiles/active` first.

## Avatars

The images are in `daemon/mediad/profiles/avatars/`, listed with their spoken label in
`mediad/profiles/__init__.py` (a test checks that the list and the files match). They are part of the
product, not of the image cache of ADR 0005: they need no network and are never evicted. The
packaged daemon ships the folder (`scripts/build_exe.py`).

| Name | Image | Source and licence |
|---|---|---|
| `dvl` | The DVL app icon, square corners (`dvl-icone-app-dark-carre.svg`) | Our own logo ([logo.md](../design/logo.md)) |
| `fox`, `owl`, `cat`, `dog`, `panda`, `tiger`, `koala`, `frog`, `rabbit`, `lion`, `bear`, `penguin` | Animal faces from Twemoji 17.0.3 (`assets/svg/`, drawings unchanged) | Twemoji, copyright Twitter, Inc and other contributors, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), from [jdecked/twemoji](https://github.com/jdecked/twemoji) |

CC BY 4.0 asks for credit: a screen that lets the user choose an avatar shows « Animal avatars:
Twemoji, CC BY 4.0 » (#302), as this page and the profile form of the desktop app do.

The images are SVG: a client draws them with an SVG renderer. The desktop app uses `flutter_svg`
([desktop profiles](../desktop/profiles.md)); the mobile app does not show avatars yet.

## Code and tests

- Tables: `mediad/migrations/0006_profiles.sql` (`profile`, `profile_setting`, `active_profile`;
  fields in [data-model.md](data-model.md)). `pin_hash` is never exposed.
- Routes: `mediad/api/profiles.py`. Precise error codes use `ApiError` (`mediad/api/errors.py`). The hash of
  the code and the filter: `mediad/profiles/parental.py`. The `set-child-code` command: `mediad/__main__.py`.
- Tests: `tests/test_profiles.py` (first profile, restart, create, change, name and avatar rules,
  deletion with its data, last profile, avatars, the settings (defaults, change, reset, `422`, the event, deleted with their profile); no active profile at first, a phone answered for
  the profile the TV chose, the active profile kept across a restart and after a deletion; child
  profiles: each protected action with the right code, a wrong one and none, the limit of attempts, the
  last adult profile, the code searched in the answers, the log and the database, the events, the
  `set-child-code` command), `tests/test_age_filter.py` (each rating against each maximum, an episode, a
  video not recognised, the music, the totals, the images, the streams by path),
  `tests/test_parental_control.py` (every `GET` route with the token of the TV and of a phone, the ways out
  without the code, with a wrong one, after too many, after a restart and from a phone, a lowered rating, the
  play commands for each file of a folder and of a share, other names for a hidden file, and the videos of
  an extension by their address; the
  filter of each route was removed once by hand, and a test failed each time, on 2026-12-14), and the
  permission tables of `tests/test_auth.py`. The separation of the data is tested in
  `tests/test_progress.py` (two profiles, read by the TV and a phone, and a deletion that keeps the
  other's progress) and in `tests/test_profiles.py` (a deletion keeps the other's settings).
