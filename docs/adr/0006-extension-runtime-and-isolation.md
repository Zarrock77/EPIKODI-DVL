# ADR 0006: Extension runtime, isolation and widget format

- **Status**: proposed, to be reviewed by the group
- **Date**: 2026-11-24
- **Decision makers**: the group (names to be filled in)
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
([Deno](https://github.com/comelemasnedechermont/EPIKODI-DVL/blob/dev/prototypes/extension-isolation/deno/README.md),
[WebAssembly](https://github.com/comelemasnedechermont/EPIKODI-DVL/blob/dev/prototypes/extension-isolation/wasm/README.md)),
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
- **Environment**: only what Deno needs (`PATH`, `SystemRoot` on Windows, `DENO_DIR` in the daemon
  data folder, `NO_COLOR`). No secret of the daemon reaches an extension.
- **Working folder**: the extension's own data folder, created by the daemon.
- **No links**: the installer refuses a package that holds a symlink, a hard link or a Windows
  junction, and the daemon only grants folders it created itself (finding 1).
- **Limits**: a timeout per call (5 s by default), the process killed on timeout. CPU and memory
  quotas are added in #144 with the OS (a Job Object on Windows, `setrlimit` on Linux); until then
  they are a known limit.
- **Output**: stdout carries the protocol only; stderr is captured into the daemon log.

### 3. Protocol

- **JSON-RPC 2.0 over stdin and stdout**, one JSON object per line, in both directions: the daemon
  calls the extension (`initialize`, `shutdown`, `widget.render`...), and the extension calls the
  daemon (`library.search`...).
- The first call is `initialize`, with the protocol version **`1`** and the granted permissions. An
  extension whose manifest asks for another `api_version` is refused at install (#135).
- **Every call from the extension to the daemon is checked** against the permissions stored in
  `extension_permission` (ADR 0005); a refused call returns a JSON-RPC error with the missing
  permission. The detailed method list is #139.

### 4. Permissions of the first version

| Permission | What it allows | How it is enforced |
|---|---|---|
| `network:<host>` | HTTPS to that host only (port 443) | `--allow-net=<host>:443` |
| `storage` | Read and write in its own data folder | `--allow-read=<data> --allow-write=<data>` |
| `library.read` | Read the library (films, series, music) through the API | Checked by the daemon on each call |
| `library.write` | Change metadata of the library (a metadata provider) | Checked by the daemon on each call |
| `player.control` | Send playback commands | Checked by the daemon on each call |
| `widget` | Show a home-screen widget (section 5) | Checked by the daemon on each call |

Anything else is refused. The user accepts the list at install time, in plain language (#142).

### 5. Home-screen widget format (#306)

An extension with the `widget` permission answers `widget.render` with **data**, never markup or
script. The desktop app draws it with its own components, colours and focus ring
(`docs/design/ui-spec.md`), in the slot reserved on the home screen (#284).

- **Blocks**, at most 6, drawn in order:
  - `text`: a line of text (at most 80 characters), with a style `title` or `body`;
  - `icon`: a name from the icon set of the UI specification, with a required `label`;
  - `image`: a file of the extension package, served by the daemon, with a required `label`;
  - `value`: a `label`, a `value` and an optional `unit` (« Température », « 14 », « °C »);
  - `action`: a button with a `label` that calls the extension method `widget.action` with its `id`.
- **Accessible by construction**: every block has a text read by the screen reader; the widget is one
  focusable group (its actions are reachable with the arrows); colours come from the theme roles, so
  nothing is conveyed by colour alone.
- **Refresh**: the answer carries `refresh_seconds`, at least 60. The daemon calls `widget.render` and
  sends the result to the clients; a failed call keeps the last result marked as stale, and the slot is
  hidden if there was none (#153: no crash when the service is down).
- **Settings**: the manifest declares settings (a text, a number or a choice, with a label), drawn as a
  form by the client and stored by the daemon; they come back in the parameters of `widget.render`.
- **Size**: at most 16 KB per answer. The slot measures come from #284.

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
- The group writes extensions in TypeScript, a second language next to Python and Dart.
- Deno's permissions are checks inside one process, not an OS sandbox: a Deno or V8 bug is an escape.
  The OS limits of #144 are defence in depth, not a replacement.
- The symlink rule and the minimal environment must be tested in #137 and #142, or the isolation is
  weaker than measured here.

## To validate

- #137: the daemon launches an extension with these flags from the PyInstaller executable, on both OS,
  and the malicious extension of the prototype is refused as above (lifecycle tests).
- #142: a package holding a symlink is refused at install.
- #144: CPU and memory limits stop a busy extension on both OS; memory per extension is measured.
- #284: the member in charge of the home screen confirms that the format fits the reserved slot.
- Linux was tested under WSL 2 only; CI on Linux runs the prototype again in #137.

## Related decisions

- ADR 0002: daemon and clients architecture (extensions are child processes).
- ADR 0003: control API protocol (`extension.changed` event, error codes).
- ADR 0005: data storage (`extension` and `extension_permission` tables).
