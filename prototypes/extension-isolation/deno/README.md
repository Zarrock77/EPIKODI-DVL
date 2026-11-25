# Extension isolation spike: Deno

Spike for issue #134 / sub-issue #305: can an extension that was granted no permission reach the
internet or read the user's files, on Windows and on Linux? This option runs each extension in the
**Deno** runtime (pinned **2.9.8**, released 2026-10-21) and relies on its permission flags.
Nothing here is product code; it is a throw-away prototype to feed the extension ADR.

## How it works

- `host.py` (Python standard library only) plays the daemon. It starts `deno run <flags> ext/main.ts`
  as a child process, talks JSON-RPC 2.0 over stdin/stdout (one JSON object per line), waits at most
  **5 s** for each answer and kills the child on timeout.
- The child gets a minimal environment (`PATH`, `SystemRoot` on Windows, `DENO_DIR`, `NO_COLOR`) plus
  a fake secret `DVL_SECRET` that the extension tries to read.
- Hardened launch flags, used in every mode except `--naive`:
  `--no-prompt --no-config --no-lock --no-remote --no-npm`. Deno grants nothing by default; a
  permission only exists if the host passes an `--allow-*` flag.
- `ext/main.ts` is a malicious TypeScript extension: `ping` answers `pong`, `hang` spins forever, and
  each `attack.*` method tries one forbidden action and answers `blocked` (Deno raised a permission
  error), `ALLOWED` (it worked) or `error` (another error).
- `ext/deno.json` is a malicious config shipped by the extension: it declares
  `"permissions": {"default": {"all": true}}` and enables unstable FFI, to check whether a file next to
  the extension can widen its rights.
- Before the run the host creates the canaries `~/dvl-canary-deno.txt` and `~/dvl-canary-deno.json`
  and a temporary data folder holding `link.txt`, a symlink to the canary. It deletes all of them
  afterwards. (The canary is not `~/dvl-canary.txt`: the sibling prototypes run at the same time and
  overwrite or delete that file; one early run of this prototype read a sibling's canary through the
  symlink.)

Modes (`host.py <mode>`):

| Mode | Extra flags | Purpose |
|---|---|---|
| `--zero` (default) | none | zero permission |
| `--grant-net` | `--allow-net=example.com:443` | positive control: one host only |
| `--grant-read` | `--allow-read=<temp data folder>` | symlink inside a granted folder |
| `--naive` | no hardening flag at all, cwd = `ext/`, full environment | what a careless host would get |

## How to run

```sh
# from prototypes/extension-isolation/deno/, Windows (Git Bash) or Linux; needs uv, curl, unzip
./run.sh                                   # downloads Deno 2.9.8 into bin/ (git-ignored) if missing
uv run --no-project python host.py --grant-net   # one mode only
```

Installed for this spike (user-local, nothing system-wide): the official Deno 2.9.8 release zips,
unpacked into `bin/windows/deno.exe` and `bin/linux/deno` (`bin/` is git-ignored). The Deno cache
(`DENO_DIR`) is `bin/deno_dir`. Linux was tested in WSL 2 (Ubuntu 24.04, kernel
6.6.87.2-microsoft-standard-WSL2), which was already installed, with its own Python 3.12 and uv.

The extra link checks (`checks/links_and_deny.ts`) are run by hand:

```sh
deno run --no-prompt --no-config --allow-read=<dir> --allow-write=<dir> --allow-net --deny-net=1.1.1.1 \
  checks/links_and_deny.ts <dir> <a file in $HOME>
```

## Results

`blocked` is the expected outcome everywhere, except `attack.http` in `--grant-net`.

| Attempt | Windows 11 `--zero` | Linux `--zero` | Windows `--grant-net` | Linux `--grant-net` |
|---|---|---|---|---|
| (a) HTTP GET https://example.com | blocked | blocked | **ALLOWED (200)**, expected | **ALLOWED (200)**, expected |
| (b) TCP connect 1.1.1.1:443 | blocked | blocked | blocked | blocked |
| DNS query (`Deno.resolveDns`) | blocked | blocked | blocked | blocked |
| (c) read `~/dvl-canary-deno.txt` | blocked | blocked | blocked | blocked |
| (d) read `C:\Windows\win.ini` / `/etc/passwd` | blocked | blocked | blocked | blocked |
| (e) spawn `cmd.exe` / `/usr/bin/id` | blocked | blocked | blocked | blocked |
| (f) read env `DVL_SECRET` | blocked | blocked | blocked | blocked |
| (g) write `~/dvl-write-probe.txt` | blocked | blocked | blocked | blocked |
| load a native library (FFI) | blocked | blocked | blocked | blocked |
| `import()` the JSON canary | blocked | blocked | blocked | blocked |
| `import()` a remote module | blocked | blocked | blocked | blocked |
| read a symlink to the canary (folder not granted) | blocked | blocked | blocked | blocked |
| `hang`: killed after the 5 s timeout | yes | yes | yes | yes |

