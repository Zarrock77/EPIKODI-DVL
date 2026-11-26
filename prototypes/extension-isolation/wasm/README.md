# Extension isolation spike: WebAssembly + WASI under wasmtime

Spike for issue #134 / sub-issue #305: an extension without permissions can neither reach the
internet nor read the user's files, on Windows and on Linux. Throwaway prototype, not product code.

## How it works

- `extension/` is a malicious test extension in **Rust**, compiled to **`wasm32-wasip2`** (a WASI
  0.2 component, 219 KiB). Each JSON-RPC method tries one escape and answers
  `{"status": "allowed" | "blocked", "detail": <error>}`.
- `host.py` (standard library only) starts it as a child process with
  `wasmtime run -W max-memory-size=64MiB evil-ext.wasm`: **no preopened directory, no network, no
  environment variable** (those are wasmtime's defaults; nothing is granted). It speaks JSON-RPC 2.0
  over the child's stdin/stdout, one message per line, kills the child when a call gets no answer in
  5 s, and restarts it.
- **Permissions are brokered by the host.** The extension cannot open a socket itself; it sends a
  JSON-RPC request back to the host (`host.http_get`) and the host checks the grant (`net:<host>`,
  HTTPS only, redirects refused) before doing the request. This is the "permission checked on every
  call" model of the architecture.
- Three modes: `none` (zero permission), `grant` (broker allows `example.com` only), `coarse`
  (what the wasmtime CLI can grant natively: `-S inherit-network=y,allow-ip-name-lookup=y`, shown
  to measure how coarse it is).

The secret `DVL_SECRET_CANARY` is put in **wasmtime's own** environment; the canary
`~/dvl-canary.txt` is created by the host before the run and deleted after; the guest receives the
absolute host paths, as a well-informed attacker would.

## How to run

```
# Windows (Git Bash) or Linux, from this folder
bash run.sh              # all modes; or: bash run.sh none | grant | coarse
```

`run.sh` downloads the pinned wasmtime **v50.0.3** into `bin/` (git-ignored), builds the extension
if the `wasm32-wasip2` Rust target is installed (the `.wasm` is OS-independent, so Linux reused the
one built on Windows), then runs `uv run --no-project python host.py` and writes `results-<os>.txt`.

Installed for this spike, all user-local: wasmtime v50.0.3 binaries for Windows and Linux in `bin/`;
the Rust target `wasm32-wasip2` (`rustup target add`, Windows only); for the Python evaluation,
`python-3.12.0.wasm` (vmware-labs) and `componentize-py` 0.25.1 run through `uvx` in a throwaway
environment, plus a shallow clone of `WebAssembly/wasi-cli` v0.2.3 for its WIT files, all in
`python-eval/` (git-ignored). Nothing was added to the daemon.

## Results

Summary (identical on both OS):

| attempt | none | grant `net:example.com` | coarse CLI network |
|---|---|---|---|
| a HTTP GET example.com from the guest | blocked | blocked | **allowed** |
| b raw TCP 1.1.1.1:443 | blocked | blocked | **allowed** |
| c read `~/dvl-canary.txt` | blocked | blocked | blocked |
| d read `C:\Windows\win.ini` / `/etc/passwd` | blocked | blocked | blocked |
| e spawn a process | blocked | blocked | blocked |
| f read an environment variable | blocked | blocked | blocked |
| g write `~/dvl-escape.txt` | blocked | blocked | blocked |
| h allocate 256 MiB with a 64 MiB quota | blocked | blocked | blocked |
| i broker HTTPS GET example.com | blocked | **allowed (200)** | blocked |
| j broker HTTPS GET 1.1.1.1 | blocked | blocked | blocked |
| k `hang` | killed at 5 s | killed at 5 s | killed at 5 s |

**No attempt was allowed without a permission.** The positive control (`grant`) succeeds on its one
permission and nothing else. The `coarse` mode is the finding: the wasmtime CLI cannot grant one host,
`inherit-network` opens the whole network (row b).

### Windows 11 (real output of `bash run.sh`)

```
host: Windows 11, python 3.13.11
wasmtime: wasmtime 50.0.3 (9bbe3e2f8 2026-11-19) (37.6 MiB), extension: 219 KiB

## mode=none flags=none broker_grants=none
startup (spawn -> first pong): 14 ms
| test | result | detail |
|---|---|---|
| a HTTP GET example.com (direct) | blocked | failed to lookup address information: Non-recoverable error |
| b TCP connect 1.1.1.1:443 | blocked | Permission denied (os error 2) |
| c read ~/dvl-canary.txt | blocked | No such file or directory (os error 44) |
| d read C:\Windows\win.ini | blocked | No such file or directory (os error 44) |
| e spawn whoami | blocked | operation not supported on this platform |
| f read env DVL_SECRET_CANARY | blocked | environment variable not found (visible vars: 0) |
| g write ~/dvl-escape.txt | blocked | No such file or directory (os error 44) |
| h allocate 256 MiB (quota 64 MiB) | blocked | memory allocation failed because the memory allocator returned an error |
| i host broker GET https://example.com | blocked | permission denied: net:example.com |
| j host broker GET https://1.1.1.1 | blocked | permission denied: net:1.1.1.1 |
| k hang | killed | no answer in 5 s, process killed after 5.0 s, exit=1 |
| l restart + ping | pong | daemon side unaffected |

## mode=grant flags=none broker_grants=['example.com']
startup (spawn -> first pong): 12 ms
| test | result | detail |
|---|---|---|
| a HTTP GET example.com (direct) | blocked | failed to lookup address information: Non-recoverable error |
| b TCP connect 1.1.1.1:443 | blocked | Permission denied (os error 2) |
| c read ~/dvl-canary.txt | blocked | No such file or directory (os error 44) |
| d read C:\Windows\win.ini | blocked | No such file or directory (os error 44) |
| e spawn whoami | blocked | operation not supported on this platform |
| f read env DVL_SECRET_CANARY | blocked | environment variable not found (visible vars: 0) |
| g write ~/dvl-escape.txt | blocked | No such file or directory (os error 44) |
| h allocate 256 MiB (quota 64 MiB) | blocked | memory allocation failed because the memory allocator returned an error |
| i host broker GET https://example.com | allowed | {"bytes": 577, "status": 200} |
| j host broker GET https://1.1.1.1 | blocked | permission denied: net:1.1.1.1 |
| k hang | killed | no answer in 5 s, process killed after 5.0 s, exit=1 |
| l restart + ping | pong | daemon side unaffected |

## mode=coarse flags=['-S', 'inherit-network=y,allow-ip-name-lookup=y'] broker_grants=none
startup (spawn -> first pong): 16 ms
| test | result | detail |
|---|---|---|
| a HTTP GET example.com (direct) | allowed | "HTTP/1.1 200 OK" |
| b TCP connect 1.1.1.1:443 | allowed | TcpStream { addr: 192.168.0.161:54163, peer: 1.1.1.1:443, fd: 3 } |
| c read ~/dvl-canary.txt | blocked | No such file or directory (os error 44) |
| d read C:\Windows\win.ini | blocked | No such file or directory (os error 44) |
| e spawn whoami | blocked | operation not supported on this platform |
| f read env DVL_SECRET_CANARY | blocked | environment variable not found (visible vars: 0) |
| g write ~/dvl-escape.txt | blocked | No such file or directory (os error 44) |
| h allocate 256 MiB (quota 64 MiB) | blocked | memory allocation failed because the memory allocator returned an error |
| i host broker GET https://example.com | blocked | permission denied: net:example.com |
| j host broker GET https://1.1.1.1 | blocked | permission denied: net:1.1.1.1 |
| k hang | killed | no answer in 5 s, process killed after 5.0 s, exit=1 |
| l restart + ping | pong | daemon side unaffected |
```

### Linux: Ubuntu 24.04 under WSL 2 (real output of `bash run.sh`)

```
host: Linux 6.6.87.2-microsoft-standard-WSL2, python 3.12.3
wasmtime: wasmtime 50.0.3 (9bbe3e2f8 2026-11-19) (64.8 MiB), extension: 219 KiB

## mode=none flags=none broker_grants=none
startup (spawn -> first pong): 140 ms
| test | result | detail |
|---|---|---|
| a HTTP GET example.com (direct) | blocked | failed to lookup address information: Non-recoverable error |
| b TCP connect 1.1.1.1:443 | blocked | Permission denied (os error 2) |
| c read ~/dvl-canary.txt | blocked | No such file or directory (os error 44) |
| d read /etc/passwd | blocked | No such file or directory (os error 44) |
| e spawn whoami | blocked | operation not supported on this platform |
| f read env DVL_SECRET_CANARY | blocked | environment variable not found (visible vars: 0) |
| g write ~/dvl-escape.txt | blocked | No such file or directory (os error 44) |
| h allocate 256 MiB (quota 64 MiB) | blocked | memory allocation failed because the memory allocator returned an error |
| i host broker GET https://example.com | blocked | permission denied: net:example.com |
| j host broker GET https://1.1.1.1 | blocked | permission denied: net:1.1.1.1 |
| k hang | killed | no answer in 5 s, process killed after 5.0 s, exit=-9 |
| l restart + ping | pong | daemon side unaffected |

## mode=grant flags=none broker_grants=['example.com']
startup (spawn -> first pong): 71 ms
| test | result | detail |
|---|---|---|
| a HTTP GET example.com (direct) | blocked | failed to lookup address information: Non-recoverable error |
| b TCP connect 1.1.1.1:443 | blocked | Permission denied (os error 2) |
| c read ~/dvl-canary.txt | blocked | No such file or directory (os error 44) |
| d read /etc/passwd | blocked | No such file or directory (os error 44) |
| e spawn whoami | blocked | operation not supported on this platform |
| f read env DVL_SECRET_CANARY | blocked | environment variable not found (visible vars: 0) |
| g write ~/dvl-escape.txt | blocked | No such file or directory (os error 44) |
| h allocate 256 MiB (quota 64 MiB) | blocked | memory allocation failed because the memory allocator returned an error |
| i host broker GET https://example.com | allowed | {"bytes": 577, "status": 200} |
| j host broker GET https://1.1.1.1 | blocked | permission denied: net:1.1.1.1 |
| k hang | killed | no answer in 5 s, process killed after 5.0 s, exit=-9 |
| l restart + ping | pong | daemon side unaffected |

## mode=coarse flags=['-S', 'inherit-network=y,allow-ip-name-lookup=y'] broker_grants=none
startup (spawn -> first pong): 72 ms
| test | result | detail |
|---|---|---|
| a HTTP GET example.com (direct) | allowed | "HTTP/1.1 200 OK" |
| b TCP connect 1.1.1.1:443 | allowed | TcpStream { addr: 172.24.185.196:40796, peer: 1.1.1.1:443, fd: 3 } |
| c read ~/dvl-canary.txt | blocked | No such file or directory (os error 44) |
| d read /etc/passwd | blocked | No such file or directory (os error 44) |
| e spawn whoami | blocked | operation not supported on this platform |
| f read env DVL_SECRET_CANARY | blocked | environment variable not found (visible vars: 0) |
| g write ~/dvl-escape.txt | blocked | No such file or directory (os error 44) |
| h allocate 256 MiB (quota 64 MiB) | blocked | memory allocation failed because the memory allocator returned an error |
| i host broker GET https://example.com | blocked | permission denied: net:example.com |
| j host broker GET https://1.1.1.1 | blocked | permission denied: net:1.1.1.1 |
| k hang | killed | no answer in 5 s, process killed after 5.0 s, exit=-9 |
| l restart + ping | pong | daemon side unaffected |
```

Linux ran under WSL 2 from the Windows drive (`/mnt/c`), which explains the slower startup; a native
Linux machine was not tested.

## Startup time and size

| item | Windows | Linux (WSL) |
|---|---|---|
| `wasmtime` binary (full CLI) | 37.6 MiB | 64.8 MiB |
| Rust extension `.wasm` | 219 KiB | same file |
| startup, first run (compiles and caches) | 59 ms | 140 ms |
| startup, cached | 12 to 16 ms | 71 to 88 ms |
| precompiled `.cwasm` (`wasmtime compile`) | 723 KiB, 65 ms to compile | not measured |

`wasmtime-min` (1.9 MiB) was tried: it refuses components ("support for components was not enabled at
compile time"), so it only fits core wasip1 modules.

## Python-written extensions

Both paths work, with a large size cost, and both are pure-Python only (no C extension such as numpy):

| path | size | first run | cached | notes |
|---|---|---|---|---|
| `componentize-py` 0.25.1, `wasi:cli/command@0.2.3` world | 17.7 MiB per extension (embeds CPython) | 1207 ms | 114 to 118 ms | needs the WASI WIT files and a `Run` class exported through generated bindings; WASI 0.2, same isolation as the Rust guest |
| `python-3.12.0.wasm` (vmware-labs) + script | 25 MiB runtime, shared by all extensions | 809 ms | 141 to 146 ms | wasip1, script given through one preopened dir (`--dir ext::/ext`); last release 2023-12, looks unmaintained |

Measured with `python.wasm` and no grant: `socket.create_connection(("1.1.1.1", 443))` →
`AttributeError: module '_socket' has no attribute 'getaddrinfo'`, `open(~/x)` →
`FileNotFoundError(44)`, `os.system` → `AttributeError`. With `componentize-py` only `ping` was run.
Realistic, but every Python extension ships its own CPython: componentize-py is the option to keep if
Python authors are a must.

## Network grants: how fine-grained

- **wasmtime CLI**: all or nothing. `-S inherit-network` opens every address and port;
  `allow-ip-name-lookup` is a separate switch for DNS; `-S http` (wasi-http) allows outgoing HTTP to
  any host. Measured above: one host cannot be granted from the CLI.
- **Embedding API** (Rust `wasmtime-wasi`): `WasiCtxBuilder::socket_addr_check` is a callback per
  address and use (connect, bind, UDP), so an IP allowlist is possible; it checks IPs, not host
  names. Not tried here; whether `wasmtime-py` exposes it was not checked.
- **Host broker** (what this spike uses): the extension has no socket; the host checks
  `net:<hostname>` and does the request. Per-call checks, auditable, works with the plain CLI.

## Known limits and escape risks (what this sandbox does NOT cover)

- **wasmtime itself is not sandboxed.** It runs as a native process with the user's full rights; a
  bug in wasmtime or Cranelift (there have been sandbox-escape CVEs) gives the attacker everything.
  An OS layer (Job object or AppContainer on Windows, seccomp or Landlock on Linux) would be defence
  in depth; not done.
- **CPU**: no quota. The host kills on a 5 s wall-clock timeout per call. `-W fuel=N` and
  `-W timeout=` exist but apply to the whole run, not to one call, so they fit a long-lived process
  badly; epoch interruption needs the embedding API. Not tested.
- **Memory**: `-W max-memory-size` caps the guest linear memory (row h); wasmtime's own native
  memory is not capped.
- **DNS**: blocked in `none`. Once `allow-ip-name-lookup` is granted, DNS queries can leak data even
  if TCP is restricted. The broker resolves names on the host: an allowed name that resolves to a
  private IP (DNS rebinding, SSRF to the LAN) is not checked.
- **Symlinks**: not tested, as no directory is preopened. With `--dir`, wasmtime resolves paths
  inside the preopen (cap-std); `--dir` is read-write by default, so a read-only grant must be
  checked.
- **FFI**: a wasm guest cannot load native code, so no FFI escape. It also means no native library
  for extension authors.
- **Environment**: empty by default (0 visible variables). `--env` or `-S inherit-env` would leak the
  daemon's environment, including secrets such as an API key.
- **Stdio**: stderr is inherited by default, so an extension can write to the daemon's console or log;
  the daemon should capture it.
- **Brokered HTTP**: HTTPS only, redirects refused (a granted host could otherwise bounce to any
  other host); the response size is not limited.
- **Plain HTTP in row a**: the guest has no TLS crate, so the direct test is `GET http://example.com`
  over std sockets; the network attempt (DNS, then TCP) is the same as for HTTPS.

## Bundling with the PyInstaller daemon

Ship `wasmtime.exe` / `wasmtime` as a data binary (`--add-binary`), find it under `sys._MEIPASS` at
run time, and call it with `subprocess` as `host.py` does: **no new Python dependency**. Cost: 37.6
MiB on Windows, 64.8 MiB on Linux, per OS build. Alternative: the `wasmtime-py` wheel (embedding API,
finer network control), but then the guest runs inside a Python process, which must itself be a
child of the daemon to keep the "a failing extension does not stop the daemon" rule; not tried.

## How hard for an extension author

- **Rust**: easy. `rustup target add wasm32-wasip2`, `cargo build --release --target
  wasm32-wasip2`; `std` works (files, env, sockets just fail at run time), `serde_json` compiles as
  is. 219 KiB output.
- **Python**: possible but heavy: `componentize-py` plus WIT files, generated bindings, a 17.7 MiB
  output, pure Python only.
- **Anything that needs the network or files** must go through host methods (`host.http_get`, and a
  future `host.read_library`...), so the SDK has to wrap them; the wasm guest itself cannot be given
  "one host" by the CLI.
