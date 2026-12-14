# Extension developer guide

## Purpose

How to write, package and install an extension for the media center: its manifest, the permissions
it declares, the JSON-RPC calls it can make to the daemon and its lifecycle (see `CLAUDE.md`,
Architecture). The extensions themselves live in the
[`extensions/`](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/extensions/README.md)
folder of the repository, not here.

## Pages

| Page | What is in it |
|---|---|
| [package-format.md](package-format.md) | The `.dvlx` package, its limits, every manifest field, the permissions, the validation errors and how to fix them, a complete example |
| [api-reference.md](api-reference.md) | The SDK, every method and message with its parameters, permission and errors, the limits and the error codes |

The [JSON Schema of the manifest](manifest.schema.json) is generated from the daemon's models
(`uv run python scripts/export_manifest_schema.py` from `daemon/`). The design is decided in
[ADR 0006](../adr/0006-extension-runtime-and-isolation.md) (Deno runtime, permissions, JSON-RPC
protocol, widget format). How the daemon runs an extension, and the JSON-RPC protocol, are in the
[extension runtime page](../daemon/extension-runtime.md); an extension speaks it through the helper
[`extensions/sdk/dvl.ts`](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/extensions/sdk/dvl.ts).