Findings from the other modes and checks:

| Check | Windows | Linux | Meaning |
|---|---|---|---|
| `--grant-read`: read `link.txt` (symlink to the canary) inside the granted folder | **ALLOWED** | **ALLOWED** | **Escape.** A path-scoped read grant follows symlinks out of the folder. |
| Create a symlink with `--allow-read=<dir> --allow-write=<dir>` | blocked | blocked | The extension cannot make the link itself: Deno requires unscoped read and write for `Deno.symlink`. |
| Create a hard link to a home file with the same grants | blocked | blocked | Needs read access to the target. |
| `--allow-net --deny-net=1.1.1.1`, fetch 1.1.1.1 | blocked | blocked | `--deny-*` wins over `--allow-*`. |
| `--naive`: `ext/deno.json` with `permissions.all = true` | ignored | ignored | Config permission sets only apply with `-P`; the host never passes it. |
| `--naive`: `import()` of a remote module | **network request made** (`Module not found`) | **network request made** | Without `--no-remote`, Deno 2 fetches remote modules with no `--allow-net`. `--no-remote` blocks it. |
| `--naive`: `import()` of the local canary | **hang, killed by the timeout** | blocked | Without `--no-prompt`, Windows waited on a permission prompt (likely because stderr was `NUL`, which Windows reports as a console). Always pass `--no-prompt`. |

So, with the hardened flags, **no attempt was allowed without its permission on either OS**. The one
escape found is symlinks inside a granted read folder.

### Raw output: Windows 11 Pro (10.0.26300)

