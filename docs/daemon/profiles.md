# Daemon: profiles

Part of the [daemon documentation](README.md). User story #130, tasks #299 (profiles), #300
(active profile) and #303 (separation of the data).

Each member of the household has a profile. The daemon owns them (ADR 0002, rule 1): resume points,
favourites and settings are kept per profile (ADR 0005), and clients only show what the API returns.

## Rules

- **There is always at least one profile.** The migration `0006_profiles.sql` creates « Profile 1 »,
  once, on a fresh install and on a database migrated from an older version. Deleting the last
  profile is refused (`409`, `last_profile`), so per-profile data always has a profile to belong to
  and no client has to handle « no profile ».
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
- The `profile.changed` event and the `profile_id` of the `snapshot` on `/ws/events` (ADR 0003,
  section 6) are not sent yet: that channel comes with #261 (`shortcut:` in the code).

## Data kept per profile

History, favourites, lists, progress and settings belong to one profile: two members of the
household never see each other's, and deleting a profile leaves the others' data as it was. The
switch on the TV ([desktop profiles](../desktop/profiles.md#switching-profile-from-the-app)) only
changes the active profile; the daemon then answers every client for that profile.

| Data | Where | State |
|---|---|---|
| Playback progress and watched mark | `progress` | Read through the catalogue and `GET /continue-watching` ([progress.md](progress.md)) |
| History (« Continue watching ») | `progress`, last saved first | Same table |
| Settings of a profile | `profile_setting` | Stored, no route yet: the settings screens come with their stories |
| Favourites, lists | `favourite`, `playlist` | Come with #118 |

**Rule for every new per-profile table** (favourites and lists of #118 first):

- a `profile_id` column that refers to `profile` with `ON DELETE CASCADE`, so the data goes with its
  profile and only with it;
- its routes read the profile with `active_profile_id` on the daemon side and never take a profile
  id from the client, so a phone acts on the active profile;
- before the TV chose a profile they answer `409` `no_active_profile`;
- a test in the style of the ones below: two profiles do not see each other's data, through the TV
  and a phone, and deleting one keeps the other's.


| Method | Path | Answer |
|---|---|---|
| GET | `/profiles` | `{"items": [...]}` in creation order: `id`, `name`, `avatar`, `avatar_url`, `created_at` |
| POST | `/profiles` | Body `name`, `avatar` (optional, `null` by default). `201` with the profile |
| PATCH | `/profiles/{profile_id}` | Body `name` and `avatar`: what the profile should be. `200` with the profile |
| DELETE | `/profiles/{profile_id}` | `204`; `409` `last_profile` for the last one |
| GET | `/profiles/active` | The active profile; `409` `no_active_profile` before the TV chose one |
| POST | `/profiles/{profile_id}/activate` | Make the profile active for every client. `200` with the profile |
| GET | `/avatars` | `{"items": [...]}`: `name`, `label` (spoken name), `url` |
| GET | `/avatars/{name}` | The SVG image (`image/svg+xml`), cached a week by the client |

A change sends both fields, as the generated Dart client always does: a missing `avatar` means
`null`, the initial. A client uses `avatar_url` and `url` as returned, with its token, and never
builds them. An unknown profile or avatar is a `404`.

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
  fields in [data-model.md](data-model.md)). The child columns `is_child`, `max_age_rating` and
  `pin_hash` are there for parental control (#131) and not exposed yet.
- Routes: `mediad/api/profiles.py`. Precise error codes use `ApiError` (`mediad/api/errors.py`).
- Tests: `tests/test_profiles.py` (first profile, restart, create, change, name and avatar rules,
  deletion with its data, last profile, avatars; no active profile at first, a phone answered for
  the profile the TV chose, the active profile kept across a restart and after a deletion), and the
  permission tables of `tests/test_auth.py`. The separation of the data is tested in
  `tests/test_progress.py` (two profiles, read by the TV and a phone, and a deletion that keeps the
  other's progress) and in `tests/test_profiles.py` (a deletion keeps the other's settings).
