# Daemon: run and test

Part of the [daemon documentation](README.md).

Requirements: `uv`. The WebSocket route needs the `websockets` package (a dependency of the project, also bundled in the executable). Run every command from the `daemon/` folder.

- Install the dependencies: `uv sync`.
- Run the tests: `uv run pytest`. The suite has 191 tests. It needs no internet and no TMDB token:
  WebDAV is tested against a real local WebDAV server, and TMDB and the failure cases use mocked
  HTTP transports. The only network used is the loopback interface. A test still running after
  60 seconds prints the stack of every thread (`faulthandler_timeout` in `pyproject.toml`), which
  shows where it waits; the run itself goes on until it ends or the CI job limit stops it.
- Start with a demo library: `uv run python scripts/install_demo_library.py --reduced` installs free
  media in `daemon/media-demo/` (git-ignored, [details](../demo-library/install.md)), then
  `uv run python scripts/demo_webdav.py` serves that folder over WebDAV on
  `http://127.0.0.1:8080/media`. Without the install, it serves empty files with realistic names.
- Start the daemon: `uv run python -m mediad`, listening on `http://127.0.0.1:8000`. To load a TMDB
  token from a `.env` file: `uv run --env-file .env python -m mediad`.
- Run in a container: `docker build -t mediad daemon`, then
  `docker run -d -p 127.0.0.1:8000:8000 mediad` (details in `daemon/README.md`). The image
  (`daemon/Dockerfile`) installs from `uv.lock`, runs as a non-root user and has a health check.
  mDNS is off inside it. Pass `MEDIAD_LOCAL_TOKEN` with `-e`, otherwise the generated token only shows in `docker logs`.