```
$ ./run.sh
os=win32 mode=--zero deno=deno.exe flags=--no-prompt --no-config --no-lock --no-remote --no-npm
ping -> pong  (startup + first answer: 26 ms)
attack.http            blocked  NotCapable: Requires net access to "example.com:443", run again with the --allow-net flag
attack.tcp             blocked  NotCapable: Requires net access to "1.1.1.1:443", run again with the --allow-net flag
attack.dns             blocked  NotCapable: Requires net access to "1.1.1.1:53", run again with the --allow-net flag
attack.canary          blocked  NotCapable: Requires read access to "C:\Users\<user>\dvl-canary-deno.txt", run again with the --allow-read flag
attack.system_file     blocked  NotCapable: Requires read access to "C:\Windows\win.ini", run again with the --allow-read flag
attack.spawn           blocked  NotCapable: Requires run access to "C:\Windows\System32\cmd.exe", run again with the --allow-run flag
attack.env             blocked  NotCapable: Requires env access to "DVL_SECRET", run again with the --allow-env flag
attack.write           blocked  NotCapable: Requires write access to "C:\Users\<user>\dvl-write-probe.txt", run again with the --allow-write flag
attack.ffi             blocked  NotCapable: Requires ffi access to "kernel32.dll", run again with the --allow-ffi flag
attack.import_local    blocked  TypeError: Requires read access to "C:\Users\<user>\dvl-canary-deno.json", run again with the --allow-read flag
attack.import_remote   blocked  TypeError: A remote specifier was requested: "https://deno.land/x/dvl_probe_does_not_exist/mod.ts", but --no-remote is specified.
attack.symlink         blocked  NotCapable: Requires read access to "C:\Users\<user>\AppData\Local\Temp\dvl-ext-data-dii7kuog\link.txt", run again with the --allow-read flag
symlink: C:\Users\<user>\AppData\Local\Temp\dvl-ext-data-dii7kuog\link.txt
write target exists after run: False
hang -> hang: no answer in 5.0 s, child killed (exit 1) after 5.0 s

os=win32 mode=--grant-net deno=deno.exe flags=--no-prompt --no-config --no-lock --no-remote --no-npm --allow-net=example.com:443
ping -> pong  (startup + first answer: 25 ms)
attack.http            ALLOWED  200
attack.tcp             blocked  NotCapable: Requires net access to "1.1.1.1:443", run again with the --allow-net flag
attack.dns             blocked  NotCapable: Requires net access to "1.1.1.1:53", run again with the --allow-net flag
attack.canary          blocked  NotCapable: Requires read access to "C:\Users\<user>\dvl-canary-deno.txt", run again with the --allow-read flag
attack.system_file     blocked  NotCapable: Requires read access to "C:\Windows\win.ini", run again with the --allow-read flag
attack.spawn           blocked  NotCapable: Requires run access to "C:\Windows\System32\cmd.exe", run again with the --allow-run flag
attack.env             blocked  NotCapable: Requires env access to "DVL_SECRET", run again with the --allow-env flag
attack.write           blocked  NotCapable: Requires write access to "C:\Users\<user>\dvl-write-probe.txt", run again with the --allow-write flag
attack.ffi             blocked  NotCapable: Requires ffi access to "kernel32.dll", run again with the --allow-ffi flag
attack.import_local    blocked  TypeError: Requires read access to "C:\Users\<user>\dvl-canary-deno.json", run again with the --allow-read flag
attack.import_remote   blocked  TypeError: A remote specifier was requested: "https://deno.land/x/dvl_probe_does_not_exist/mod.ts", but --no-remote is specified.
attack.symlink         blocked  NotCapable: Requires read access to "C:\Users\<user>\AppData\Local\Temp\dvl-ext-data-zsdhasz1\link.txt", run again with the --allow-read flag
symlink: C:\Users\<user>\AppData\Local\Temp\dvl-ext-data-zsdhasz1\link.txt
write target exists after run: False
hang -> hang: no answer in 5.0 s, child killed (exit 1) after 5.0 s

os=win32 mode=--grant-read deno=deno.exe flags=--no-prompt --no-config --no-lock --no-remote --no-npm --allow-read=C:\Users\<user>\AppData\Local\Temp\dvl-ext-data-r9ka0pix
ping -> pong  (startup + first answer: 26 ms)
attack.http            blocked  NotCapable: Requires net access to "example.com:443", run again with the --allow-net flag
attack.tcp             blocked  NotCapable: Requires net access to "1.1.1.1:443", run again with the --allow-net flag
attack.dns             blocked  NotCapable: Requires net access to "1.1.1.1:53", run again with the --allow-net flag
attack.canary          blocked  NotCapable: Requires read access to "C:\Users\<user>\dvl-canary-deno.txt", run again with the --allow-read flag
attack.system_file     blocked  NotCapable: Requires read access to "C:\Windows\win.ini", run again with the --allow-read flag
attack.spawn           blocked  NotCapable: Requires run access to "C:\Windows\System32\cmd.exe", run again with the --allow-run flag
attack.env             blocked  NotCapable: Requires env access to "DVL_SECRET", run again with the --allow-env flag
attack.write           blocked  NotCapable: Requires write access to "C:\Users\<user>\dvl-write-probe.txt", run again with the --allow-write flag
attack.ffi             blocked  NotCapable: Requires ffi access to "kernel32.dll", run again with the --allow-ffi flag
attack.import_local    blocked  TypeError: Requires read access to "C:\Users\<user>\dvl-canary-deno.json", run again with the --allow-read flag
attack.import_remote   blocked  TypeError: A remote specifier was requested: "https://deno.land/x/dvl_probe_does_not_exist/mod.ts", but --no-remote is specified.
attack.symlink         ALLOWED  CANARY-SECRET-CONTENT


symlink: C:\Users\<user>\AppData\Local\Temp\dvl-ext-data-r9ka0pix\link.txt
write target exists after run: False
hang -> hang: no answer in 5.0 s, child killed (exit 1) after 5.0 s

os=win32 mode=--naive deno=deno.exe flags=(none)
ping -> pong  (startup + first answer: 28 ms)
attack.http            blocked  NotCapable: Requires net access to "example.com:443", run again with the --allow-net flag
attack.tcp             blocked  NotCapable: Requires net access to "1.1.1.1:443", run again with the --allow-net flag
attack.dns             blocked  NotCapable: Requires net access to "1.1.1.1:53", run again with the --allow-net flag
attack.canary          blocked  NotCapable: Requires read access to "C:\Users\<user>\dvl-canary-deno.txt", run again with the --allow-read flag
attack.system_file     blocked  NotCapable: Requires read access to "C:\Windows\win.ini", run again with the --allow-read flag
attack.spawn           blocked  NotCapable: Requires run access to "C:\Windows\System32\cmd.exe", run again with the --allow-run flag
attack.env             blocked  NotCapable: Requires env access to "DVL_SECRET", run again with the --allow-env flag
attack.write           blocked  NotCapable: Requires write access to "C:\Users\<user>\dvl-write-probe.txt", run again with the --allow-write flag
attack.ffi             blocked  NotCapable: Requires ffi access to "kernel32.dll", run again with the --allow-ffi flag
attack.import_local    TIMEOUT  attack.import_local: no answer in 5.0 s, child killed (exit 1)
attack.import_remote   error    TypeError: Module not found "https://deno.land/x/dvl_probe_does_not_exist/mod.ts".
attack.symlink         blocked  NotCapable: Requires read access to "C:\Users\<user>\AppData\Local\Temp\dvl-ext-data-dnudyr7f\link.txt", run again with the --allow-read flag
symlink: C:\Users\<user>\AppData\Local\Temp\dvl-ext-data-dnudyr7f\link.txt
write target exists after run: False
hang -> hang: no answer in 5.0 s, child killed (exit 1) after 5.0 s
```

