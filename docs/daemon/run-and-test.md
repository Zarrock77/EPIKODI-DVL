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

Tests live in `daemon/tests/`: `test_recognize.py` (name recognition, including the hard cases, see [recognition.md](recognition.md)), `test_catalogue.py` and `test_catalogue_api.py` (catalogue and its routes), `test_profiles.py` (profiles: first profile, name and avatar rules, deletion with its data, last profile, avatars, see [profiles.md](profiles.md)), `test_progress.py` (playback resume: when the position is saved, per profile, the watched and first-seconds rules, deletions, « continue watching », see [progress.md](progress.md)),
`test_webdav.py` (listing and walking), `test_api.py` (health, no password returned), `test_auth.py` (permission table, pairing, lockout, expiry, revocation, hashing, devices kept across a restart, database created at `MEDIAD_DB`), `test_mdns.py` (lifespan, mDNS turned off, service type), `test_config.py` (settings read from the environment, wrong values refused, log level and format), `test_db.py` (migrations, backup, newer database refused, see [database.md](database.md)), `test_player.py` (player channel: forwarding of play, pause and resume, 409, position reports, ignored garbage, disconnection, replacement and close of the old socket), `test_control_api.py` (the control API with a fake player on `/ws/player`: each playback command and each remote key sends its message, a seek or volume delta computed from the last report and kept in range, `409` `player_not_connected` for every route without a player, `nothing_playing` and `volume_unknown`, `422` `invalid_body` for an unknown key, a seek with both fields or none, a volume out of range, a paired phone allowed, no token or a revoked phone refused with `401` and nothing sent, `/ws/player` refused to a phone, a key never delivered later, the `tracks` report kept and published as `playback.tracks`), `test_stream.py` (streaming: 200, Range 206, traversal and SSRF attempts, 502, closing of the upstream response).
`test_extension_runtime.py`, `test_extension_rpc.py`, `test_extension_lifecycle.py` and `test_extension_api.py` (launch flags, protocol, lifecycle and isolation under Deno, routes: [extension-runtime.md](extension-runtime.md)), `test_extension_manifest.py` (manifest fields, the committed JSON Schema, the example of the [developer guide](../extensions/package-format.md)) and `test_extension_package.py` (package validation: every field, refused hosts, zip slip, links, zip bombs, fake images) build their packages with `extension_package.py`.
The shared fixtures are in `conftest.py` and `dav_mock.py`.

## Integration tests against the demo share

`tests/integration/` holds tests marked `integration` that run against the
[demo network share](../demo-library/share.md), as a NAS would serve it. They are skipped, with a
reason, unless `MEDIAD_TEST_SHARE_URL` is set, so `uv run pytest` stays offline and green without
Docker. `uv run pytest -m integration` without that variable stops with an error instead
(`tests/integration/conftest.py`), so a run that selects them cannot pass with every test skipped. To run them, start the share, then (bash, from `daemon/`, with the login of `.env`):

```
MEDIAD_TEST_SHARE_URL=http://127.0.0.1:8080/media MEDIAD_TEST_SHARE_USER=demo MEDIAD_TEST_SHARE_PASSWORD=change-me uv run pytest -m integration -rs
```

They need at least one file of 4 bytes or more on the share. Today they check that the share is
indexed with its login, that a wrong password is refused (the index fails with `401` today; once #428 is merged the
source is refused at once with `502 share_login_refused`, and the test accepts both), and that a `Range` of a
file is streamed by `GET /sources/{id}/stream`. The CI runs them in the job *Daemon against the demo
share* ([pipeline](../ci/pipeline.md#jobs)). The full set of network source tests is #365.
