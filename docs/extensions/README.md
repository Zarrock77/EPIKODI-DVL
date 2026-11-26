# Extension developer guide

## Purpose

How to write, package and install an extension for the media center: its manifest, the permissions
it declares, the JSON-RPC calls it can make to the daemon and its lifecycle (see `CLAUDE.md`,
Architecture). The extensions themselves live in the
[`extensions/`](https://github.com/comelemasnedechermont/EPIKODI-DVL/blob/dev/extensions/README.md)
folder of the repository, not here.

## Pages

None yet. The design is decided in [ADR 0006](../adr/0006-extension-runtime-and-isolation.md)
(Deno runtime, permissions, JSON-RPC protocol, widget format); the pages come with the stories that
build it: #135 (package format) and #137 (isolated runtime).