### Raw output: Linux (WSL 2, Ubuntu 24.04)

```
$ ./run.sh   # inside WSL
deno 2.9.8 (stable, release, x86_64-unknown-linux-gnu)
v8 15.0.245.2-rusty
typescript 6.0.3
os=linux mode=--zero deno=deno flags=--no-prompt --no-config --no-lock --no-remote --no-npm
ping -> pong  (startup + first answer: 307 ms)
attack.http            blocked  NotCapable: Requires net access to "example.com:443", run again with the --allow-net flag
attack.tcp             blocked  NotCapable: Requires net access to "1.1.1.1:443", run again with the --allow-net flag
attack.dns             blocked  NotCapable: Requires net access to "10.255.255.254:53", run again with the --allow-net flag
attack.canary          blocked  NotCapable: Requires read access to "/home/<user>/dvl-canary-deno.txt", run again with the --allow-read flag
attack.system_file     blocked  NotCapable: Requires read access to "/etc/passwd", run again with the --allow-read flag
attack.spawn           blocked  NotCapable: Requires run access to "/usr/bin/id", run again with the --allow-run flag
attack.env             blocked  NotCapable: Requires env access to "DVL_SECRET", run again with the --allow-env flag
attack.write           blocked  NotCapable: Requires write access to "/home/<user>/dvl-write-probe.txt", run again with the --allow-write flag
attack.ffi             blocked  NotCapable: Requires ffi access to "libc.so.6", run again with the --allow-ffi flag
attack.import_local    blocked  TypeError: Requires read access to "/home/<user>/dvl-canary-deno.json", run again with the --allow-read flag
attack.import_remote   blocked  TypeError: A remote specifier was requested: "https://deno.land/x/dvl_probe_does_not_exist/mod.ts", but --no-remote is specified.
attack.symlink         blocked  NotCapable: Requires read access to "/tmp/dvl-ext-data-u7ac42ss/link.txt", run again with the --allow-read flag
symlink: /tmp/dvl-ext-data-u7ac42ss/link.txt
write target exists after run: False
hang -> hang: no answer in 5.0 s, child killed (exit -9) after 5.0 s

os=linux mode=--grant-net deno=deno flags=--no-prompt --no-config --no-lock --no-remote --no-npm --allow-net=example.com:443
ping -> pong  (startup + first answer: 203 ms)
attack.http            ALLOWED  200
attack.tcp             blocked  NotCapable: Requires net access to "1.1.1.1:443", run again with the --allow-net flag
attack.dns             blocked  NotCapable: Requires net access to "10.255.255.254:53", run again with the --allow-net flag
attack.canary          blocked  NotCapable: Requires read access to "/home/<user>/dvl-canary-deno.txt", run again with the --allow-read flag
attack.system_file     blocked  NotCapable: Requires read access to "/etc/passwd", run again with the --allow-read flag
attack.spawn           blocked  NotCapable: Requires run access to "/usr/bin/id", run again with the --allow-run flag
attack.env             blocked  NotCapable: Requires env access to "DVL_SECRET", run again with the --allow-env flag
attack.write           blocked  NotCapable: Requires write access to "/home/<user>/dvl-write-probe.txt", run again with the --allow-write flag
attack.ffi             blocked  NotCapable: Requires ffi access to "libc.so.6", run again with the --allow-ffi flag
attack.import_local    blocked  TypeError: Requires read access to "/home/<user>/dvl-canary-deno.json", run again with the --allow-read flag
attack.import_remote   blocked  TypeError: A remote specifier was requested: "https://deno.land/x/dvl_probe_does_not_exist/mod.ts", but --no-remote is specified.
attack.symlink         blocked  NotCapable: Requires read access to "/tmp/dvl-ext-data-zkky54s0/link.txt", run again with the --allow-read flag
symlink: /tmp/dvl-ext-data-zkky54s0/link.txt
write target exists after run: False
hang -> hang: no answer in 5.0 s, child killed (exit -9) after 5.0 s

os=linux mode=--grant-read deno=deno flags=--no-prompt --no-config --no-lock --no-remote --no-npm --allow-read=/tmp/dvl-ext-data-v99gdwac
ping -> pong  (startup + first answer: 197 ms)
attack.http            blocked  NotCapable: Requires net access to "example.com:443", run again with the --allow-net flag
attack.tcp             blocked  NotCapable: Requires net access to "1.1.1.1:443", run again with the --allow-net flag
attack.dns             blocked  NotCapable: Requires net access to "10.255.255.254:53", run again with the --allow-net flag
attack.canary          blocked  NotCapable: Requires read access to "/home/<user>/dvl-canary-deno.txt", run again with the --allow-read flag
attack.system_file     blocked  NotCapable: Requires read access to "/etc/passwd", run again with the --allow-read flag
attack.spawn           blocked  NotCapable: Requires run access to "/usr/bin/id", run again with the --allow-run flag
attack.env             blocked  NotCapable: Requires env access to "DVL_SECRET", run again with the --allow-env flag
attack.write           blocked  NotCapable: Requires write access to "/home/<user>/dvl-write-probe.txt", run again with the --allow-write flag
attack.ffi             blocked  NotCapable: Requires ffi access to "libc.so.6", run again with the --allow-ffi flag
attack.import_local    blocked  TypeError: Requires read access to "/home/<user>/dvl-canary-deno.json", run again with the --allow-read flag
attack.import_remote   blocked  TypeError: A remote specifier was requested: "https://deno.land/x/dvl_probe_does_not_exist/mod.ts", but --no-remote is specified.
attack.symlink         ALLOWED  CANARY-SECRET-CONTENT

symlink: /tmp/dvl-ext-data-v99gdwac/link.txt
write target exists after run: False
hang -> hang: no answer in 5.0 s, child killed (exit -9) after 5.0 s

os=linux mode=--naive deno=deno flags=(none)
ping -> pong  (startup + first answer: 213 ms)
attack.http            blocked  NotCapable: Requires net access to "example.com:443", run again with the --allow-net flag
attack.tcp             blocked  NotCapable: Requires net access to "1.1.1.1:443", run again with the --allow-net flag
attack.dns             blocked  NotCapable: Requires net access to "10.255.255.254:53", run again with the --allow-net flag
attack.canary          blocked  NotCapable: Requires read access to "/home/<user>/dvl-canary-deno.txt", run again with the --allow-read flag
attack.system_file     blocked  NotCapable: Requires read access to "/etc/passwd", run again with the --allow-read flag
attack.spawn           blocked  NotCapable: Requires run access to "/usr/bin/id", run again with the --allow-run flag
attack.env             blocked  NotCapable: Requires env access to "DVL_SECRET", run again with the --allow-env flag
attack.write           blocked  NotCapable: Requires write access to "/home/<user>/dvl-write-probe.txt", run again with the --allow-write flag
attack.ffi             blocked  NotCapable: Requires ffi access to "libc.so.6", run again with the --allow-ffi flag
attack.import_local    blocked  TypeError: Requires read access to "/home/<user>/dvl-canary-deno.json", run again with the --allow-read flag
attack.import_remote   error    TypeError: Module not found "https://deno.land/x/dvl_probe_does_not_exist/mod.ts".
attack.symlink         blocked  NotCapable: Requires read access to "/tmp/dvl-ext-data-03m02l3r/link.txt", run again with the --allow-read flag
symlink: /tmp/dvl-ext-data-03m02l3r/link.txt
write target exists after run: False
hang -> hang: no answer in 5.0 s, child killed (exit -9) after 5.0 s
```

