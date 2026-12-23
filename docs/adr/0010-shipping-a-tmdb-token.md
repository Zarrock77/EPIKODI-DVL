# ADR 0010: Shipping a TMDB token with DVL

- **Status**: proposed, to be reviewed by the group
- **Date**: 2026-12-22 (decision taken by the group on 2026-12-14)
- **Decision makers**: the group: Jean-Jacques Delegue (`Zarrock77`), Stanislas (`stanislas-vaudois`),
  Côme le Masne de Chermont (`comelemasnedechermont`)
- **Depends on**: ADR 0005 (image cache), ADR 0007 (packaging workflow and installed layout)
- **Unblocks**: #516 (the token in the installers), #517 (the user guide without a personal token)

## Context

DVL fetches the posters and the film information from TMDB after each scan
([enrichment](../daemon/enrichment.md)). The daemon needs a TMDB "API Read Access Token" for this,
read from `TMDB_READ_TOKEN`. Today each user creates a TMDB account, asks for an API key and sets the
variable before starting DVL ([user guide](../user/film-information.md)). Few people will do it, and
without the token an installed DVL shows file names on gradients. User story #513 asks for the posters
right after installing, with nothing to set.

The TMDB API terms (version of 2023-10-20, read on 2026-12-22) and the developer FAQ say:

- **Nothing on whether an application may ship its token**, and nothing saying a token must be kept
  confidential. The licence is "non-exclusive, non-transferable, non-sublicensable" (section 1.A), and
  the rights "are personal to you and may not be transferred" (section 10.E).
- The API is free for non-commercial use, with attribution (FAQ). DVL is free and earns nothing.
- TMDB data must not be cached "for longer than 6 months" (section 1.C).
- The TMDB logo is required and must be less prominent than the logo of the application (section 3),
  in an "About" or "Credits" section (FAQ).

