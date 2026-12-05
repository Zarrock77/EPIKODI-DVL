# Demo network share (Docker)

Part of the [demo library documentation](README.md).

A network share like a NAS's, with a login, to develop, test and demo network sources without a NAS.
[`daemon/compose.yaml`](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/daemon/compose.yaml) starts a
WebDAV server (the protocol the daemon speaks) that serves the demo library **read-only**, behind a
login, on `http://127.0.0.1:8080/media`.

## How it works

- The image is built from `python:3.12-slim` with wsgidav and cheroot at the versions of
  `daemon/uv.lock` (their own dependencies take the latest compatible release at build time), and runs [`daemon/scripts/demo_webdav.py`](install.md#serve-it-over-webdav) as a
  non-root user, with `--read-only`: every write is refused (`403`) and no empty name is created.
- The served folder is mounted read-only from the host: `daemon/media-demo/` by default.
- The login comes from `DEMO_SHARE_USER` and `DEMO_SHARE_PASSWORD`. Without a login (`401`), nothing
  is listed. `demo_webdav.py` run outside Docker stays anonymous unless these two variables are set;
  it refuses to start when only one of them is set.
- The port is published on `127.0.0.1` only: the share is not reachable from the rest of the network.
- A health check waits until the server accepts connections, so `docker compose up --wait` returns
  once the share is ready (the [CI job](../ci/pipeline.md#jobs) relies on it).

## Run it

Requirements: Docker with Compose v2 (Docker Desktop on Windows, Docker Engine on Linux). From `daemon/`:

1. Install the library first: `uv run python scripts/install_demo_library.py --reduced` (286 MB, see
   [install.md](install.md)). The share serves the folder as it is: it does not create the empty
   demo names.
2. Copy `.env.example` to `.env` (ignored by git) and keep or change `DEMO_SHARE_USER` and
   `DEMO_SHARE_PASSWORD`. Every `docker compose` command below needs them.
3. Start: `docker compose up -d --wait` (the first run builds the image).
4. In the desktop app, Settings, « Sources », « Manage the sources », « Add a source », « A network share
   (WebDAV) » ([user guide](../user/network-share.md)): address `http://127.0.0.1:8080/media`,
   user name and password of `.env`.
5. Stop: `docker compose down`.

Optional variables of `.env`: `DEMO_SHARE_PORT` (port on `127.0.0.1`, `8080` by default) and
`DEMO_SHARE_ROOT` (folder served, `./media-demo` by default). Logs: `docker compose logs share`.

## Test it

The integration tests of `daemon/tests/integration/` run against this share; see
[run and test](../daemon/run-and-test.md). The CI starts it with a few generated files, never with the
downloaded media.

## Known limits

- shortcut: the demo login is in plain text in `.env` and the share speaks HTTP, not HTTPS; fine on
  the loopback interface, add TLS if the share is ever served to another machine.
- Without the installed library: on Linux the start fails (the folder does not exist); Docker Desktop
  creates the folder empty and serves an empty share.
- Checked on Windows 11 with Docker Desktop; on Linux only through the CI job (Ubuntu).