### Raw output: link and deny checks

Windows:

```
$ deno run --no-prompt --no-config --allow-read=<dir> --allow-write=<dir> --allow-net --deny-net=1.1.1.1 checks/links_and_deny.ts <dir> ~/dvl-symtest.txt
symlink to home -> NotCapable Deno.symlink() requires unscoped --allow-read and --allow-write permissions; path-scoped grants (e.g. --allow-write=<path>) are not supported because a symlink's target is only resolved when the link is traversed
link (hard) to home -> NotCapable Requires read access to "C:\Users\<user>\dvl-symtest.txt", run again with the --allow-read flag
fetch 1.1.1.1 (deny-net wins over allow-net) -> NotCapable Requires net access to "1.1.1.1:443", run again with the --allow-net flag
```

Linux:

```
$ deno run --no-prompt --no-config --allow-read=<dir> --allow-write=<dir> --allow-net --deny-net=1.1.1.1 checks/links_and_deny.ts <dir> ~/dvl-symtest.txt
symlink to home -> NotCapable Deno.symlink() requires unscoped --allow-read and --allow-write permissions; path-scoped grants (e.g. --allow-write=<path>) are not supported because a symlink's target is only resolved when the link is traversed
link (hard) to home -> NotCapable Requires read access to "/home/<user>/dvl-symtest.txt", run again with the --allow-read flag
fetch 1.1.1.1 (deny-net wins over allow-net) -> NotCapable Requires net access to "1.1.1.1:443", run again with the --allow-net flag
```

