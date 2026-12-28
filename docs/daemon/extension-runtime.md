# Daemon: extension runtime and protocol

Part of the [daemon documentation](README.md). The design is
[ADR 0006](../adr/0006-extension-runtime-and-isolation.md); what an author ships is in the
[package format guide](../extensions/package-format.md), and what they must know of this page in
[the lifecycle of an extension](../extensions/lifecycle.md). Code: `mediad/extensions/` (`runtime.py`,
`rpc.py`, `manager.py`, `methods.py`, `settings.py`), routes in `mediad/api/extensions.py`.

## Launching Deno

Each extension is one Deno process, started by the daemon with the binary pinned in
[`daemon/scripts/deno.toml`](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/daemon/scripts/deno.toml)
(Deno 2.9.8, a SHA-256 per OS). Where the daemon finds it:

1. `MEDIAD_DENO`, when set ([configuration.md](configuration.md)); a missing file there is not
   replaced by another one;
2. next to the executable, in the packaged daemon (the packages ship it: #353, #354);
3. `daemon/bin/`, in development, where `uv run python scripts/install_deno.py` puts it after checking
   its checksum.

Without a binary, everything else works and installing or starting an extension answers `503`
`runtime_missing`.

`launch_command` builds the command from the permissions the user accepted, and nothing else:

| Always | Why |
|---|---|
| `--no-prompt --no-config --no-lock --no-remote --no-npm` | No prompt that would hang, no `deno.json` that grants more, no remote or npm import (ADR 0006, findings 2 to 4) |
| `--deny-net=127.0.0.0/8,10.0.0.0/8,...,[::1],[::]` | Checked on the resolved address: a granted name can never reach this machine or the local network (`[::]` reaches the loopback on Linux) |
| `--v8-flags=--max-old-space-size=128` | The JavaScript heap cap of ADR 0006, section 6 |

| Permission | Flag |
|---|---|
| `network:<host>` | `--allow-net=<host>:443` (all the hosts in one flag) |
| `storage` | `--allow-read=. --allow-write=.`: the data folder, which is the working folder of the process. Deno splits a flag value on commas, so the path itself (`.../Doe, John/...`) would grant its pieces |
| `library.read`, `library.write`, `library.add`, `playback.read`, `player.control`, `widget` | none: checked by the daemon |

Never `-A`, `-P`, `--allow-run`, `--allow-ffi`, `--allow-sys`, `--allow-env`, nor an unscoped read or
write (a test lists them). The environment holds only `PATH`, `SystemRoot` on Windows, `DENO_DIR`,
`NO_COLOR=1` and `DENO_DISABLE_NODE_SHIM=1` (without it, Deno puts a 98 MB `node.exe`, a copy of itself, in
each `DENO_DIR`): no token or key of the daemon reaches an extension.

**Imports.** Deno loads a module without asking for the read permission: a static `import` of
`file:///.../secret.json` (with `type: "json"`), of a `.js` or `.ts` file, or a dynamic `import()`
with a literal specifier, would read any file of the user. So before each start (install included),
the daemon runs `deno info --json` on the entry, with the same hardening flags and the entry given as
a file URL, and refuses to start an extension whose module graph holds a local file outside
`extensions/<id>/`: `422` `invalid_package` at install, `failed` at a later start. A graph that does
not hold the entry as a parsed module (a syntax error, an unreadable file) is refused too. A dynamic
`import()` of a computed specifier is not in the graph: Deno refuses it at run time without the read
permission.

**Web storage.** Deno lets any program use `localStorage` and the Cache API (`caches`) without a
permission, and writes their data in `DENO_DIR/location_data`. It has no flag to refuse them, and its
in-memory mode (`DENO_CACHE_DB_MODE=memory`) changes nothing for `localStorage`. So they follow `storage`
(`prepare_deno_dir`, before each start):

- **without `storage`**, an empty file takes the place of that folder: Deno cannot create it, both APIs
  throw, and nothing is written. If the folder is there all the same, the extension is not started;
- **with `storage`**, they work, and their data is kept until the extension is removed. The user accepted
  « Keep its own files on this computer ». A file of the data folder is still the better place: see
  [the known limits](#known-limits).

`sessionStorage` is in memory only, and `Deno.openKv` does not exist without a flag that the daemon never
gives.

Folders, under the daemon data folder (next to `MEDIAD_DB`):

| Folder | What |
|---|---|
| `extensions/<id>/` | The files of the package, copied at install. Never granted to the extension |
| `extension-data/<id>/` | Its data folder: the working folder of the process, and what `storage` grants. Kept across stop and start, deleted with the extension |
| `deno/<id>/` | Its `DENO_DIR`, never granted: what Deno writes for it, that is its code once transpiled and, with `storage`, its web storage. Kept across stop and start, deleted with the extension |

Until version 0.4.0, all the extensions shared `deno/`, and what they kept in it outlived them. At its start,
the daemon deletes everything in `deno/` that is not the folder of an installed extension.

**What a folder for each one costs**, measured on 2026-12-28 with a small extension that holds `storage`,
Deno 2.9.8, median of 12 installations:

| | Windows 11, shared | Windows 11, one each | Ubuntu 24.04 (WSL 2), shared | Ubuntu 24.04, one each |
|---|---|---|---|---|
| Installation, first start included | 132 ms | 155 ms | 87 ms | 107 ms |
| Next start | 120 ms | 120 ms | 77 ms | 43 ms |
| Size on disk | 98.5 MB for all | 0.4 MB each | 96.5 MB for all | 0.4 MB each |

It is far below the 15 s of `initialize`. The transpiled code is kept between two starts because it matters
for a large extension: with 1 MB of TypeScript, the first start takes 1.1 s and the next ones 0.1 s.

## Protocol

JSON-RPC 2.0, one JSON object per line on the child's stdin and stdout, in both directions
(`rpc.py`). The daemon calls the extension; the extension calls the daemon.

- **Version**: the daemon sends `initialize` first, with `{"protocol": "1", "permissions": [...],
  "settings": {...}}` (the value of every setting, see [Settings](#settings)). Adding a
  method or an optional field keeps version `1`; removing or changing one makes a new version, which
  the manifest's `api_version` must ask for (an unknown one is refused at install, #135).
- **Stop**: `shutdown`; the extension answers and exits. The whole stop takes at most 2 s, whatever
  the extension does: then it is killed.
- **Messages without an answer** (`Channel.notify`, no `id`): the playback events below, and
  `settings.changed` ([Settings](#settings)).
- **Calls of the extension** are checked in this order: the rate limit, the method, the permission,
  then the parameters. An `async` method does not hold the next messages: its answer may come after
  the answer to a later call, so match answers by `id`. Pending ones are cancelled when the process
  stops or breaks.

Every method, message and error code is in the
[API reference](../extensions/api-reference.md). The library methods see what the API shows, the filter
of a child profile included, through the same queries (`mediad/library/queries.py`); the player methods do what the `POST /player/...` routes do
([player-channel.md](player-channel.md)). The daemon asks a `source` extension for its videos with
`source.list` ([indexing.md](indexing.md#videos-of-an-extension)), a `metadata` extension for a title
with `metadata.search` ([enrichment.md](enrichment.md#metadata-extensions)), and an extension that holds
`widget` for its home-screen card with `widget.render` ([widgets.md](widgets.md)).

**Playback events** (#460). A running extension that holds `playback.read` receives
`playback.started`, `playback.paused`, `playback.resumed` and `playback.stopped`, with the fields of
[`/ws/events`](events.md#events) and no `seq`. Not the position, the tracks, the volume nor the player
errors. With the SDK: `on("playback.started", ({ title }) => ...)`; what the handler returns is dropped.

- `publish()` in `api/app.py` never waits: each extension has its own queue of 32 messages
  (`NOTIFY_QUEUE`), written in order by its own task. A stop or a failure ends that task.
- An extension that starts while something plays (install, start, daemon restart) receives
  `playback.started`, then `playback.paused` if it is paused, once it has answered `initialize`. What
  is published while it initializes is not sent apart: those two messages tell the state it left.
- Nothing is sent about a media the player never described (a position without `started`), but its
  `playback.stopped` still is.

**Bounds.** Each of these kills the process, and counts as a [failure](#failures):

- a line over 1 MiB on stdout;
- a call of the daemon without an answer after 5 s (15 s for `initialize`, which includes Deno's start
  and, on Windows, a virus scan of a binary run for the first time; 2 s for `shutdown`, then a kill);
- a line that is not JSON (nested too deep included), a JSON object that is neither a call nor an
  answer, or an `id` that is neither a whole number nor a text. stdout carries the protocol only, so
  stray output means a broken extension; the SDK sends `console.log` to stderr. Any other error while
  reading a message kills the process too: an extension is never left running with nobody reading it;
- an extension that does not read its input for 5 s while the daemon writes to it (an answer or a
  call): without this, one that calls the daemon in a loop and never reads would hold its stop, the
  other extensions and the daemon's own stop. The same goes for the playback events, and for an
  extension with 32 of them waiting;
- more than 1000 messages in a second (`MAX_MESSAGES`), empty lines included; the answers the daemon
  waits for do not count. The calls past 20 a second are only refused, but refusing them without end
  would keep the daemon busy;
- the process exiting by itself;
- using more memory or CPU than its [limits](#memory-and-cpu).

The empty lines of stdout are skipped, and the reader yields to the other requests after each line.

stderr goes to the daemon log, one line at a time, cut at 500 characters and escaped:
`extension org.dvl.weather: 'fetching Lyon'`. At most 20 lines a second: past it, a warning says the
extension writes too much, the other lines of that second are dropped, and their count is logged.

**SDK.** [`extensions/sdk/dvl.ts`](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/extensions/sdk/dvl.ts)
speaks the protocol for an extension: `on(method, handler)`, `call(method, params)`, `serve()`,
and `context` (what `initialize` gave). It is copied into the package next to the entry file.

## Settings

A manifest declares at most 10 settings, each a `text`, a `number` or a `choice`
([package format](../extensions/package-format.md#settings)). The user changes them on the TV (#462)
through `PATCH /extensions/{id}/settings` ([api.md](api.md)); `settings.py` checks and stores them.

- **Stored**: one row of `extension_setting` per setting the user changed, the value as JSON. A setting
  without a row has the default of the manifest. The values are the same for every profile and stored
  in clear: the manifest refuses a setting whose id names a secret (ADR 0006, section 5). Removing the
  extension deletes them.
- **Checked** against the manifest of the installed version, read again from `extensions/<id>/`:
  a `text` of at most 200 characters with no control character, direction mark or hidden character
  (the rules of its default); a finite `number` between `min` and `max` (a boolean or a text is
  refused); a `choice` that is the `value` of one choice. A refused value, or an id the manifest does
  not declare, answers `422` with each refused setting, and nothing of the change is saved.
- **Read again** when it is used: a saved value that the manifest no longer accepts (a choice removed,
  a range made smaller) gives the default, without deleting the row.
- **Sent to the extension**: `initialize` holds every value. A change that alters at least one value
  is sent at once to a running extension, without restarting it, as `settings.changed` with every
  value (not only the changed one), whatever its permissions. A stopped extension gets the new values
  at its next start. A change saved while the extension initializes is sent as `settings.changed`
  once it runs. With the SDK, `context.settings` follows each change.

## Lifecycle

States (`extension.state`, and the `state` of the `extension.changed` event, ADR 0003):
`installed`, `running`, `stopped`, `failed`, and `removed` in the event only.

**Before an installation** (`POST /extensions/inspect`, local token): the package is checked as at step 2
below, and its name, author, description, type and permissions are answered, for the user to accept them.
`installed_version` tells that the same extension is already installed, so the installation would be
refused. Nothing of the package is run, recorded nor kept, and Deno is not needed.

**Install** (`POST /extensions`, local token):

0. before the body is read, the token is checked (`401`, `403`) and the upload is cut past the
   package limit plus 64 KB of form (`413`, also for a chunked upload that gives no length): FastAPI
   would otherwise spool the whole form to disk before it checks anything (`UploadGuard` in
   `api/extensions.py`);
1. with the `sha256` that `POST /extensions/inspect` gave, the package must be the one shown to the
   user, byte for byte (`422` `package_changed`): a file replaced since, by another extension or new code
   asking for the same permissions, is not installed. Without it, as from a script, the steps below still
   apply;
2. validate the package (#135): an invalid one answers `422` `invalid_package` with every problem;
3. the accepted permissions must be exactly the declared ones, all or nothing (`422`
   `permissions_not_accepted`): an author never has to guess which ones they got;
4. refuse an id already installed (`409`);
5. copy the files to `extensions/<id>/` through a temporary folder;
6. write `extension` and `extension_permission` in one transaction: `installed`;
7. check its imports (see [Imports](#launching-deno)), start the process and send `initialize`:
   `running`.

A failure at 5 or 6 leaves nothing. A failure at 7 kills the process, deletes the files and the rows,
and publishes `removed`; the client gets `502` `source_unreachable` with the reason.

**Stop** sends `shutdown` and kills the process 2 s later if it is still there: `stopped`.
**Start** spawns and initializes again. **Remove** stops, then deletes its three
[folders](#launching-deno), and its rows last: `removed`. A removal cut short (the daemon is killed) leaves the
extension in the list, to be removed again. Each extension has its own lock: one that is slow to start delays no other.

**Daemon start and stop.** At start, the extensions whose state is `running` are started again, all
at once and in the background: `/health` and the API answer at once (the desktop app gives the daemon
30 s to answer). A failure of any kind, files missing included, concerns that one only: it is tried
again as below, and never stops the daemon. At stop, the mDNS announcement is withdrawn first, then
every process is stopped, all at once, and the states are kept, so they come back at the next start.
The data folder is made absolute first: with a relative `MEDIAD_DB`, the process runs in another
working folder.

**When the daemon is killed** (the task manager, a crash), no extension is left behind either
(`orphans.py`). With the SDK an extension ends once its input closes; for the ones that do not read
it, the system kills them:

- **Windows**: every extension process is put, right after its start, in one Job Object that Windows ends
  with the daemon (`KILL_ON_JOB_CLOSE`). The job also refuses more than 512 MB to a process, a second
  barrier behind the [memory limit](#memory-and-cpu).
- **Linux**: the process asks for `SIGKILL` at the death of its parent (`PR_SET_PDEATHSIG`) before Deno
  starts, and stops at once if the daemon died just before.

Checked with the packaged daemon too, on both systems (it is two processes, the second one is the
daemon): once it is killed, Deno is gone in less than 0.1 s.

### Failures

A running extension that breaks (the [bounds](#protocol) above) is started again at once by the daemon.
At the third failure within 5 minutes (`MAX_FAILURES`, `FAILURE_WINDOW` in `manager.py`) it becomes
`failed` and stays stopped until the user starts it. Two failures and nothing for 5 minutes are
forgotten.

- A restart that fails counts too, as does a start with the daemon. The count is in memory: it starts
  from zero with the daemon and with a start by the user.
- **During a restart** the state stays `running` and nothing is published: a restart that works shows
  nothing. Its card stays on the home screen, stale until it answers again; a call in between answers
  `409`. What it missed is not sent again, but it gets its settings, and what plays, as at any start.
- A stop, a removal and the end of the daemon win over a restart: its process is killed at once, even
  while it initializes.
- A **start by the user** that fails is not tried again: the request answers `502`, the state is `failed`.

The last failure is kept in the database, also once the extension runs again. `GET /extensions` gives it
as `failure` (`null` before the first one), and `extension.changed` when the state becomes `failed`:
`{"reason": "crashed", "detail": "it exited with code 3", "at": "2026-12-22T10:00:00+00:00"}`. `detail`
is for the developer; the clients say the `reason` in plain words:

| `reason` | What happened |
|---|---|
| `cannot_start` | Its files are missing or damaged, its code cannot be read or imports a file outside the package, Deno is missing, or `initialize` answered an error (its text, cut at 200 characters, with `?` for a character UTF-8 cannot write) |
| `crashed` | The process exited by itself |
| `no_answer` | A call without an answer in time, or an input it does not read |
| `invalid_messages` | A line that is not the protocol, or longer than 1 MiB, or more than 1000 messages in a second |
| `too_much_memory` | The process is above 256 MB, or its JavaScript memory is full (128 MB) |
| `too_much_cpu` | More than half a core on average over 30 s |

### Memory and CPU

An extension that fills the memory or keeps the processor busy must not disturb the film. The daemon
measures each process every 2 s from its start (`limits.py`), in the same way on Windows and Linux, and
stops the ones above a limit; it is a failure like the others.

| Limit | Value | Measured with |
|---|---|---|
| Memory of the process | 256 MB | Windows: the larger of the working set and the private bytes (`K32GetProcessMemoryInfo`). Linux: `VmRSS` and `VmSwap` (none on a kernel without swap) in `/proc/<pid>/status` |
| CPU | 50 % of one core, on average over 30 s | Windows: `GetProcessTimes`. Linux: `/proc/<pid>/stat` |
| JavaScript memory | 128 MB | Not measured: Deno stops by itself (`--max-old-space-size`) and says it on stderr, which the daemon recognises |

A short peak is accepted: 14 s of a full core is under the average. A process that keeps a core busy
from its start is stopped after 30 s, or after 5 s if a call of the daemon waits for its answer. A
measure that breaks stops the measures of that process, and the log says it.

A normal extension is far below. Measured on 2026-12-22 with the one of the API reference (videos, card,
settings, storage), Deno 2.9.8:

| When | Windows 11 | Ubuntu 24.04 (WSL 2) |
|---|---|---|
| Just started | 31 MB, 0.06 s of CPU | 32 MB, 0.05 s of CPU |
| 10 s later, idle | 35 MB, 0.09 s of CPU | 35 MB, 0.09 s of CPU |
| After 3000 calls of `widget.render` | 47 MB, 0.20 s of CPU | 50 MB, 0.35 s of CPU |

## Running the tests

```
cd daemon
uv run python scripts/install_deno.py      # once: the pinned Deno in daemon/bin
uv run pytest tests/test_extension_runtime.py tests/test_extension_rpc.py tests/test_extension_methods.py tests/test_extension_events.py tests/test_extension_settings.py tests/test_extension_widgets.py tests/test_extension_videos.py tests/test_extension_metadata.py tests/test_extension_reference.py tests/test_extension_examples.py tests/test_extension_guide.py tests/test_extension_permissions.py tests/test_extension_failures.py tests/test_extension_limits.py tests/test_extension_orphans.py tests/test_extension_faulty.py tests/test_extension_malicious.py tests/test_extension_lifecycle.py tests/test_extension_api.py
```

- `test_extension_runtime.py`: the flags of each permission, the forbidden ones, the environment,
  the deny list, the modules outside the package in a `deno info` graph.
- `test_extension_rpc.py`: the protocol against a fake child in Python (`tests/fake_extension.py`),
  without Deno: round trip, timeout, oversized line, invalid output, exit, permissions, rate limit,
  stderr and a stderr flood, an extension that never reads its input (a call and a stop), ids the
  reader cannot handle.
- `test_extension_methods.py`: each library and player method against the same fake child, with and
  without its permission, wrong parameters, no TV, nothing playing, `async` methods.
- `test_extension_events.py`: the playback events, with the same fake child: their order, an
  extension without `playback.read`, one that does not read, one that is stopped, one started during
  a playback or while an event is published.
- `test_extension_settings.py`: the settings: each type and each refusal, a change while the
  extension runs or initializes, a stop, a restart of the daemon, a removal, damaged files, the
  routes with their tokens, and `context.settings` of the SDK under Deno.
- `test_extension_widgets.py`: the home-screen widgets ([widgets.md](widgets.md#running-the-tests)).
- `test_extension_videos.py`: the videos of a `source` extension ([indexing.md](indexing.md#videos-of-an-extension)).
- `test_extension_metadata.py`: the metadata extensions ([enrichment.md](enrichment.md#metadata-extensions)).
- `test_extension_reference.py`: the examples of the [API reference](../extensions/api-reference.md), under
  Deno.
- `test_extension_examples.py`: the examples and the code of the
  [tutorial](../extensions/tutorial.md), under Deno ([details](../extensions/README.md#tests)).
- `test_extension_guide.py`: the permissions and the limits written in the guide, and the example of
  [the good habits](../extensions/lifecycle.md#good-habits), under Deno.
- `test_extension_permissions.py`: the API permission by permission, with one Deno extension
  (`tests/extensions/probe/`) installed with other permissions and another type each time. Each method is
  accepted with its permission and refused with `-32001` without it; each extension gets exactly the
  messages of its type and permissions, checked on what is written to it, and one that starts during a film
  is told what plays only with `playback.read`; a child profile hides titles from an extension that runs;
  an extension that holds its process does not delay the start, the calls, the events nor the card of
  another. **A new method or message goes in its `CALLS` or `SENT` table**, with the permission it
  needs: the tests fail until it is there. To run it alone:
  `uv run pytest tests/test_extension_permissions.py`.
- `test_extension_failures.py`: the restarts, with the same fake child and a fake clock: one failure, three
  within 5 minutes and over a longer time, a restart that fails, a start by the user, a stop, a removal
  and the end of the daemon during a restart, an extension that hangs at its start.
- `test_extension_limits.py`: the memory and CPU limits, with fake measures and a fake clock, and the
  measures themselves on a real process.
- `test_extension_orphans.py`: a killed daemon leaves no extension process behind.
- `test_extension_faulty.py`: the whole daemon with two Deno extensions, a healthy one and
  `tests/extensions/faulty/`, which behaves until one of its faults is called:

    | Fault | What it does | Stopped with |
    |---|---|---|
    | `crash` | Exits during a call | `crashed` |
    | `hang` | Never answers | `no_answer` |
    | `loop` | Keeps a core busy after its answer | `too_much_cpu` |
    | `fill_heap`, `fill_buffers` | Fills the JavaScript memory, or the memory outside it | `too_much_memory` |
    | `flood` | Sends calls without end | `invalid_messages` |
    | `deaf` | Never reads its input again, for the test that kills the daemon | (killed with the daemon) |

  Each one is started again twice, then `failed`, with its events and no process left. Meanwhile
  `GET /health` and the healthy extension answer in less than 2 s, and that one is never started again. The
  time limits are shortened, so the file takes about 30 s.
- `test_extension_malicious.py`: what a malicious extension is denied, see
  [the attempts](#what-a-malicious-extension-tries).
- `test_extension_api.py`: the routes, a player report received by a Deno extension through the SDK,
  and an upload refused before its body is read (no token, or
  past the limit without a length).
- `test_extension_lifecycle.py` runs the extensions of `tests/extensions/` (a good one, one that never
  answers `initialize`, one that exits at once, and a malicious one) under Deno.

The tests that run Deno are skipped, with the command to run, when Deno is missing; the daemon CI job
installs it on Ubuntu and Windows, and none needs internet. The isolation tests of
`test_extension_lifecycle.py` check offline what must be refused: a file outside the data folder,
writing outside it, an environment variable, starting a process, the loopback (with and without a
`network:` permission), a native library, a remote import and a static import of a file outside the
package. They also check `localStorage` and `caches`, each one without `storage`, with it across a stop, and
after a removal and a new installation; a removal cut short; and what the start of the daemon deletes in
`deno/`. And they check that a running extension whose files are gone never stops the daemon. The
hand-run prototypes behind ADR 0006 are in
[`prototypes/extension-isolation/`](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/prototypes/extension-isolation/deno/README.md).

### What a malicious extension tries

`tests/extensions/malicious/` runs under Deno and makes each attempt; all of them are refused, on Windows
and Linux. The tests are offline: Deno refuses before any connection.

| Attempt | Refused by | Test |
|---|---|---|
| Read a file of the user, write outside its data folder, change its own code | Deno | `test_extension_lifecycle.py` |
| Keep something without `storage`, with `localStorage` or `caches` | The daemon, which closes the folder where Deno writes it | `test_extension_lifecycle.py` |
| Read an environment variable, start a program, load a native library | Deno | `test_extension_lifecycle.py` |
| Reach or listen on this machine; import a remote module, or a file outside the package | Deno, and the daemon for the file | `test_extension_lifecycle.py` |
| Reach a site that was not accepted, a name under an accepted one, another port, HTTP, an IP address; ask a DNS server for a name | Deno | `test_extension_malicious.py` |
| Read the library without `library.read` | The daemon, `-32001` | `test_extension_malicious.py` |
| Change the library: made-up methods, the database file. The rows are compared before and after | The daemon, `-32601`, and Deno | `test_extension_malicious.py` |
| Offer false details for a film without `library.write` | The daemon never asks it; it does once the permission is accepted | `test_extension_malicious.py` |
| Be installed with a link in the package, `network:localhost` or an IP address | The validation, `422`, by both routes | `test_extension_malicious.py` |
| Be installed with fewer, or more, permissions than declared | The daemon, `422`; no row and no file is left | `test_extension_malicious.py` |

## Known limits

From the consequences of ADR 0006 and what is left to later stories:

- Deno's permissions are checks inside one process, not an OS sandbox: a Deno or V8 bug is an escape.
  The limits of the process are checked from outside, not enforced by the system.
- shortcut: the memory is measured every 2 s, so a process may go far above its limit in between
  (Windows refuses it more than 512 MB; Linux has no such barrier).
- Private IPv6 ranges cannot be denied with Deno 2.9.8: only `[::1]` and `[::]` are.
- A name granted by `network:` that resolves to a private address is blocked by `--deny-net`; this
  needs DNS, so it is checked by the prototype, not by the offline tests.
- Installing a new version over an installed one is refused: remove it first.
- The web storage is closed by the name of its folder (`location_data`), which Deno does not document. When
  the pinned Deno changes, `test_extension_lifecycle.py` says whether it still holds.
- With `storage`, Deno files `localStorage` under the path of the entry file: an extension finds it empty if
  the data folder of the daemon is moved. The files of its data folder do not have this problem.
- Deno also writes in `deno/<id>/` the modules that an extension makes itself (`import("data:...")`, or a
  `blob:` address), with or without `storage`. The extension cannot read them back, and they are deleted
  with it.