Jellyfin, a free media server, ships its TMDB key in its public code (the `ApiKey` constant of
[`TmdbUtils.cs`](https://github.com/jellyfin/jellyfin/blob/master/MediaBrowser.Providers/Plugins/Tmdb/TmdbUtils.cs)).

`CLAUDE.md` forbids any secret, API keys included, in the repository or its history.

## Options compared

| | 1. A token per user (today) | 2. One token of the project in the packages | 3. A server of the group between DVL and TMDB |
|---|---|---|---|
| What the user does | Creates a TMDB account, asks for a key, sets an environment variable | Nothing | Nothing |
| Posters after the first scan | Only for those who did the steps | Yes | Yes, while the server is up |
| Who can read the token | The user | Anyone who has a package | The group only |
| TMDB blocks the token | One user loses new information | Every user of the packages, until a new package | Every user, until the server gets a new token |
| What DVL depends on | TMDB | TMDB | TMDB and the server |
| What the group builds and runs | Nothing | A GitHub secret and a build step | A server to host, pay for and secure, open to anyone who finds it |

## Decision

**Option 2: one TMDB token of the project goes into the Windows and Linux packages, put there by the
build.**

1. **Account**: the token comes from a TMDB account of the group, made for DVL, never from the
   personal account of a member.
2. **Never in the repository**: the token is the GitHub secret `BUNDLED_TMDB_TOKEN` of the repository.
   The packaging workflow (`.github/workflows/package.yml`) gives it to the "Daemon executable" step
   only, in the Linux and Windows jobs. `daemon/scripts/build_exe.py` writes it to a file of the
   ignored `build/` folder and adds that file to the executable. The script reads this variable and
   never `TMDB_READ_TOKEN`, so a developer who has a personal token set cannot ship it by mistake.
3. **`TMDB_READ_TOKEN` has priority**: the daemon takes it, else the token of the executable, else
   none (`no_token`, as today). A user whose shipped token is blocked can still set their own.
4. **A build without the secret works**: pull requests, forks, local builds and runs from the sources
   get no token. The build says that no token is included, and the library works without information,
   as today.
5. **Never shown**: the token stays out of the logs, the API answers and the error messages, like
   `TMDB_READ_TOKEN` today ([enrichment](../daemon/enrichment.md#provider-and-key)).
6. **The TMDB terms are followed**: the logo and the notice in a "Credits" section of Settings (#518);
   no TMDB data or image kept more than 6 months (#514); a token refused by TMDB is explained on the
   sources page, with what to do (#519).
7. **Not in the other artifacts**: the Docker image reads `TMDB_READ_TOKEN` as today (whoever runs it
   sets their own), and the Android remote never calls TMDB.

Typing a token in the app is out of scope.

## Why this is not an exception to "no secret in the repository"

The rule keeps secrets out of the repository and its history. The token never enters either: it is a
GitHub secret, as `CLAUDE.md` asks for CI secrets, and it only reaches the build folder of the runner.
gitleaks keeps checking every commit.

The token is not a secret from the users of DVL: anyone who installs a package can extract it, and the
group accepts this. Keeping it out of the repository still matters:

- **It can be replaced cleanly.** A token committed once stays readable in the history after it is
  replaced. A secret is replaced without touching the repository.
- **Only DVL uses it.** Forks, development runs and other programs that read the public code do not
  pick it up. This keeps its use to the group's own application (the licence is personal, section
  10.E) and makes a block less likely.
- **It only reads public data.** It does not let anyone sign in to the TMDB account of the group or
  change it: the password of the account is separate.

## Risks

| Risk | Effect | What limits it |
|---|---|---|
| Someone extracts the token from a package | They call TMDB as DVL, on the group's account | Read access to public data only; the token can be replaced (below) |
| TMDB blocks the token | No new information for any user of the packages, all at once | The library keeps what it stored (offline mode); the sources page says the token was refused (#519); a user can set `TMDB_READ_TOKEN`; a new package carries a new token |
| TMDB ends the licence of the group | The group must stop using the token and purge TMDB content (section 1.D) | The next packages are built without the secret; the 6-month limit (#514) bounds what users keep |

## Replacing the token

Who:

- **The TMDB account of the group** is held by Côme le Masne de Chermont (`comelemasnedechermont`).
  Its login is never written in the repository, an issue or a pull request.
- **The GitHub secret** can only be changed by the owner of the repository, because the repository
  belongs to a personal account: Jean-Jacques Delegue (`Zarrock77`).

Steps:

1. The holder of the TMDB account signs in and gets a new API Read Access Token from the API settings
   (<https://www.themoviedb.org/settings/api>). If the account itself is blocked, or its holder is not
   available, any member creates a new account for the group, asks for an API key, becomes the holder
   and updates this ADR.
2. The holder gives the token to the owner of the repository directly. Never in an issue, a pull
   request, a commit or a channel shared beyond the two of them.
3. The owner replaces the secret: repository *Settings*, *Secrets and variables*, *Actions*,
   `BUNDLED_TMDB_TOKEN`, *Update*.
4. A member runs *Packages* by hand on `main` (*Actions*, *Packages*, *Run workflow*), so that the
   packages hold the code users already have. The log of the "Daemon executable" step says that a
   token is included, never the token ([packages](../ci/packaging.md)).
5. On a computer without `TMDB_READ_TOKEN`, a member installs the new package, scans a source and
   checks that the posters appear.
6. The new packages go to users like the others (ADR 0007). Installing over the old version keeps the
   library, the profiles and the progress. The lookups left after a refused token are asked at the
   first start of the new version, or at once with « Scan again » on a source
   ([enrichment](../daemon/enrichment.md#how-long-tmdb-data-is-kept)).

Packages built before the change keep the old token: they get new information only while TMDB
accepts it.

## Alternatives considered

| Option | Why not |
|---|---|
| A token per user (option 1, today) | Few users create an account and set an environment variable: most installs would never show a poster |
| A server of the group between DVL and TMDB (option 3) | A server to host, pay for, secure and keep up after the defence; it is as open as a shipped token, and DVL would get no information while it is down |
| The token committed in the code, as Jellyfin does | Breaks the rule of `CLAUDE.md`; stays in the history once replaced; every fork and run from the sources would use the group's licence |

## Consequences

Positive:

- An installed DVL shows the posters and the information after the first scan, with nothing to set.
- The user guide no longer asks for a TMDB account (#517); a personal token becomes an option.
- The tests stay offline and need no token.

Negative:

- One token for every user: a block stops new information for all of them at once, and only a new
  package fixes it for those who have no token of their own.
- The packaging workflow uses a secret. ADR 0007 noted that no secret was needed to build a package;
  a build without the secret still works, but its packages have no token.
- Replacing the token takes two people: the holder of the TMDB account and the owner of the
  repository.

## To validate

- With #516: a package built with the secret, installed on Windows and on Linux on a computer without
  `TMDB_READ_TOKEN`, shows the posters after the first scan; neither the CI logs nor the daemon logs
  hold the token; gitleaks passes.
- Before the defence: the logo (#518), the 6-month limit (#514) and the message for a refused token
  (#519) are merged.

## Related decisions

- ADR 0005: data storage and image cache (what the daemon keeps from TMDB).
- ADR 0007: packaging and daemon lifecycle (the workflow and the installed packages).
