# Extension developer guide

## Purpose

How to write, package and install an extension for the media center. **Start with the
[tutorial](tutorial.md)**; the other pages are the reference: the manifest, the permissions
it declares, the JSON-RPC calls it can make to the daemon and its lifecycle (see `CLAUDE.md`,
Architecture). The extensions themselves live in the
[`extensions/`](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/extensions/README.md)
folder of the repository, not here.

## Pages

| Page | What is in it |
|---|---|
| [tutorial.md](tutorial.md) | From an empty folder to a card on the home screen, step by step: the tools, the manifest, packing and installing, a setting, what plays, the log, saved files |
| [package-format.md](package-format.md) | The `.dvlx` package, its limits, every manifest field, the validation errors and how to fix them, a complete example |
| [permissions.md](permissions.md) | What each permission allows, the sentence the user reads, what happens without it, what no extension gets |
| [api-reference.md](api-reference.md) | The SDK, every method and message with its parameters, permission and errors, and the error codes |
| [lifecycle.md](lifecycle.md) | When an extension starts and stops, what is kept, its limits, what follows a failure, how to find the cause, good habits |

## Example

[`extensions/examples/watched-today`](https://github.com/Zarrock77/EPIKODI-DVL/tree/dev/extensions/examples/watched-today)
is the result of the tutorial: a home-screen card with the time watched today, that uses the playback
events, a setting and its own file, without the network.

## Making the package

From `daemon/`, one command on Windows and Linux makes the `.dvlx` file of a folder, next to it or in
`--target`:

```
uv run python scripts/pack_extension.py ../extensions/examples/watched-today --target ~/Downloads
```

It takes every file of the folder but the hidden ones (`.git`, `.vscode`) and other `.dvlx` files, adds
the SDK (`dvl.ts`) at the root when the folder has none, then checks the package as the daemon does
([how](package-format.md#how-the-package-is-checked)). When something is wrong, it prints every problem
and writes nothing. It stops before reading anything when the folder has no `manifest.json`. A link to a
file of the folder is packed as that file; any other link, or a Windows junction, is refused with its
name: it would put files of the disk into the package, or leave some out. Copy the files instead.

## Tests

From `daemon/`, once Deno is installed (`uv run python scripts/install_deno.py`):

```
uv run pytest tests/test_extension_examples.py tests/test_extension_guide.py tests/test_pack_extension.py
```

- `test_extension_examples.py`: the example under Deno, with a clock that the test moves (a pause, the
  limit, a stop, midnight); the files of each step of the tutorial, read from its page; the last ones are
  those of the example.
- `test_extension_guide.py`: every permission of the manifest is on [its page](permissions.md), the values of
  [lifecycle.md](lifecycle.md#limits) are those of the code, and its last example, under Deno, with a site
  that answers, then no longer does. The desktop tests check the sentences of both pages.
- `test_pack_extension.py`: what goes into the package, where it is written, a wrong extension, a folder
  without `manifest.json`, a link to a file of the folder (packed), and one to a folder, to a file outside
  or to nothing (refused).

## Design

The [JSON Schema of the manifest](manifest.schema.json) is generated from the daemon's models
(`uv run python scripts/export_manifest_schema.py` from `daemon/`). The design is decided in
[ADR 0006](../adr/0006-extension-runtime-and-isolation.md) (Deno runtime, permissions, JSON-RPC
protocol, widget format). How the daemon runs an extension, and the JSON-RPC protocol, are in the
[extension runtime page](../daemon/extension-runtime.md); an extension speaks it through the helper
[`extensions/sdk/dvl.ts`](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/extensions/sdk/dvl.ts).