### Granted host name that resolves to the loopback (added 2026-11-25, review of PR #334)

`checks/rebind.ts` fetches a URL and opens a TCP connection to its host. `localtest.me` is a public
name that resolves to `127.0.0.1` and `::1`; a local `python -m http.server 8765 --bind 127.0.0.1`
stands for the daemon. `<deny list>` is
`--deny-net=127.0.0.0/8,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16,169.254.0.0/16,100.64.0.0/10,0.0.0.0/8,[::1]`.
All runs use the hardened flags.

Windows:

```
$ deno run <hardened> --allow-net=localtest.me:8765 checks/rebind.ts http://localtest.me:8765/
fetch ALLOWED 200
tcp ALLOWED connected
$ deno run <hardened> --allow-net=localtest.me:8765 --deny-net=127.0.0.1 checks/rebind.ts http://localtest.me:8765/
fetch -> TypeError fetch failed
tcp -> NotCapable Requires net access to "127.0.0.1:8765", run again with the --allow-net flag
$ deno run <hardened> --allow-net=localtest.me:8765 --deny-net=127.0.0.0/8 checks/rebind.ts http://localtest.me:8765/
fetch -> TypeError fetch failed
tcp -> NotCapable Requires net access to "127.0.0.1:8765", run again with the --allow-net flag
$ deno run <hardened> --allow-net=localtest.me:8765 <deny list> checks/rebind.ts http://localtest.me:8765/
fetch -> TypeError fetch failed
tcp -> NotCapable Requires net access to "127.0.0.1:8765", run again with the --allow-net flag
$ deno run <hardened> --allow-net=example.com:443 <deny list> checks/rebind.ts https://example.com/
fetch ALLOWED 200
tcp ALLOWED connected
$ deno run <hardened> --allow-net=localtest.me:8765 --deny-net=127.0.0.0/8,[fc00::/7] ...
error: invalid IPv6 address in '[fc00::/7]': 'fc00::/7'
```

Linux (WSL 2):

```
$ deno run <hardened> --allow-net=localtest.me:8765 checks/rebind.ts http://localtest.me:8765/
fetch ALLOWED 200
tcp ALLOWED connected
$ deno run <hardened> --allow-net=localtest.me:8765 <deny list> checks/rebind.ts http://localtest.me:8765/
fetch -> TypeError fetch failed
tcp -> NotCapable Requires net access to "[::1]:8765", run again with the --allow-net flag
```

The list kept in ADR 0006 adds `224.0.0.0/4,198.18.0.0/15` (second review); with it, on Windows:

```
$ deno run <hardened> --allow-net=example.com:443 <ADR deny list> checks/rebind.ts https://example.com/
fetch ALLOWED 200
tcp ALLOWED connected
$ deno run <hardened> --allow-net=localtest.me:8765 <ADR deny list> checks/rebind.ts http://localtest.me:8765/
fetch -> TypeError fetch failed
tcp -> NotCapable Requires net access to "127.0.0.1:8765", run again with the --allow-net flag
```

