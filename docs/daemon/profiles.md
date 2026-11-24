# Daemon: profiles

Part of the [daemon documentation](README.md). User story #130, task #299.

Each member of the household has a profile. The daemon owns them (ADR 0002, rule 1): resume points,
favourites and settings are kept per profile (ADR 0005), and clients only show what the API returns.

## Rules

- **There is always at least one profile.** The migration `0005_profiles.sql` creates « Profile 1 »,
  once, on a fresh install and on a database migrated from an older version. Deleting the last
  profile is refused (`409`, `last_profile`), so per-profile data always has a profile to belong to
  and no client has to handle « no profile ».
- **Name**: spaces around it are removed, then 1 to 30 characters. Two profiles cannot have the same
  name, whatever the case (`409`, `name_taken`); a profile may change the case of its own name. The
  case is ignored for ASCII letters only (SQLite `NOCASE`).
- **Avatar**: `null` shows the initial of the name (the default), or the name of an image shipped
  with the daemon (see below). Another value is refused (`400`, `unknown_avatar`).
- **Deleting a profile deletes its data**: every per-profile table refers to `profile` with
  `ON DELETE CASCADE` (today `profile_setting`; `progress`, `favourite` and `playlist` come with
  their stories).
- **Deleting the active profile** (decided here, built with the active profile in #300): the daemon
  switches to the oldest remaining profile and announces it with the `profile.changed` event.
- **Who may do what**: any token reads the profiles and the avatars, so the phone can show who is
  watching; creating, changing and deleting a profile needs the local token (the TV). See the
  permission table of ADR 0004.

## Routes

| Method | Path | Answer |
|---|---|---|
| GET | `/profiles` | `{"items": [...]}` in creation order: `id`, `name`, `avatar`, `avatar_url`, `created_at` |
| POST | `/profiles` | Body `name`, `avatar` (optional, `null` by default). `201` with the profile |
| PATCH | `/profiles/{profile_id}` | Body `name` and `avatar`: what the profile should be. `200` with the profile |
| DELETE | `/profiles/{profile_id}` | `204`; `409` `last_profile` for the last one |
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
Twemoji, CC BY 4.0 » (#302), as this page does.

The images are SVG: a client draws them with an SVG renderer (`flutter_svg` in the apps, added by
the task that first shows an avatar).

## Code and tests

- Tables: `mediad/migrations/0005_profiles.sql` (`profile`, `profile_setting`; fields in
  [data-model.md](data-model.md)). The child columns `is_child`, `max_age_rating` and `pin_hash` are
  there for parental control (#131) and not exposed yet.
- Routes: `mediad/api/profiles.py`. Precise error codes use `ApiError` (`mediad/api/errors.py`).
- Tests: `tests/test_profiles.py` (first profile, restart, create, change, name and avatar rules,
  deletion with its data, last profile, avatars), and the permission tables of `tests/test_auth.py`.
