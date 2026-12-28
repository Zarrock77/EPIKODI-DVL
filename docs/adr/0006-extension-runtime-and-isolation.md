# ADR 0006: Extension runtime, isolation and widget format

- **Status**: accepted on 2026-11-25 (pull request #334: approved by Stanislas, merged by Jean-Jacques Delegue; the review of Côme le Masne de Chermont was not given at merge time)
- **Date**: 2026-11-24
- **Decision makers**: the group: Jean-Jacques Delegue (`Zarrock77`), Stanislas (`stanislas-vaudois`),
  Côme le Masne de Chermont (`comelemasnedechermont`)
- **Depends on**: ADR 0002 (extensions are child processes of the daemon), ADR 0003 (API errors and
  events), ADR 0005 (`extension` and `extension_permission` tables)

## Context

The brief asks for an extension system designed by the group, where an extension only gets the
permissions it declares (`CLAUDE.md`). ADR 0002 already fixes the frame: an extension is a child
process of the daemon, it talks JSON-RPC, every call is checked against its permissions, and a
failing extension is stopped without stopping the daemon. What was left open (issue #134):

- which runtime runs an extension, and what stops it from reaching the network or the user's files
  when it was granted nothing, **on Windows and on Linux**;
- the protocol and its version, and the permissions of the first version;
- the format of a home-screen widget, drawn by the Flutter client from data (#306).

The following stories build on this ADR: package format and manifest (#135), isolated runtime (#137),
extension API (#139), permissions at install time (#142), stopping faulty extensions (#144), the
home-screen widget (#153) and packaging (#54).

## Options compared (#304)

Two options were prototyped by running the same malicious extension on Windows 11 and on Ubuntu
24.04 (WSL 2), with no permission and then with one network permission. The third one was studied
on paper only.

| Criterion | A. Deno with its permission flags | B. WebAssembly (WASI) in wasmtime | C. Python process under an OS sandbox |
|---|---|---|---|
| Network and files blocked with no permission, Windows and Linux | **Yes, measured** (12 attempts, both OS) | **Yes, measured** (10 attempts, both OS) | Not prototyped: two different mechanisms to write and prove (AppContainer or a restricted token on Windows, Landlock or bubblewrap on Linux) |
| One permission is enough to allow one host | **Yes**: `--allow-net=example.com:443`, 1.1.1.1 still refused (measured) | **No** with the CLI: network is all or nothing (measured); one host only through an HTTP call brokered by the daemon | Per-host network filtering is not offered by either OS mechanism without a proxy |
| What it does not cover | CPU and memory quotas, symlinks inside a granted folder (measured escape), bugs of Deno or V8 | CPU quota per call, wasmtime itself is not OS-sandboxed | Depends on the OS mechanism; Python itself has no permission model |
| To ship in the installer | Deno binary, about 42 MB compressed (98 MB on disk) per OS, MIT licence | wasmtime binary, 38 MiB (Windows) to 65 MiB (Linux), Apache 2.0 with LLVM exception | Nothing new, but OS-specific helpers |
| Start time (spawn to first answer, Windows) | 24 to 35 ms | 12 to 16 ms | Not measured |
| Memory per extension | To check in #137 | Linear memory capped by a flag (measured) | Not measured |
| Language for an extension author | TypeScript or JavaScript, no build step | Rust (219 KiB module); Python possible but heavy (17.7 MiB per extension) | Python |
| Errors for a missing permission | Clear: `NotCapable: Requires net access to "…"` | Generic OS errors (`os error 44`) | Depends on the OS |
| Effort for the group | Low: launch flags built from the manifest | Medium: an HTTP broker and an SDK in the daemon, a Rust toolchain for authors | High: two sandboxes to build and to defend |

Sources: the prototypes and their raw outputs
([Deno](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/prototypes/extension-isolation/deno/README.md),
[WebAssembly](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/prototypes/extension-isolation/wasm/README.md)),
the [Deno security and permissions page](https://docs.deno.com/runtime/fundamentals/security/), the
[wasmtime CLI options](https://docs.wasmtime.dev/cli-options.html),
[Windows AppContainer isolation](https://learn.microsoft.com/en-us/windows/win32/secauthz/appcontainer-isolation)
and [Linux Landlock](https://docs.kernel.org/userspace-api/landlock.html). A claim without a source
in the table is marked "to check".

**Recommendation: A (Deno). Second choice: B (WebAssembly).** Deno is the only option whose own
permissions are fine enough for our model (one host, one folder) on both OS, and it keeps writing an
extension simple for the tutorial of the developer guide. WebAssembly isolates better, but it needs
an HTTP broker in the daemon and a Rust toolchain for authors. C is rejected: two sandboxes to build
for a group of three, with no per-host network filter.

## Prototype results (#305)

With the launch flags of section 2 and no permission, on **both** Windows 11 and Linux, Deno 2.9.8
refused: HTTPS to example.com, TCP to 1.1.1.1, DNS, reading a file of the home folder, reading
`win.ini` or `/etc/passwd`, writing outside the extension folder, starting a process, reading an
environment variable, loading a native library, importing a local file or a remote module. A call
that never answers is killed after the 5 s timeout. With `--allow-net=example.com:443` only, HTTPS to
example.com works and everything else is still refused. The WebAssembly option gave the same result
for its 10 attempts.

Findings that shape the decision:

1. **Symlinks**: with `--allow-read=<folder>`, a symlink in that folder pointing to the home folder
   is followed (measured on both OS). The extension cannot create the link itself (Deno requires
   unscoped read and write for that), so the risk is a link shipped in the package or present in a
   granted folder.
2. Without `--no-remote`, importing a remote module makes a network request with no permission.
3. Without `--no-prompt`, a refused `import()` waits on a prompt on Windows until the timeout.
4. A `deno.json` shipped by the extension that grants everything is ignored, because the daemon never
   passes `-P` and passes `--no-config`.
5. **Host names that resolve to the daemon**: `--allow-net` is checked against the host name, so a
   granted name that resolves to `127.0.0.1` (`localtest.me` in the test) reaches a local server. A
   `--deny-net` list of the loopback and private IPv4 ranges is checked against the **resolved**
   address and blocks it on both OS, while a public host still works (measured, added on 2026-11-25
   after the review). Deno 2.9.8 accepts no IPv6 range in that list, only single addresses (`[::1]`).

## Decision

### 1. Runtime

- Each extension is a **Deno** process (version pinned in the repository, updated on purpose), started
  by the daemon with an absolute path to the Deno binary shipped next to the daemon executable (#54).
  Nothing is downloaded at run time (offline mode).
- An extension is written in TypeScript or JavaScript. Its dependencies are bundled in its package:
  remote and npm imports are refused at run time.
- Deno is a runtime, not an extension framework: the manifest, the permissions, the lifecycle and the
  API are the group's own design.

### 2. Isolation

The barrier is Deno's permission checks. The daemon adds the rest:

- **Launch flags, always**: `--no-prompt --no-config --no-lock --no-remote --no-npm`, plus one
  `--allow-*` flag per accepted permission (section 4). Never `-A`, `-P`, `--allow-run`,
  `--allow-ffi`, `--allow-sys`, `--allow-env`, or an unscoped `--allow-read` or `--allow-write`.
- **Network, always**: `--deny-net=127.0.0.0/8,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16,169.254.0.0/16,100.64.0.0/10,0.0.0.0/8,224.0.0.0/4,198.18.0.0/15,[::1],[::]`,
  even with no network permission, so a granted name can never reach the daemon, the local network or
  a multicast group (finding 5; this full list was checked on Windows on 2026-11-25). `[::]` was added
  by the review of #137: on Linux a connection to it reaches a service listening on `::1`.
- **Imports**: Deno loads a module without asking for the read permission, so a static `import` (or a
  dynamic one with a literal specifier) of a file of the user would read it with no permission at all.
  Before each start, the daemon lists the module graph with `deno info --json` (same hardening flags)
  and refuses an extension that imports a local file outside its code folder (#137).
- **Environment**: only what Deno needs (`PATH`, `SystemRoot` on Windows, `DENO_DIR`, `NO_COLOR`). No
  secret of the daemon reaches an extension.
- **`DENO_DIR`**: one folder of the daemon data folder (`~/.mediad/deno/`), shared by the extensions.
  Only Deno itself writes its transpile cache there; no extension gets a read or write permission on
  it. **Corrected** by the [note of 2026-12-28](#note-of-2026-12-28-what-deno-keeps-for-an-extension): one
  folder per extension, and one more variable in the environment.
- **Working folder**: the extension's own data folder, created by the daemon.
- **No links**: the installer refuses a package that holds a symlink, a hard link or a Windows
  junction, and the daemon only grants folders it created itself (finding 1).
- **Limits**: a timeout per call, CPU and memory caps and a failure policy (section 6).
- **Output**: stdout carries the protocol only; stderr is captured into the daemon log.

### 3. Protocol

- **JSON-RPC 2.0 over stdin and stdout**, one JSON object per line, in both directions: the daemon
  calls the extension (`initialize`, `shutdown`, `widget.render`...), and the extension calls the
  daemon (`library.search`...).
- The first call is `initialize`, with the protocol version **`1`** and the granted permissions. An
  extension whose manifest asks for another `api_version` is refused at install (#135).
- **Every call from the extension to the daemon is checked** against the permissions stored in
  `extension_permission` (ADR 0005). The detailed method list is #139.
- **Errors of the daemon**, in the JSON-RPC server range: `-32001` permission denied (`data` holds the
  missing permission), `-32002` rate limited. These answer calls of the extension; an invalid answer
  of the extension to a call of the daemon (invalid widget data, section 5) cannot get an error back,
  so it is logged and handled by the daemon.
- **Bounds**: a line of at most 1 MiB, else the daemon kills the process (it counts as a crash,
  section 6); at most 20 calls per second from one extension, the next ones get `-32002`.
- **Toward the clients**: when a request of a client needs an extension that crashes, times out or
  answers an invalid result, the API answers `502` with the code `source_unreachable` (ADR 0003).

### 4. Permissions of the first version

| Permission | What it allows | How it is enforced |
|---|---|---|
| `network:<host>` | TCP to `<host>:443` only (HTTPS in practice), never to the loopback or a private range | `--allow-net=<host>:443` plus the deny list of section 2; the installer refuses `localhost`, IP literals, `.local` names and names without a dot |
| `storage` | Read and write in its own data folder | `--allow-read=. --allow-write=.`, the data folder being the working folder (Deno splits a flag value on commas, so a path holding one would grant its pieces) |
| `library.read` | Read the library (films, series, music) through the API | Checked by the daemon on each call |
| `library.write` | Change metadata of the library (a metadata provider) | Checked by the daemon on each call |
| `player.control` | Send playback commands | Checked by the daemon on each call |
| `widget` | Show a home-screen widget (section 5) | Checked by the daemon on each call |

Anything else is refused. The user accepts the list at install time, in plain language (#142).
#458 adds `library.add` and `playback.read`: see [the note of 2026-12-14](#note-of-2026-12-14-methods-and-permissions-of-the-api-458).

### 5. Home-screen widget format (#306)

An extension with the `widget` permission answers `widget.render` with **data**, never markup or
script. The desktop app draws it with its own components, colours and focus ring
(`docs/design/ui-spec.md`), in the slot reserved on the home screen (#284).

- **Blocks**, at most 6, drawn in order:
  - `text`: a line of text (at most 80 characters), with a style `title` or `body`;
  - `icon`: a name from a **closed list of widget icons**, with a required `label`. That list is
    `TBD`: section 5 of `ui-spec.md` names part of the set and ends with « ... », so the member in
    charge of the UI specification writes the full list there before #153 (the `sun` of the example
    must be in it);
  - `image`: a file of the extension package, with a required `label`;
  - `value`: a `label`, a `value` and an optional `unit` (« Température », « 14 », « °C »);
  - `action`: a button with a `label` that calls the extension method `widget.action` with its `id`.
- **Validated by the daemon** against a closed schema before it reaches a client: an unknown block
  type or field, a missing `label`, an unknown icon name or a text over its limit refuses the whole
  answer: it is logged, nothing is sent to the clients, and the last valid result is kept as stale.
  Limits: `label` 40
  characters, `value` 16, `unit` 8, `text` 80, `id` 32.
- **Images**: PNG or JPEG only, at most 256 KB each, checked at install (file signature and size);
  served by the daemon at `GET /extensions/{id}/assets/{name}`, an authenticated route like every
  route but `GET /health` and pairing (ADR 0004).
- **Accessible by construction**: every block has a text read by the screen reader; the widget is one
  focusable group (its actions are reachable with the arrows); colours come from the theme roles, so
  nothing is conveyed by colour alone.
- **Refresh**: the answer carries `refresh_seconds`, at least 60. The daemon calls `widget.render` and
  sends the result to the clients; a failed call keeps the last result marked as stale, and the slot is
  hidden if there was none (#153: no crash when the service is down).
- **Settings**: the manifest declares settings (a text, a number or a choice, with a label), drawn as a
  form by the client and stored by the daemon; they come back in the parameters of `widget.render`.
  They are stored in clear, so the first version has **no secret setting** (an API key, a password):
  that waits for the credential storage decision. That decision is now
  [ADR 0008](0008-share-credential-storage.md) (#91): an extension story that needs a secret setting can
  store it encrypted the same way.
- **Size**: at most 16 KB per answer. The slot measures, and how this format fits them, are in the
  [home screen page](../desktop/home-screen.md#the-widget-slot) (#284).

Example, the weather widget of #153:

```json
{
  "refresh_seconds": 900,
  "blocks": [
    {"type": "text", "style": "title", "text": "Lyon"},
    {"type": "icon", "name": "sun", "label": "Ensoleillé"},
    {"type": "value", "label": "Température", "value": "14", "unit": "°C"}
  ]
}
```

### 6. Limits and failure policy (#144)

Target values, written now and measured in #144; only the call timeout is enforced by the prototype.
**Corrected** by the [note of 2026-12-22](#note-of-2026-12-22-limits-as-implemented-472-473-474): the CPU and the
memory are measured in the same way on both systems.

| Limit | Target | How |
|---|---|---|
| Time per call | 5 s, then the process is killed | The daemon's timer (measured in the prototype) |
| JavaScript heap | 128 MB | `--v8-flags=--max-old-space-size=128`, available today |
| Memory of the process | 256 MB | Windows: a Job Object with a process memory limit. Linux: the daemon reads the resident size in `/proc/<pid>/status` every few seconds and kills above the cap (`RLIMIT_AS` does not fit V8, which reserves far more address space than it uses; to check in #144) |
| CPU | 50 % of one core on average over 30 s | Windows: Job Object CPU rate hard cap. Linux: the daemon reads the CPU time in `/proc/<pid>/stat` and kills above the cap |
| Child dies with the daemon | Always | Windows: Job Object with `KILL_ON_JOB_CLOSE`. Linux: `PR_SET_PDEATHSIG` set in the child before `exec` |

All of it uses the standard library (`ctypes`, `/proc`); no dependency is added.

**Failure policy**: a crash, a timeout, a cap exceeded or an oversized line counts as a failure. After a
failure the daemon starts the extension again; at the 3rd failure within 5 minutes it stops it and sets
it to `failed`, with no automatic restart. The user starts it again from the interface (#146).

### 7. Lifecycle and live install

Installing, starting, stopping and removing an extension never restarts the daemon or the clients
(this is the live installation of the defence).

- **States** (column `state` of `extension`, ADR 0005, and field `state` of the `extension.changed`
  event, ADR 0003): `installed` (validated and stored, not started yet), `running`, `stopped` (by the
  user), `failed` (section 6). `removed` only exists in the event: the rows are deleted.
- **Install steps**: validate the package and its manifest (#135: schema, `api_version`, no link,
  images, refused network hosts) → the user accepts the permissions (#142) → copy the files and write
  `extension` and `extension_permission` in one transaction (`installed`) → spawn the process with its
  flags → `initialize` → `running` and the `extension.changed` event. A failure before the transaction
  writes nothing; a failed spawn or `initialize` stops the process and deletes the rows and the
  files again. Either way nothing is left behind, and the client gets the reason.
- **Stop**: `shutdown`, then kill after 2 s if the process is still there → `stopped`. **Remove**: stop,
  delete the rows and the files → `removed`.
- **Daemon start**: the extensions whose state is `running` are started again; the others stay as
  they are.

## Note of 2026-12-14: methods and permissions of the API (#458)

**Proposal, to be agreed by the three members of the group** before it is final. It completes
sections 3 and 4 and keeps protocol version `1`: it only adds methods and permissions.

### Two more permissions

| Permission | What it allows | How it is enforced |
|---|---|---|
| `library.add` | Add videos to the library (a media source). `library.write` only changes the metadata of what is already there | Checked by the daemon before it asks |
| `playback.read` | Be told what plays. What the household watches is private | Checked by the daemon before it sends an event |

### `type` and permissions

A permission is what opens a method; `type` never refuses one. Any extension may ask for any
permission, so a `widget` extension that holds `playback.read` receives the events. `type` is what the
extension is mainly for, shown to the user. It matters in one case: `source.list` and
`metadata.search` are asked only to an extension of type `source`, or `metadata`, that also holds the
permission, so that no other extension has to implement them.

### Calls of the extension

`dvl.version` exists; the others are added by #459.

| Method | Parameters | Result | Permission |
|---|---|---|---|
| `dvl.version` | none | `{protocol}` | none |
| `library.search` | `{query, kind?, limit?, offset?}`: `query` of 1 to 100 characters, part of a title, any case; `kind` is `movie` or `series`; `limit` 20 by default, at most 50 | `{items: [{kind, id, title, year}], total}` | `library.read` |
| `library.get` | `{kind, id}` | `{kind, id, title, year, overview, age_rating, rating, genres, cast: [{name, character}], attribution}`, plus `runtime_ms` for a movie, `seasons: [{number, episode_count}]` for a series | `library.read` |
| `player.pause`, `player.resume`, `player.stop` | none | `{status: "sent"}` | `player.control` |
| `player.seek` | `{position_ms}` or `{delta_ms}`, exactly one | `{status: "sent"}` | `player.control` |
| `player.volume` | `{level}` (0 to 100), `{delta}` or `{muted}`, exactly one | `{status: "sent"}` | `player.control` |

The library methods see what the API shows: present files only, filtered by the child profile (#454).
There is no method to play an item: it waits for #163, and an extension never gives the player an
address to open (#219).

### Calls of the daemon

| Method | Parameters | Result | Asked to |
|---|---|---|---|
| `initialize` | `{protocol, permissions, settings}` | `{}` | every extension, first |
| `shutdown` | none | `{}` | every extension |
| `source.list` | `{cursor}`, `null` for the first page | `{videos, next_cursor}`, `next_cursor` null on the last page | type `source` with `library.add` (#463) |
| `metadata.search` | `{kind, title, year, language}`, `year` may be null | `{candidates, attribution?}`, best first, at most 10; `attribution` is the notice its data source asks for, at most 200 characters | type `metadata` with `library.write` (#465) |
| `widget.render` | `{settings}` | `{refresh_seconds, blocks}` (section 5) | holders of `widget` (#466) |
| `widget.action` | `{id, settings}` | `{}`; the daemon then calls `widget.render` again | holders of `widget` (#466) |

A **video** of `source.list` has an `id` (at most 128 characters, stable from one listing to the next),
a `title` (200), a `url`, a `license` (100) and an `author` (200), and optionally `year`,
`duration_ms`, `synopsis` (2000), `age_rating` (0, 10, 12, 16 or 18; without it a child profile does
not see the video), `rating` (0 to 10) and `poster`. A page holds at most 100 videos, and one listing
10 000. A **candidate** of `metadata.search` has a `title` and optionally `year`, `overview` (2000),
`age_rating`, `rating`, `genres` (at most 10), `cast` (at most 20 `{name, character}`) and `poster`.
Every `url` and `poster` is an `https` address on a host the extension holds as `network:<host>`.
Unknown fields are refused. An invalid video or candidate is skipped and logged, the others are kept;
an invalid widget is refused whole (section 5).

### Messages without an answer

JSON-RPC messages without `id`, sent by the daemon.

| Method | Parameters | Sent to |
|---|---|---|
| `playback.started` | `{media_id, title, kind, duration_ms}` | holders of `playback.read` (#460) |
| `playback.paused`, `playback.resumed` | `{position_ms}` | holders of `playback.read` |
| `playback.stopped` | `{reason, position_ms}` | holders of `playback.read` |
| `settings.changed` | `{settings}`: every value, not only the changed one | the extension whose settings changed (#461) |

The playback fields are those of [`/ws/events`](../daemon/events.md). The position every second, the
tracks, the volume and the player errors are not sent. An extension started while something plays
receives `playback.started`, then `playback.paused` if it is paused.

### Errors

| Code | Meaning | `data` |
|---|---|---|
| `-32001` | Permission denied | `{permission}` |
| `-32002` | Rate limited | |
| `-32003` | New: refused in the present state | `{code}`, the code of the API: `not_found`, `player_not_connected`, `nothing_playing`, `volume_unknown` |
| `-32601` | Method not found | |
| `-32602` | New: wrong parameters; the message says why | |
| `-32600` | `params` is not an object | |
| `-32603` | The daemon method failed | |

A call of the daemon that gets an error or an invalid result is logged and changes nothing; when a
request of a client needed it, the answer is `502` `source_unreachable` (section 3). A listing runs in
the background: there, the index run is marked `failed`.

### What an extension never gets

No permission gives an extension a token, a file path, the address or the login of a share, the name
of a profile, a resume point or a watched mark. It learns what is watched only with `playback.read`.

## Note of 2026-12-22: limits as implemented (#472, #473, #474)

Section 6 planned a CPU rate cap of the Job Object on Windows, which slows the extension down, and a
stop on Linux. The daemon uses **the same rule on both systems** instead: it measures the memory and the
CPU of each process every 2 s and stops the ones above a limit, which counts as a failure. The values of
section 6 do not change. Reasons:

- An extension behaves the same on both systems, and its author sees the same reason.
- An extension that is only slowed down keeps half a core busy during the film, for ever, and nobody is
  told.
- One rule is tested once, with fake measures.

The measures of a normal extension (at most 50 MB, less than 1 % of a core when idle) and the policy
after a failure are in [extension-runtime.md](../daemon/extension-runtime.md#failures). During a restart
the state stays `running`: no state is added, and a restart that works is not shown.

The end of the extensions with the daemon is as planned, a Job Object on Windows and `PR_SET_PDEATHSIG`
on Linux. The Job Object keeps a memory limit, twice the measured one, as a second barrier.

## Note of 2026-12-28: what Deno keeps for an extension

Section 2 took `DENO_DIR` for a transpile cache only. It is not: Deno 2.9.8 also writes there the data of
`localStorage` and of the Cache API (`caches`), without asking for a permission. An extension with no
permission could keep data, and found it again after it was removed and installed again (measured on Windows
and Linux). The modules that a program makes itself (`data:` and `blob:` imports) are written there too.

**Decision:**

- **One `DENO_DIR` per extension**, `deno/<id>/` in the daemon data folder, deleted with the extension. It is
  still never granted.
- **Without `storage`, `localStorage` and `caches` are refused**: the daemon puts an empty file where Deno
  would create their folder, so both throw.
- **With `storage`, they stay allowed**, and their data is kept until the removal. The user accepted that the
  extension keeps files on this computer, and it can already write any file in its data folder: refusing
  these two would protect nothing. The guide advises the files of the data folder.
- **`DENO_DISABLE_NODE_SHIM=1`** is added to the environment: Deno would otherwise put a 98 MB copy of itself in
  each `DENO_DIR`.

Not chosen:

| Option | Why not |
|---|---|
| Delete the data before each start, without refusing the two APIs | An extension without `storage` would still write on the disk, and lose its data without any error |
| Delete the whole `DENO_DIR` before each start | A large extension would be transpiled each time: 1.1 s instead of 0.1 s with 1 MB of TypeScript |
| Keep one `DENO_DIR` and delete the part of each extension | Deno names it with a hash of its own, and the transpiled code of a removed extension would stay |
| A new `--location` at each start | The data is not found again, but it stays on the disk |

The cost at start is in [extension-runtime.md](../daemon/extension-runtime.md#launching-deno).

## Alternatives considered

| Option | Why not |
|---|---|
| WebAssembly in wasmtime (second choice) | Network is all or nothing with the CLI, so one allowed host needs an HTTP broker in the daemon; authors need a Rust toolchain or a 17.7 MiB Python component. Kept as the fallback if Deno fails a later test |
| Python process under an OS sandbox | Two different sandboxes to build and to prove, no per-host network filter, highest effort |
| Python process without a sandbox, permissions checked only by the API | The extension could open sockets and read files directly: the brief's rule would rest on trust |
| Code loaded inside the daemon process | A failing extension would stop the daemon (ADR 0002) |
| HTML or a WebView for the widget | Markup or script from an extension would bypass the theme and the accessibility rules, and would be a second thing to sandbox |

## Consequences

Positive:
- The brief's rule is enforced by the runtime, not by trust, with the same flags on both OS.
- An extension is a short TypeScript file plus a manifest: the tutorial (#141) stays small.
- The widget is accessible and themed by the client, whatever the extension sends.

Negative:
- The installer grows by about 42 MB compressed per OS (#54), and the Deno version must be followed
  for security fixes.
- The group writes extensions in TypeScript, a third language next to Python and Dart.
- Deno's permissions are checks inside one process, not an OS sandbox: a Deno or V8 bug is an escape.
  The OS limits of section 6 are defence in depth, not a replacement.
- The symlink rule, the deny list and the minimal environment must be tested in #137 and #142, or the
  isolation is weaker than measured here.
- Private IPv6 ranges cannot be denied with Deno 2.9.8 (finding 5); only `[::1]` and `[::]` are. An allowed name
  that resolves to a private IPv6 address of the local network is not blocked.
- A widget cannot use a service that needs an API key until an extension story adds secret settings,
  stored encrypted as share logins are ([ADR 0008](0008-share-credential-storage.md), #91).

## To validate

- #137: the daemon launches an extension with these flags from the PyInstaller executable, on both OS,
  and the malicious extension of the prototype is refused as above (lifecycle tests: install, start,
  stop, remove without restarting anything).
- #142: a package holding a symlink, or asking for `network:localhost` or an IP, is refused at install.
- #144: the targets of section 6 stop a busy or greedy extension on both OS; memory per extension is
  measured.
- #284: the member in charge of the home screen confirms that the format fits the reserved slot.
- `ui-spec.md`: the closed list of widget icons is written before #153 (section 5 above).
- The one extension with a rich UI allowed by the scope (`CLAUDE.md`): which one is `TBD`, chosen by
  the group among #150, #152 and #153.
- Linux was tested under WSL 2 only; CI on Linux runs the prototype again in #137.

## Related decisions

- ADR 0002: daemon and clients architecture (extensions are child processes).
- ADR 0003: control API protocol (`extension.changed` event, error codes).
- ADR 0005: data storage (`extension` and `extension_permission` tables).
