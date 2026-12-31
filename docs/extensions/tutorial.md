# Tutorial: write your first extension

Part of the [extension developer guide](README.md). You start from an empty folder and end with a card
on the home screen of the TV: how long it has played videos today, and how much is left before your
limit.

An extension is a folder with two files: `manifest.json` says what it is and what it asks for, and a
program in TypeScript does the work. You do not need to know how DVL is made. Each step adds one idea
and ends with what you must see.

The result is the example
[`extensions/examples/watched-today`](https://github.com/Zarrock77/EPIKODI-DVL/tree/dev/extensions/examples/watched-today).
The tests of the daemon run the code of this page.

## 1. The tools

You need [Git](https://git-scm.com/), [uv](https://docs.astral.sh/uv/) and
[Flutter](https://docs.flutter.dev/get-started/install) (the versions are in
[Getting started](../getting-started.md#what-you-need)), and a text editor. Close DVL if it is open.

The commands are the same in PowerShell on Windows and in a terminal on Linux, unless the page says
otherwise. In an empty folder:

```
git clone -b dev https://github.com/Zarrock77/EPIKODI-DVL.git
mkdir watched-today
cd EPIKODI-DVL/daemon
uv sync
uv run python scripts/install_deno.py
```

`watched-today` is your extension. `-b dev` takes the version in progress: the command that packs an
extension is not in a release yet. The last command downloads Deno, the program that runs the
extensions.

Then use **three terminals**, all in `EPIKODI-DVL/daemon`.

1. **The daemon**, the background program of DVL. It writes what the extensions do:

    ```powershell
    uv run python -m mediad
    ```

    It writes a line `MEDIAD_LOCAL_TOKEN=...`: a random token, new at each start. Whoever has it controls
    DVL, so keep it to yourself. Copy what follows the `=`: below, `<token>` stands for it.

2. **The TV app**, with that token. It uses the daemon that already runs:

    ```powershell
    $env:MEDIAD_LOCAL_TOKEN = "<token>"   # Linux: export MEDIAD_LOCAL_TOKEN="<token>"
    cd ../apps/desktop
    flutter run -d windows                # Linux: flutter run -d linux
    ```

3. **Your commands**, for the next steps. They need the token too, and your Downloads folder, where
   the TV app looks for extensions:

    ```powershell
    $token = "<token>"                    # Linux: token="<token>"
    $downloads = "$HOME/Downloads"        # Linux: downloads="$(xdg-user-dir DOWNLOAD)"
    ```

    On Windows, if you moved your Downloads folder, write its place instead. On Linux, `xdg-user-dir`
    gives it in the language of your desktop, for instance `~/Téléchargements`.

**You must see** the daemon write `Uvicorn running on http://127.0.0.1:8000`, then the TV app open. Its
« Extensions » section says « No extension installed ».

## 2. A manifest and a card

Create these two files in `watched-today`.

```json title="manifest.json"
{
  "id": "org.dvl.example.watched-today",
  "name": "Watched today",
  "version": "1.0.0",
  "author": "DVL team",
  "description": "Shows on the home screen how long this TV has played videos today, and how much is left before your limit.",
  "type": "widget",
  "permissions": ["widget"],
  "api_version": 1,
  "entry": "main.ts"
}
```

- `id` names the extension everywhere. For your own extensions, write a domain you control backwards.
- `permissions` is all the extension may do. This one may show a card, and nothing else.
- `entry` is the file to run. Every field is in [package-format.md](package-format.md#the-manifest).

```ts title="main.ts"
import { on, serve } from "./dvl.ts";

on("widget.render", () => ({
  refresh_seconds: 60,
  blocks: [
    { type: "text", style: "title", text: "Watched today" },
    { type: "value", label: "Total", value: "0 min" },
  ],
}));

await serve();
```

- `on` answers a message of the daemon. With `widget.render`, it asks for the card.
- The card is data, not a page: the TV draws the [blocks](api-reference.md#widgetrender) with its own
  fonts, colours and focus. It asks again after `refresh_seconds`, 60 at least.
- `serve` reads the messages. It is always the last line.
- `dvl.ts` is the SDK of DVL. You do not have it yet: the next command adds it to the package.

Pack the extension into one `.dvlx` file, in your Downloads folder:

```
uv run python scripts/pack_extension.py ../../watched-today --target "$downloads"
```

**You must see** `org.dvl.example.watched-today 1.0.0 is packed in` and the path of
`watched-today.dvlx`. The command checks the extension as the daemon does. Write `permision` instead of
`permissions` in the manifest and pack again: it says what is wrong, and writes no file.

```
permissions: is required
permision: is not a known field (check its spelling)
```

## 3. Install it

On the TV: « Extensions », then « Install an extension », then `watched-today.dvlx`. A dialog says what
the extension will be able to do: « Show a card on the home screen ». Choose « Accept and install ».

**You must see** « Watched today » in the list, with « Running ». The home screen has a new card after
« Recently added »: « Watched today », « Total », « 0 min ».

The daemon knows the card too. In your terminal:

```
curl.exe -H "Authorization: Bearer $token" http://127.0.0.1:8000/widgets
```

On Linux, the command is `curl`, here and below.

### After each change

An installed extension does not change when you edit your files: remove it, then install the new
package. These three commands do it faster than the TV. Run them again after each step:

```
uv run python scripts/pack_extension.py ../../watched-today --target "$downloads"
curl.exe -X DELETE -H "Authorization: Bearer $token" http://127.0.0.1:8000/extensions/org.dvl.example.watched-today
curl.exe -H "Authorization: Bearer $token" -F "package=@$downloads/watched-today.dvlx" -F permissions=widget http://127.0.0.1:8000/extensions
```

The last one sends the permissions that you accept, one `-F permissions=` for each. It must name exactly
those of the manifest, or the daemon answers `permissions_not_accepted`.

**You must see** an answer that holds `"state":"running"`, and the same card on the TV.

## 4. A setting

The user will choose a limit per day. Add it to the manifest; the TV makes the screen by itself.

```json title="manifest.json"
{
  "id": "org.dvl.example.watched-today",
  "name": "Watched today",
  "version": "1.0.0",
  "author": "DVL team",
  "description": "Shows on the home screen how long this TV has played videos today, and how much is left before your limit.",
  "type": "widget",
  "permissions": ["widget"],
  "api_version": 1,
  "entry": "main.ts",
  "settings": [
    {"type": "number", "id": "limit", "label": "Limit per day (minutes)", "default": 120, "min": 10, "max": 1440}
  ]
}
```

`context.settings` holds the value of each setting, always up to date.

```ts title="main.ts"
import { context, on, serve } from "./dvl.ts";

/** 78 is « 1 h 18 min ». */
function duration(minutes: number): string {
  const hours = Math.floor(minutes / 60);
  return hours ? `${hours} h ${minutes % 60} min` : `${minutes} min`;
}

on("widget.render", () => {
  const minutes = 0;
  const left = Math.round(Number(context.settings.limit)) - minutes;
  return {
    refresh_seconds: 60,
    blocks: [
      { type: "text", style: "title", text: "Watched today" },
      { type: "value", label: "Total", value: duration(minutes) },
      { type: "text", style: "body", text: left > 0 ? `${duration(left)} left` : "You reached your limit" },
    ],
  };
});

await serve();
```

Pack and install it again ([the three commands](#after-each-change)).

**You must see** « 2 h 0 min left » on the card. On the TV, open « Extensions », then « Watched today »,
and set « Limit per day (minutes) » to 90. Back on the home screen, the card says « 1 h 30 min left ».

## 5. What plays

Now the extension counts. The daemon tells it when a video starts, pauses, resumes and stops, if the
manifest asks for `playback.read`.

```json title="manifest.json"
{
  "id": "org.dvl.example.watched-today",
  "name": "Watched today",
  "version": "1.0.0",
  "author": "DVL team",
  "description": "Shows on the home screen how long this TV has played videos today, and how much is left before your limit.",
  "type": "widget",
  "permissions": ["widget", "playback.read"],
  "api_version": 1,
  "entry": "main.ts",
  "settings": [
    {"type": "number", "id": "limit", "label": "Limit per day (minutes)", "default": 120, "min": 10, "max": 1440}
  ]
}
```

```ts title="main.ts"
import { context, on, serve } from "./dvl.ts";

let watched = 0; // the time played, in milliseconds
let since: number | null = null; // when the video that plays was started or resumed

/** Adds the time played since the last count. */
function count() {
  if (since !== null) {
    const now = Date.now();
    watched += now - since;
    since = now;
  }
}

function play() {
  count();
  since = Date.now();
}

function pause() {
  count();
  since = null;
}

on("playback.started", play);
on("playback.resumed", play);
on("playback.paused", pause);
on("playback.stopped", pause);

/** 78 is « 1 h 18 min ». */
function duration(minutes: number): string {
  const hours = Math.floor(minutes / 60);
  return hours ? `${hours} h ${minutes % 60} min` : `${minutes} min`;
}

on("widget.render", () => {
  count();
  const minutes = Math.floor(watched / 60_000);
  const left = Math.round(Number(context.settings.limit)) - minutes;
  return {
    refresh_seconds: 60,
    blocks: [
      { type: "text", style: "title", text: "Watched today" },
      { type: "value", label: "Total", value: duration(minutes) },
      { type: "text", style: "body", text: left > 0 ? `${duration(left)} left` : "You reached your limit" },
    ],
  };
});

await serve();
```

There are now two permissions to accept: add `-F permissions=playback.read` to the last command.

**You must see**, after a video played for two minutes, « 2 min » and « 1 h 58 min left » on the card, one
minute later at most. While the video is paused, the total does not grow. No video in the library yet?
[Getting started](../getting-started.md#path-1-the-desktop-app-alone-5-minutes) installs free ones.

## 6. The log

What your extension writes goes to the terminal of the daemon. Add a line at the start of `count`:

```ts
console.log("counted so far:", watched, "ms");
```

**You must see**, once the extension is installed again, and then every minute:

```
INFO    mediad.extensions: extension org.dvl.example.watched-today: 'counted so far: 0 ms'
```

Your mistakes are there too. Try them:

| In `main.ts` | What the terminal of the daemon says | On the TV |
|---|---|---|
| `style: "big"` instead of `style: "title"` | `widget not updated: blocks.0.text.style: ...` | No card |
| `throw new Error("oops")` at the start of the `widget.render` handler | `widget not updated: ... oops` | No card |
| `Deno.exit(1)` at the start of the `widget.render` handler | `stopped: it exited with code 1`, three times | « Watched today was stopped because it crashed. The rest of DVL still works. » |

An extension that already has a card keeps the last good one, marked « Not up to date ». The
[limits](lifecycle.md#limits), and how to [find the cause](lifecycle.md#find-the-cause) of a failure, have
their own page. Take the mistakes and the `console.log` out before the next step.

## 7. Keep the total

Stop the daemon and start it again: the total is back to 0. With `storage`, the extension has a folder
for its own files, and nothing else on the computer. This is the finished extension.

```json title="manifest.json"
{
  "id": "org.dvl.example.watched-today",
  "name": "Watched today",
  "version": "1.0.0",
  "author": "DVL team",
  "description": "Shows on the home screen how long this TV has played videos today, and how much is left before your limit.",
  "type": "widget",
  "permissions": ["widget", "playback.read", "storage"],
  "api_version": 1,
  "entry": "main.ts",
  "settings": [
    {"type": "number", "id": "limit", "label": "Limit per day (minutes)", "default": 120, "min": 10, "max": 1440}
  ]
}
```

```ts title="main.ts"
import { context, on, serve } from "./dvl.ts";

const FILE = "watched.json"; // in the data folder of the extension
let day = midnight(); // the day that is counted, as the time it started
let watched = 0; // the time played that day, in milliseconds
let since: number | null = null; // when the video that plays was started or resumed

try {
  ({ day, watched } = JSON.parse(Deno.readTextFileSync(FILE)));
} catch {
  // The first start: there is no file yet.
}

function midnight(): number {
  return new Date().setHours(0, 0, 0, 0);
}

/** Adds the time played since the last count. Each day starts from zero. */
function count() {
  const today = midnight();
  if (day !== today) [day, watched] = [today, 0];
  if (since !== null) {
    const now = Date.now();
    watched += now - Math.max(since, today);
    since = now;
  }
  Deno.writeTextFileSync(FILE, JSON.stringify({ day, watched }));
}

function play() {
  count();
  since = Date.now();
}

function pause() {
  count();
  since = null;
}

on("playback.started", play);
on("playback.resumed", play);
on("playback.paused", pause);
on("playback.stopped", pause);
on("shutdown", count);

/** 78 is « 1 h 18 min ». */
function duration(minutes: number): string {
  const hours = Math.floor(minutes / 60);
  return hours ? `${hours} h ${minutes % 60} min` : `${minutes} min`;
}

on("widget.render", () => {
  count();
  const minutes = Math.floor(watched / 60_000);
  const left = Math.round(Number(context.settings.limit)) - minutes;
  return {
    refresh_seconds: 60,
    blocks: [
      { type: "text", style: "title", text: "Watched today" },
      { type: "value", label: "Total", value: duration(minutes) },
      { type: "text", style: "body", text: left > 0 ? `${duration(left)} left` : "You reached your limit" },
    ],
  };
});

await serve();
```

- The program starts in its folder, so `watched.json` needs no path.
- The day is saved with the total. When it changes, the count starts from zero, also in the middle of a
  film.
- `shutdown` is the last message before the extension is stopped: the time not saved yet is counted.

Add `-F permissions=storage` to the last command as well.

**You must see** the total stay when you stop the daemon with Ctrl+C and start it again. Removing the
extension deletes its files, so each new installation starts from zero.

## What next

- Change `id`, `name` and `author`, and make it yours. Add an `action` block that starts the count again
  ([`widget.action`](api-reference.md#widgetaction)).
- Ask a site for data: the permission `network:<host>` and `fetch`
  ([permissions](permissions.md#networkhost)).
- Search the library, control what plays, add videos or complete their information: every method is in
  the [API reference](api-reference.md).
- For completion in your editor, copy
  [`dvl.ts`](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/extensions/sdk/dvl.ts) next to `main.ts`:
  the package then holds your copy.
