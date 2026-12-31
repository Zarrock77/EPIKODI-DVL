# extensions

The extensions delivered with the media center, and the examples of the developer guide.

- `examples/watched-today/`: a home-screen card with the time watched today, built step by step in the
  [tutorial](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/docs/extensions/tutorial.md) (#141).
- `sdk/dvl.ts`: it speaks the protocol for an extension.

From `daemon/`, `uv run python scripts/pack_extension.py <folder>` makes the `.dvlx` file of an extension
and adds the SDK.

No delivered extension yet. The design is decided in
[ADR 0006](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/docs/adr/0006-extension-runtime-and-isolation.md)
(an extension is a Deno process with the permissions it declares); the package format is described in the
[developer guide](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/docs/extensions/package-format.md)
(#135), and the runtime in the
[extension runtime page](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/docs/daemon/extension-runtime.md)
(#137). The isolation prototypes behind the ADR are in
[`prototypes/extension-isolation/`](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/prototypes/extension-isolation/deno/README.md).
