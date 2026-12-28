# Permissions

Part of the [extension developer guide](README.md). What an extension may ask for, what the user reads
before accepting it, and what no extension gets.

An extension can do only what the `permissions` of its [manifest](package-format.md#the-manifest) ask
for. The user reads the list on the TV, then accepts all of it or does not install the extension: a
running extension always holds everything it asked for.

## The permissions

The dialog of the installation shows one sentence per permission, under « It will be able to ». Those you
do not ask for are under « It will not be able to ».

| Permission | The sentence the user reads | Checked by | Without it |
|---|---|---|---|
| [`network:<host>`](#networkhost) | Connect to `<host>` on the internet | Deno | `fetch` throws `NotCapable` |
| [`storage`](#storage) | Keep its own files on this computer | Deno | Reading or writing a file throws `NotCapable`; `localStorage` and `caches` throw too |
| [`library.read`](#libraryread) | See the films and series of your library | The daemon | The call answers `-32001` |
| [`library.write`](#librarywrite) | Change the information of your films and series | The daemon | `metadata.search` is never asked |
| [`library.add`](#libraryadd) | Add videos to your library | The daemon | `source.list` is never asked |
| [`playback.read`](#playbackread) | Know what you play, and when | The daemon | The playback events are not sent |
| [`player.control`](#playercontrol) | Pause, resume, stop and move within what plays, and change its volume | The daemon | The call answers `-32001` |
| [`widget`](#widget) | Show a card on the home screen | The daemon | `widget.render` is never asked: no card |

- **`NotCapable`** is an exception of Deno. Its message ends with « run again with the `--allow-net` flag »,
  or another one: you cannot give that flag, add the permission to the manifest instead.
- **`-32001`** is an [error of `call`](api-reference.md#errors); its `data.permission` names the missing
  one.
- **« Never asked » and « not sent »** give no error at all: a handler that is never called often means a
  missing permission.

### network:&lt;host&gt;

Call `https://<host>`, and give addresses of that host for videos and posters.

```ts
// With the permission network:api.example.org
const answer = await fetch("https://api.example.org/weather?city=Lyon");
```

- One permission per host, written in full: `network:example.org` does not open `api.example.org`. A site
  that redirects to another host needs both.
- HTTPS on port 443 only.
- Never the local network. The package is refused for `localhost`, an IP address (also in hexadecimal,
  such as `0x8.0x8.0x8.0x8`: a name must end with a label that starts with a letter), a `.local` name or
  a name without a dot. A name that leads to a private address is blocked when the extension calls it.

### storage

Read and write files in the data folder of the extension, and nowhere else. The program starts in that
folder, so a name is enough. The folder is [deleted with the extension](lifecycle.md#states).

```ts
await Deno.writeTextFile("last.json", JSON.stringify(last));
```

`localStorage` and `caches` need this permission too. Without it, both throw, with an error that does not
name the permission: `Not a directory` or « file already exists » for `localStorage`, « Failed to create
cache storage directory » for `caches`. With it, their data is kept, and deleted with the extension. Prefer a
file: Deno keeps their data outside the data folder, and `localStorage` is empty again when the folder of DVL
is moved ([how](../daemon/extension-runtime.md#launching-deno)).

### library.read

Search the movies and series, and read their details, with
[`library.search`](api-reference.md#librarysearch) and [`library.get`](api-reference.md#libraryget). No
method returns music yet. What the active child profile may not see is not found.

```ts
const { items } = await call("library.search", { query: "alien" });
```

### library.write

For an extension of type `metadata`: give the details of the films and series that TMDB does not know.
The extension changes nothing by itself. The daemon asks it for a title, checks the answer and saves it.

```ts
on("metadata.search", ({ title, year }) => ({ candidates: find(title, year) }));
```

With another `type`, this permission does nothing. The format is in
[`metadata.search`](api-reference.md#metadatasearch).

### library.add

For an extension of type `source`: add videos to the library, each on a host that the extension holds as
`network:<host>`. With another `type`, this permission does nothing. The format is in
[`source.list`](api-reference.md#sourcelist).

```ts
on("source.list", () => ({ videos: CATALOGUE, next_cursor: null }));
```

### playback.read

Be told when a video starts, pauses, resumes and stops, with its title
([playback events](api-reference.md#playback-events)).

```ts
on("playback.started", ({ title, duration_ms }) => { /* ... */ });
```

### player.control

Pause, resume, stop, seek and change the volume. It does not tell what plays, and
[no method](api-reference.md#playervolume) starts a video.

```ts
await call("player.pause");
```

### widget

Show one card on the home screen, whatever the `type` of the extension. The TV draws it from the
[blocks](api-reference.md#widgetrender) that the extension gives.

```ts
on("widget.render", () => ({
  refresh_seconds: 900,
  blocks: [{ type: "text", style: "title", text: "Hello" }],
}));
```

## Ask for as few as possible

The user accepts everything or nothing: one line that worries them, and the extension is not installed.
Each permission is also what a mistake in your code, or a site that sends you wrong data, can touch.

These need no permission:

- the settings: DVL keeps them and gives them in `context.settings`;
- the images of the package on a card;
- the log.

And `playback.started` already gives the title of what plays: `library.read` is only for more details.

## What no permission gives

- **The files of the user**, those of the other extensions, and the files of your own package. An image of
  the package is shown by its path, and data can be a `.ts` or `.json` file that you `import`.
- **Starting a program** or loading a native library.
- **Environment variables.**
- **This computer and the local network**: the network share, the router, the other devices. Nor waiting
  for a connection. IPv6 has [a known limit](../daemon/extension-runtime.md#known-limits).
- **Code from the internet**: `https://` and `npm:` imports are refused. Put every file in the package.
- **From DVL**: a token, the path of a file, the address or the login of a share, the name of a profile,
  where the user stopped in a film, or what they marked as watched.

The dialog of the installation says it too: « No extension can read your files, start programs or reach
the other devices of the house. »

## Try without a permission

To know whether the extension needs a permission, take it away and look.

1. Remove it from `permissions` in the manifest.
2. Pack and install again with [the three commands of the tutorial](tutorial.md#after-each-change),
   without its `-F permissions=`.
3. Use the extension, and read [the log](lifecycle.md#find-the-cause).

The extension of the tutorial without `storage` shows no card, and the log says why:

```
WARNING mediad.extensions: extension org.dvl.example.watched-today: widget not updated: org.dvl.example.watched-today did not answer widget.render: -32603: Requires write access to "watched.json", run again with the --allow-write flag
```

Nothing is different? Leave the permission out.