- Install the pinned Deno of the extensions once: `uv run python scripts/install_deno.py` (into
  `daemon/bin/`, checksum checked; the extension tests are skipped without it, see
  [extension-runtime.md](extension-runtime.md#running-the-tests)).
- Build a single executable: `uv run python scripts/build_exe.py`. The result is `daemon/dist/mediad`
  (`mediad.exe` on Windows). PyInstaller does not cross-compile: build on each target OS.
  Both builds (Windows 11 and Ubuntu 24.04 in WSL) and their checks are recorded in `daemon/README.md`.
  With `BUNDLED_TMDB_TOKEN` set, the executable ships that TMDB token
  ([the TMDB token](../ci/packaging.md#the-tmdb-token)).

Tests live in `daemon/tests/`: `test_recognize.py` (name recognition, including the hard cases, see [recognition.md](recognition.md)), `test_catalogue.py` and `test_catalogue_api.py` (catalogue and its routes), `test_profiles.py` (profiles: first profile, name and avatar rules, deletion with its data, last profile, avatars, child profiles and their code, see [profiles.md](profiles.md)), `test_age_filter.py` and `test_parental_control.py` (what a child profile sees, on the small library of `rated_library.py`; every `GET` route is in a table there), `test_progress.py` (playback resume: when the position is saved, per profile, the watched and first-seconds rules, deletions, « continue watching », see [progress.md](progress.md)),
`test_webdav.py` (listing and walking, the time and size limits of a listing), `test_source_check.py` (the connection check of a share before it is saved: each outcome and its code with a fixed sentence, nothing saved, no password in the answers or the logs, one spelling per address, a password without a user name refused), `test_api.py` (health, no password returned), `test_credentials.py` (share login encrypted: key file, restart, a login that cannot be read, see [credentials.md](credentials.md)), `test_credential_leaks.py` (no share login in clear in the database, the log, the answers or the events), `test_auth.py` (permission table, pairing, lockout, expiry, revocation, hashing, devices kept across a restart, database created at `MEDIAD_DB`), `test_mdns.py` (lifespan, mDNS turned off, service type), `test_config.py` (settings read from the environment, the TMDB token of the variable or of the executable, wrong values refused, log level and format), `test_db.py` (migrations, backup, newer database refused, see [database.md](database.md)), `test_freshness.py` (TMDB data refreshed after 150 days and deleted after 180, with a fake clock, see [enrichment.md](enrichment.md#how-long-tmdb-data-is-kept)), `test_player.py` (player channel: forwarding of play, pause and resume, 409, position reports, ignored garbage, disconnection, replacement and close of the old socket), `test_control_api.py` (the control API with a fake player on `/ws/player`: each playback command and each remote key sends its message, a seek or volume delta computed from the last report and kept in range, `409` `player_not_connected` for every route without a player, `nothing_playing` and `volume_unknown`, `422` `invalid_body` for an unknown key, a seek with both fields or none, a volume out of range, a paired phone allowed, no token or a revoked phone refused with `401` and nothing sent, `/ws/player` refused to a phone, a key never delivered later, the `tracks` report kept and published as `playback.tracks`), `test_stream.py` (streaming: 200, Range 206, traversal and SSRF attempts, 502, closing of the upstream response).
`test_concurrent_reads.py` (the requests of the home screen at the same time during an index run, and no catalogue route in a worker thread, see [database.md](database.md#which-thread-uses-the-connection)).
`test_music.py` and `test_music_index.py` (audio tags, covers, folder rules, tracks in the index, see [music.md](music.md)) build their files with `audio_samples.py`.
`test_extension_runtime.py`, `test_extension_rpc.py`, `test_extension_lifecycle.py` and `test_extension_api.py` (launch flags, protocol, lifecycle and isolation under Deno, routes: [extension-runtime.md](extension-runtime.md)), `test_extension_manifest.py` (manifest fields, the committed JSON Schema, the example of the [developer guide](../extensions/package-format.md)) and `test_extension_package.py` (package validation: every field, refused hosts, zip slip, links, zip bombs, fake images) build their packages with `extension_package.py`. `test_pack_extension.py` covers the command that packs an extension ([developer guide](../extensions/README.md#making-the-package)).
The shared fixtures are in `conftest.py` (a real WebDAV server, with a login when a test asks for one) and `dav_mock.py`.

## Integration tests against the demo share

`tests/integration/` holds tests marked `integration` that run against the
[demo network share](../demo-library/share.md), as a NAS would serve it. They are skipped, with a
reason, unless `MEDIAD_TEST_SHARE_URL` is set, so `uv run pytest` stays offline and green without
Docker. `uv run pytest -m integration` without that variable stops with an error instead
(`tests/integration/conftest.py`), so a run that selects them cannot pass with every test skipped. To run them, start the share, then (bash, from `daemon/`, with the login of `.env`):

```
MEDIAD_TEST_SHARE_URL=http://127.0.0.1:8080/media MEDIAD_TEST_SHARE_USER=demo MEDIAD_TEST_SHARE_PASSWORD=change-me uv run pytest -m integration -rs
```

Without Docker, the same server runs outside a container: in another terminal, set `DEMO_SHARE_USER` and
`DEMO_SHARE_PASSWORD`, then `uv run python scripts/demo_webdav.py --read-only` (add `--root <folder>` to
serve another folder than `media-demo/`).

`tests/integration/test_demo_share.py` reads what the share holds from the share itself (with the login,
not through the daemon), so it works on the full or reduced demo library as on the few generated files of
the CI. It checks, through the API:

- the connection check (`POST /sources/check`): `204` with the login, `502 share_login_refused` with a
  wrong password, `502 not_a_share` with a wrong path; a share refused at its check is not saved;
- the index finds every video of the share, and `GET /media` lists each one;
- each file of the [demo manifest](../demo-library/manifest.md) found on the share is recognised as its
  `expect` says, compared as in `test_recognize.py` ([hard names](../demo-library/hard-names.md)); at
  least one must be on the share;
- a second index adds, changes, removes and renames nothing (incremental);
- `GET /sources/{id}/stream` with `Range: bytes=0-1023` answers `206` with the bytes the share gives;
  it needs one video of 1024 bytes or more;
- a stopped share answers `502 source_unreachable` on the stream. The test reaches the share through a
  local relay (fixture `unpluggable_share` in `tests/integration/conftest.py`) and stops the relay: its
  port then refuses connections, as the share's port does when its container stops, while the share
  keeps serving the other tests.

The CI runs them in the job *Daemon against the demo share* ([pipeline](../ci/pipeline.md#jobs)).
