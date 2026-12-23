# Package format and manifest

Part of the [extension developer guide](README.md). What an extension author ships, and how the
daemon checks it before anything is installed. The design behind it is
[ADR 0006](../adr/0006-extension-runtime-and-isolation.md).

## The package

An extension is one file with the suffix **`.dvlx`**: a zip archive with this layout.

```
hello.dvlx
├── manifest.json      required, at the root
├── main.ts            the entry file named by the manifest (any name, .ts or .js)
├── lib/...            any other TypeScript or JavaScript files: dependencies are bundled here
└── assets/            images only: PNG or JPEG
    └── icon.png
```

The extension runs under Deno with no network, no file access and no remote import unless its
permissions allow it (ADR 0006, section 2). Bundle every dependency in the package: `npm:` and
`https://` imports are refused at run time.

### Limits

| What | Limit |
|---|---|
| The `.dvlx` file | 10 MB |
| Entries (files and folders) | 500 |
| One file, uncompressed | 5 MB |
| All the files, uncompressed | 20 MB |
| Compression of a file of more than 1 MB | at most 100 times smaller than the file (else it looks like a zip bomb) |
| `manifest.json` | 64 KB, UTF-8 JSON |
| One image in `assets/` | 256 KB, PNG or JPEG |
| Compression of each file | deflate, or none: bzip2, LZMA and Zstandard are refused (the daemon could not bound what they decompress) |
| A path in the package | 128 characters |

Paths use `/` between folders. A package is refused when an entry is an absolute path, uses a
backslash or a drive letter, holds `..`, `.` or an empty part, is a link (Unix symlink, Windows
symlink or junction) or any other special file, or when two names differ only by their case.

Names that Windows would write somewhere else than they say are refused too, on every system, so a
package behaves the same everywhere: a character among `< > : " | ? *` (`lib/x.ts:hidden` would be a
hidden stream), a name ending with a dot or a space (`main.ts.` would overwrite `main.ts`), a device
name (`CON`, `PRN`, `AUX`, `NUL`, `CONIN$`, `CONOUT$`, `COM1` to `COM9`, `LPT1` to `LPT9`, with or
without an extension, even with spaces before it), a name holding a tilde followed by a digit (`MANIFE~1.JSO` is the short
name Windows gives `manifest.json`, and writing it would overwrite that file), an images folder not
written `assets/` in lower case (`Assets/` is the same folder on Windows), a file whose name is also
the folder of other entries, and a name holding a direction mark, a line separator, a tag character
or a character that shows nothing (`lib/\u202egnp.ts` shows as `lib/st.png`, and `lib/x.ts` followed
by a zero-width space looks like `lib/x.ts`).

## The manifest

`manifest.json` holds one JSON object. Every field below is required unless it says optional, and a
field the list does not know is refused (a misspelt `permision` is reported, never ignored). The
[JSON Schema](manifest.schema.json) of the manifest can be given to an editor for completion; the
daemon's own messages are clearer than the schema's.