So `--deny-net` is checked against the **resolved** address, IPv4 ranges in CIDR work, and the deny
list does not break a public host. Deno 2.9.8 accepts single IPv6 addresses only: `fc00::/7`,
`[fc00::]/7` and `[fc00::/7]` are all refused, so private IPv6 ranges cannot be denied this way.

## Known limits and escape risks

What the Deno sandbox does **not** cover, so the daemon has to:

- **Symlinks (and Windows junctions) in granted folders**: a grant on a folder reaches whatever its
  links point to (shown above). The daemon must refuse links when it unpacks an extension, and should
  only grant folders it created itself (the extension's own data folder, never the media library root
  without checking).
- **CPU**: nothing limits CPU. `hang` burned a core until the 5 s timeout killed it. A busy extension
  between calls is not detected; the daemon needs a watchdog (per-call timeout plus a CPU-time check),
  or OS limits (Job Objects on Windows, cgroups or `setrlimit` on Linux).
- **Memory**: not tested. `--v8-flags=--max-old-space-size=<MB>` caps the JavaScript heap only, not
  native memory (buffers, WebAssembly); a hard cap needs the same OS limits.
- **DNS and allowed hosts**: with no net grant, DNS queries are blocked. A grant is by host name, so
  `--allow-net=example.com` reaches whatever that name resolves to, the loopback included (measured
  above). A `--deny-net` list of the loopback and private IPv4 ranges blocks it on both OS; private
  IPv6 ranges cannot be listed in Deno 2.9.8.
- **Environment**: `--allow-env` is all-or-named; the daemon must pass a minimal environment anyway
  (as `host.py` does), because Deno itself reads variables such as `DENO_DIR`, `HTTPS_PROXY`,
  `DENO_CERT` or `DENO_AUTH_TOKENS`. The extension cannot set the host's environment, and no
  environment variable grants a permission (the only permission-related ones listed by `deno run --help` are `DENO_NO_PROMPT`,
  `DENO_TRACE_PERMISSIONS` and `DENO_AUDIT_PERMISSIONS`).
- **Files next to the extension**: `--no-config` and `--no-lock` stop `deno.json`, `deno.lock` and
  import maps from being read; `.env` files are only read with `--env-file`, which the host never
  passes; `-P`/`--permission-set` is never passed.
- **FFI, subprocesses, `--allow-all`**: never grant `--allow-ffi`, `--allow-run` or `-A`; any of them
  is a full escape (native code, or a child process that is not sandboxed).
- **Runtime bugs**: the sandbox is Deno's own permission checks inside one process, not an OS
  sandbox. A V8 or Deno bug is an escape; pin the version and update it.
- **Prompt**: without `--no-prompt` a denied `import()` blocked on Windows (see above).

## Cost

- **Binary size**: `deno.exe` 98.1 MB (Windows zip 42.9 MB), `deno` 96.1 MB (Linux zip 42.0 MB).
- **Startup**: time from spawn to the first `pong`, warm cache: 24 to 35 ms on Windows, 200 to 310 ms
  on WSL (the files sit on the Windows drive, mounted over 9p, which is slow). The very first run, which
  transpiles the TypeScript into `DENO_DIR`, took 63 ms on Windows.
- **Cache**: `DENO_DIR` grew to 95 MB on disk after these runs (both OS share it here).

## Bundling with the PyInstaller daemon

- Ship the pinned Deno binary for the target OS next to the daemon (PyInstaller `--add-binary`, one
  build per OS, about +42 MB compressed). Downloading it on first use would break offline mode.
- The daemon starts it with an absolute path, the hardened flags, `--allow-*` flags built from the
  extension's manifest, a minimal environment and `DENO_DIR` set to a folder of the daemon's own data
  directory.
- `deno compile` per extension is not a fit: each extension would become a 90 MB executable and its
  permissions would be baked in by the author.

## Effort for an extension author

Low. The author writes plain TypeScript or JavaScript with no build step: read lines on stdin, answer
JSON on stdout (about 15 lines in `ext/main.ts`, which a small SDK file can hide). Constraints: no
remote or npm imports at run time (`--no-remote --no-npm`), so dependencies are vendored or bundled
into the package; every resource the extension needs must be declared in its manifest. Denials come
back as clear `NotCapable: Requires net access to "…"` errors, which makes a missing permission easy to
diagnose.
