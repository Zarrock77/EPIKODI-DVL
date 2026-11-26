# extensions

The extensions delivered with the media center, and the examples of the developer guide.

Empty for now. The design is decided in
[ADR 0006](https://github.com/comelemasnedechermont/EPIKODI-DVL/blob/dev/docs/adr/0006-extension-runtime-and-isolation.md)
(an extension is a Deno process with the permissions it declares); it is built in #135 (package
format) and #137 (isolated runtime). The isolation prototypes behind the ADR are in
[`prototypes/extension-isolation/`](https://github.com/comelemasnedechermont/EPIKODI-DVL/blob/dev/prototypes/extension-isolation/deno/README.md).