| Field | Type and limits | Example |
|---|---|---|
| `id` | Lower-case reverse domain name, at least two parts, at most 64 characters: a domain the author controls, written backwards | `"org.dvl.weather"` |
| `name` | Text, 1 to 40 characters, no line break. Shown to the user | `"Weather"` |
| `version` | [Semantic version](https://semver.org/), with the digits `0` to `9` only | `"1.2.0"`, `"2.0.0-beta.1"` |
| `author` | Text, 1 to 64 characters | `"DVL team"` |
| `description` | Text, 1 to 280 characters; line breaks allowed | `"Shows the weather of a city."` |
| `type` | One of `source` (adds media), `metadata` (completes the library), `widget` (a home-screen item), `playback` (reacts to what plays). It does not limit the permissions ([ADR 0006, note of #458](../adr/0006-extension-runtime-and-isolation.md#note-of-2026-12-14-methods-and-permissions-of-the-api-458)) | `"widget"` |
| `permissions` | List of at most 16 permissions, each once (see below). May be empty | `["widget", "network:api.open-meteo.com"]` |
| `api_version` | Whole number: `1` | `1` |
| `entry` | Path of the file Deno runs: `.ts` or `.js`, not in `assets/` | `"main.ts"` |
| `settings` | Optional. List of at most 10 settings, each with its own `id` (see below) | |
| `icon` | Optional. Path of a PNG or JPEG file of `assets/` | `"assets/icon.png"` |

The texts the user reads before accepting the install (`name`, `author`, `description`, the labels
and values of the settings) must show something: a text made only of spaces, invisible marks or
letters that show as a blank (the Hangul fillers, the empty braille pattern) is refused. They must
not hold a control character, a direction mark (it reverses what follows: `Weather` then U+202E then
`gnp.exe` shows as `Weatherexe.png`), a line or paragraph separator, a tag character (U+E0000 to
U+E007F: they hide a text inside the one shown), or a lone surrogate. A joiner inside an emoji is
kept.

### Permissions

The user reads them, in plain language, before accepting the install (#142):
[the sentence of each one](../desktop/extensions.md#installing-an-extension). Ask only for what the
extension uses.

| Permission | What the extension may do |
|---|---|
| `network:<host>` | Call `https://<host>` (port 443 only), and give addresses of that host for videos and posters. One permission per host. Never the local network: `localhost`, IP addresses (also written in hexadecimal, such as `0x8.0x8.0x8.0x8`: a name must end with a label that starts with a letter), `.local` names and names without a dot are refused, and a name that resolves to a private address is blocked by the runtime (ADR 0006, section 2) |
| `storage` | Read and write files in its own data folder, and nowhere else |
| `library.read` | Read the library: movies and series (no method returns music yet) |
| `library.write` | Change the metadata of the library (a metadata provider) |
| `library.add` | Add videos to the library (a media source) |
| `playback.read` | Be told what plays: start, pause, resume, stop |
| `player.control` | Send playback commands: pause, resume, stop, seek, volume |
| `widget` | Show an item on the home screen ([ADR 0006, section 5](../adr/0006-extension-runtime-and-isolation.md#5-home-screen-widget-format-306)) |

### API version

`api_version` is the version of the protocol between the daemon and the extension (ADR 0006,
section 3). This DVL speaks version `1`. A package that asks for a higher version is refused with
"this extension needs a newer DVL"; update DVL, or ask the author for a version built for `1`.

### Settings

A setting is a value the user types or picks in the interface, given back to the extension. There is
no secret setting: an `id` made of words such as `password`, `token`, `key` or `secret` is refused
(ADR 0006, section 5).

| Field | Meaning |
|---|---|
| `type` | `text`, `number` or `choice` |
| `id` | A lower-case letter, then up to 31 lower-case letters, digits or `_`. Unique in the manifest |
| `label` | Text shown next to the field, 1 to 40 characters |
| `default` | Optional. `text`: up to 200 characters (empty by default), no control character. `number`: a number (0 by default), between `min` and `max`. `choice`: the `value` of one choice (the first choice by default) |
| `min`, `max` | `number` only, optional. Like `default`, a finite number: `Infinity` and `NaN` are refused |
| `choices` | `choice` only: 2 to 20 objects `{"value", "label"}`, `value` of 1 to 32 characters and unique |

## How the package is checked

The daemon reads the package without extracting it and lists **every** problem it finds, one per
line, as `<where>: <what>`. `<where>` is a manifest field (`permissions[1]`, `settings[0].id`), a file
of the package in quotes, or `package` for the archive as a whole. Checks on names, links and sizes
come first: when one fails, nothing is decompressed and only those problems are listed.

| Message (examples) | How to fix it |
|---|---|
| `package: is not a zip archive, or it is damaged` | Build the package again with a zip tool |
| `package: is 23068672 bytes once uncompressed, the limit is 20971520` | Remove what the extension does not use; see [Limits](#limits) |
| `"../evil.ts": goes outside the package (..)` | Zip the extension folder itself, with relative paths |
| `"lib\\evil.ts": uses a backslash: package paths separate folders with /` (the name is quoted as in JSON, so the backslash shows twice) | Use a zip tool that writes `/` |
| `"link.ts": is a link or a special file: a package holds plain files and folders only` | Replace the link by the file itself |
| `"data.bin": is compressed more than 100 times: refused as a possible zip bomb` | Do not ship large blank or repeated data |
| `"data.bin": uses an unsupported compression: use deflate (or no compression)` | Build the package with the default zip method (deflate) |
| `"main.ts.": ends a name with a dot or a space, which Windows removes` | Rename the file |
| `"LONGNA~1.TS": looks like a Windows short name (NAME~1), which can stand for another file of the package` | Rename the file without `~` followed by a digit |
| `settings[0].max: must be a finite number` | Write a number: `Infinity` and `1e999` are refused |
| `"lib/data.ts": cannot be read: the file is damaged or encrypted` | Build the package again, without a password |
| `manifest.json: is missing: it must be at the root of the package` | Zip the content of the folder, not the folder |
| `manifest.json: is not valid JSON: Expecting ',' delimiter at line 4, column 3` | Fix the JSON at that place |
| `name: is required` | Add the field |
| `permision: is not a known field (check its spelling)` | Fix the spelling, or remove the field |
| `version: must be a semantic version such as 1.0.0 or 2.1.0-beta.1` | Write three numbers, for example `1.0.0` |
| `permissions[1]: "network:192.168.1.2": an IP address is not allowed, use a host name` | Use the public host name of the service |
| `permissions[0]: "camera": unknown permission, use one of: ...` | Use a permission of the table above |
| `api_version: this extension needs a newer DVL: it asks for API version 2, this one has 1` | Update DVL, or use a version of the extension made for `1` |
| `entry: "src/main.ts" is not a file of the package` | Fix the path, or add the file |
| `settings[0].id: a secret setting (password, token, key) is not supported yet: ...` | Remove the setting |
| `"assets/logo.png": is not a PNG image: its content does not match its name` | Export the image as PNG, or rename a JPEG to `.jpg` |
| `"assets/logo.svg": assets/ holds PNG and JPEG images only` | Convert the image to PNG |

The validation is `validate_package()` of `daemon/mediad/extensions/package.py`, and the manifest
models are in `manifest.py` of the same folder. Its tests (`daemon/tests/test_extension_package.py`)
build every malicious package listed here in a temporary folder. Installing, accepting the
permissions and running the extension are in [the lifecycle](../daemon/extension-runtime.md#lifecycle).

## Complete example

The manifest of a weather widget (#153). The tests check that this example passes the validator.

```json
{
  "id": "org.dvl.weather",
  "name": "Weather",
  "version": "1.0.0",
  "author": "DVL team",
  "description": "Shows the weather of a city on the home screen.\nData by Open-Meteo.",
  "type": "widget",
  "permissions": ["widget", "network:api.open-meteo.com"],
  "api_version": 1,
  "entry": "main.ts",
  "icon": "assets/icon.png",
  "settings": [
    {"type": "text", "id": "city", "label": "City", "default": "Lyon"},
    {
      "type": "choice",
      "id": "units",
      "label": "Units",
      "choices": [
        {"value": "celsius", "label": "Celsius"},
        {"value": "fahrenheit", "label": "Fahrenheit"}
      ]
    },
    {"type": "number", "id": "refresh_minutes", "label": "Refresh every (minutes)", "default": 15, "min": 1, "max": 60}
  ]
}
```
