# extensions

The extensions delivered with the media center, and the examples of the developer guide.

No delivered extension yet. The design is decided in
[ADR 0006](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/docs/adr/0006-extension-runtime-and-isolation.md)
(an extension is a Deno process with the permissions it declares); the package format is described in the
[developer guide](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/docs/extensions/package-format.md)
(#135), and the runtime in the
[extension runtime page](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/docs/daemon/extension-runtime.md)
(#137). `sdk/dvl.ts` speaks the protocol for an extension: copy it into the package. The isolation prototypes behind the ADR are in
[`prototypes/extension-isolation/`](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/prototypes/extension-isolation/deno/README.md).
