# API reference

Part of the [extension developer guide](README.md). Every method an extension can call, every message
the daemon sends it, the limits and the errors, as the daemon implements them today. The package and
the permissions are in [package-format.md](package-format.md); how the daemon runs the process is in
the [extension runtime page](../daemon/extension-runtime.md). The methods and permissions of the
[note of 2026-12-14 of ADR 0006](../adr/0006-extension-runtime-and-isolation.md#note-of-2026-12-14-methods-and-permissions-of-the-api-458)
are a **proposal the group has not validated yet**: they may still change.

The TypeScript examples are run by the daemon's tests
([`tests/extensions/reference/main.ts`](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/daemon/tests/extensions/reference/main.ts)).

## Start and stop

The daemon starts an extension when it is installed, when the user starts it, and when the daemon
starts again while it was running. It sends `initialize` first, and `shutdown` to stop it. A process
that breaks is started again; at the third failure within 5 minutes it stays `failed` until the user
starts it ([failures](../daemon/extension-runtime.md#failures)).

## The SDK

[`extensions/sdk/dvl.ts`](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/extensions/sdk/dvl.ts)
speaks the protocol. [The command that makes the package](README.md#making-the-package) adds it at the
root; an entry file in another folder needs its own copy next to it.

```ts
import { call, context, on, serve } from "./dvl.ts";
```

| Name | What it does |
|---|---|
| `on(method, handler)` | Answers a message of the daemon. `handler(params)` returns the result, or a promise of it; nothing becomes `null`. A second `on` for the same method replaces the first |
| `call(method, params)` | Calls a method of the daemon. Resolves to its result, rejects with an `Error` holding `code`, `message` and sometimes `data` ([errors](#errors)) |
| `serve()` | Reads the daemon's messages until stdin closes. Call it once, after the `on` calls, as the last line |
| `context` | What `initialize` gave: `protocol`, `permissions` and `settings` |

The entry file ends with:

```ts
await serve();
```

- Answers are read by `serve()`: use `call` inside a handler. An `await call(...)` at the top level,
  before `serve()`, never gets its answer and the extension does not start.
- A handler that throws answers `-32603` with the message of the exception. For a message that expects
  no answer (the playback events), the exception is silently dropped: catch and log it yourself.
- A method with no handler answers `-32601`.
- `console.log` goes to stderr, hence to the daemon log. Never write to stdout.

## Calls of the extension

| Method | Parameters | Result | Permission |
|---|---|---|---|
| [`dvl.version`](#dvlversion) | none | `{protocol}` | none |
| [`library.search`](#librarysearch) | `{query, kind?, limit?, offset?}` | `{items: [{kind, id, title, year}], total}` | `library.read` |
| [`library.get`](#libraryget) | `{kind, id}` | the details of one movie or series | `library.read` |
| [`player.pause`, `player.resume`, `player.stop`](#playerpause-playerresume-playerstop) | none | `{status: "sent"}` | `player.control` |
| [`player.seek`](#playerseek) | `{position_ms}` or `{delta_ms}` | `{status: "sent"}` | `player.control` |
| [`player.volume`](#playervolume) | `{level}`, `{delta}` or `{muted}` | `{status: "sent"}` | `player.control` |

The daemon checks, in this order: the [rate limit](#limits), the method, the permission, then the
parameters. So any call can fail with `-32002`, `-32601`, `-32001`, `-32600` or `-32603`
([errors](#errors)); each method below only names what is specific to it. Unknown parameters are
ignored.

### dvl.version

No parameters. `protocol` is the text `"1"`.

```ts
async function protocolVersion() {
  const { protocol } = (await call("dvl.version")) as { protocol: string };
  return protocol;
}
```

### library.search

| Parameter | Value |
|---|---|
| `query` | Required, 1 to 100 characters: a part of a title, any case |
| `kind` | `movie` or `series`; both without it |
| `limit` | 1 to 50, 20 by default |
| `offset` | 0 or more, 0 by default |

`items` are ordered by title, `year` may be `null`, and `total` counts every match, not only the page.
Only movies and series whose file is present are found (no music). While a child profile is active, the
ones above its age rating and the ones without a rating are not found, nor counted. Errors: `-32602`.

```ts
async function findSeries() {
  const { items, total } = (await call("library.search", { query: "office", kind: "series", limit: 10 })) as {
    items: { kind: "movie" | "series"; id: number; title: string; year: number | null }[];
    total: number;
  };
  return { titles: items.map((item) => item.title), total };
}
```

### library.get

`kind` (`movie` or `series`) and `id` (a whole number, as `library.search` gives it), both required.
The result is `{kind, id, title, year, overview, age_rating, rating, genres, cast: [{name, character}],
attribution}`, plus `runtime_ms` for a movie, or `seasons: [{number, episode_count}]` for a series.
Values the library does not know are `null`, and lists are empty. **Show `attribution` next to the
metadata when it is not null**: the data source asks for it.

Errors: `-32602`; `-32003` with `data.code` `not_found` for an unknown item, a missing file or an item
the active child profile may not see.

```ts
async function describeFirst() {
  const { items } = (await call("library.search", { query: "alien" })) as {
    items: { kind: "movie" | "series"; id: number }[];
  };
  if (items.length === 0) return null;
  const { title, year, genres, attribution } = (await call("library.get", {
    kind: items[0].kind,
    id: items[0].id,
  })) as { title: string; year: number | null; genres: string[]; attribution: string | null };
  return { title, year, genres, attribution };
}
```

No result of the library holds a file path, a stream address, a resume point or a watched mark.

### player.pause, player.resume, player.stop

No parameters. `sent` means the command was given to the TV, not that it was applied; it is sent even
when nothing plays. Errors: `-32003` with `data.code` `player_not_connected`.

```ts
async function pauseResumeStop() {
  await call("player.pause");
  await call("player.resume");
  await call("player.stop");
}
```

### player.seek

Exactly one of `position_ms` (0 or more) and `delta_ms` (from the last position the TV reported). The
target is kept within the media. Errors: `-32602`; `-32003` with `data.code` `player_not_connected` or
`nothing_playing`.

```ts
async function goBack() {
  await call("player.seek", { delta_ms: -30_000 }); // or { position_ms: 60_000 }
}
```

### player.volume

Exactly one of `level` (0 to 100), `delta` (-100 to 100) and `muted` (`true` or `false`). A `level` or
a `delta` unmutes. Errors: `-32602`; `-32003` with `data.code` `player_not_connected` or
`volume_unknown` (the TV has not reported its volume yet).

```ts
async function quieter() {
  await call("player.volume", { delta: -10 }); // or { level: 30 }, or { muted: true }
}
```

No method plays an item (#163), and an extension never gives the player an address (#219).

## Calls of the daemon

The daemon waits for the answer. Too slow, and the process is killed ([limits](#limits)).

| Method | Parameters | Result | Asked to |
|---|---|---|---|
| [`initialize`](#initialize) | `{protocol, permissions, settings}` | `{}` | every extension, first |
| [`shutdown`](#shutdown) | none | `{}` | every extension |
| [`source.list`](#sourcelist) | `{cursor}` | `{videos, next_cursor}` | type `source` with `library.add` |
| [`metadata.search`](#metadatasearch) | `{kind, title, year, language}` | `{candidates, attribution?}` | type `metadata` with `library.write` |
| [`widget.render`](#widgetrender) | `{settings}` | `{refresh_seconds, blocks}` | holders of `widget` |
| [`widget.action`](#widgetaction) | `{id, settings}` | `{}` | holders of `widget` |

### initialize

The SDK answers it and fills `context`: **do not register your own `initialize` handler**, it would
replace that one and leave `context` empty. `settings` holds the value of every setting of the
manifest: what the user chose, or its default (of a `choice` without one, its first choice). A `number`
is always sent as a number, a `text` and a `choice` as a text. `context.settings` follows the changes
([`settings.changed`](#messages-without-an-answer)).

Errors: if it answers an error, or nothing within 15 s ([Limits](#limits)), the extension does not start:
an install is refused and leaves nothing, a later start leaves it `failed`.

```ts
function greeting() {
  const allowed = context.permissions.includes("library.read");
  return { protocol: context.protocol, allowed, text: String(context.settings.greeting) };
}
```

### shutdown

The SDK answers it, then exits. Register a handler only to save something first: you have 2 s, then the
process is killed. An error changes nothing, the process is stopped anyway. This one needs `storage`.

```ts
on("shutdown", async () => {
  await Deno.writeTextFile("last-stop.txt", new Date().toISOString());
  return {};
});
```

### source.list

Asked page by page to list the videos of the extension: when it starts, as long as no listing has
succeeded, then each time its source is indexed again. `cursor` is `null` for the first page, then the `next_cursor` of the previous
one; `next_cursor` is `null` on the last page. Both fields of the answer are required.

```ts
on("source.list", ({ cursor }) => {
  const start = Number(cursor ?? 0);
  const next = start + 100; // at most 100 videos in a page
  return {
    videos: CATALOGUE.slice(start, next),
    next_cursor: next < CATALOGUE.length ? String(next) : null,
  };
});
```

| Video field | Value |
|---|---|
| `id` | Required, at most 128 characters, the same from one listing to the next. A repeated `id` is dropped: the first valid video wins |
| `title` | Required, at most 200 characters |
| `url` | Required, an address the extension may reach (below) |
| `license` | Required, at most 100 characters |
| `author` | Required, at most 200 characters |
| `year` | 1870 to 2100 |
| `duration_ms` | More than 0 |
| `synopsis` | At most 2000 characters, line breaks allowed |
| `age_rating` | 0, 10, 12, 16 or 18; without it a child profile does not see the video |
| `rating` | 0 to 10 |
| `poster` | An address, as `url` |

`url` and `poster` are `https` addresses of at most 2000 ASCII characters, on a host the extension holds
as `network:<host>`, port 443, without login, space or backslash. Texts follow the rules of the
[manifest](package-format.md#the-manifest) (no control or invisible characters). Unknown fields are
refused.

Errors: an invalid video is skipped, logged with the names of its wrong fields, and the others are
kept. An error answer, an extension that is not running, or an answer that is not a page makes the
whole run `failed`: nothing is added or removed. What the library does with the videos is in
[indexing.md](../daemon/indexing.md#videos-of-an-extension).

### metadata.search

Asked for a film or a series of the library that TMDB does not know, one title at a time: while a
source is indexed, and for the titles the extension missed when it starts (all the unknown ones after
an install). `kind` is `movie` or `series`, `title` and `year` come from the file name (`year` may be
`null`), and `language` is the one the user reads, for example `fr-FR`.

```ts
on("metadata.search", ({ kind, title }) => {
  const found = kind === "movie" ? CATALOGUE.filter((film) => film.title === title) : [];
  return {
    candidates: found.map(({ title, year }) => ({ title, year, overview: `${title}, a film of ${year}.` })),
    attribution: "Film data from Example Films.",
  };
});
```

`candidates` holds at most 10 candidates, the best one first, and is empty for a title you do not
know. `attribution` is the notice your data source asks for (at most 200 characters), shown on the
page of the film or the series, not yet under a list of posters; without it, the daemon names your
extension.

| Candidate field | Value |
|---|---|
| `title` | Required, at most 200 characters. It says what the candidate is: the library keeps the title of the file name |
| `year` | 1870 to 2100. **Give it**: when the file name has a year, a candidate without one is not taken |
| `overview` | At most 2000 characters, line breaks allowed |
| `age_rating` | 0, 10, 12, 16 or 18; without it a child profile does not see the item |
| `rating` | 0 to 10 |
| `genres` | At most 10, of at most 50 characters |
| `cast` | At most 20 `{name, character}` in billing order, of at most 200 characters each; `character` may be left out |
| `poster` | An address, with the rules of [`source.list`](#sourcelist) |

The daemon takes the first candidate of the year of the file, else of the year before or after, never
another one; the first candidate when the file name has no year. The next extension is asked when
there is none ([enrichment.md](../daemon/enrichment.md#metadata-extensions)). Texts follow the rules of
the [manifest](package-format.md#the-manifest). Unknown fields are refused.

Errors: an invalid candidate is skipped, logged with the names of its wrong fields, and the others are
kept. An answer that is not a list of candidates is not used. After an error answer, the title is asked
again the next time the extension starts.

### widget.render

Asked for the card of the extension on the home screen: once it runs, then every `refresh_seconds`
(60 to 86 400, a day), at once when its settings change, and after one of its actions. `settings` holds every
value, as in `initialize`. The answer is data: the TV draws it with its own components, colours and
focus.

```ts
on("widget.render", ({ settings }) => {
  const { greeting } = settings as { greeting: string };
  return {
    refresh_seconds: 900,
    blocks: [
      { type: "text", style: "title", text: CITIES[city] },
      { type: "text", style: "body", text: greeting },
      { type: "icon", name: "sun", label: "Sunny" },
      { type: "value", label: "Temperature", value: "14", unit: "°C" },
      { type: "action", id: "next-city", label: "Next city" },
    ],
  };
});
```

`blocks` holds 1 to 6 blocks, drawn in order:

| Block | Fields |
|---|---|
| `text` | `style`: `title` or `body`; `text`: at most 80 characters |
| `icon` | `name`: one of the [widget icons](../design/ui-spec.md#5-icons) (`sun`, `rain`, `info`...); `label`: at most 40 characters, read instead of the icon |
| `image` | `path`: a PNG or JPEG of the `assets/` folder of the package, such as `assets/sky.png`; `label`: at most 40 characters |
| `value` | `label`: at most 40 characters; `value`: at most 16; `unit`: at most 8, optional |
| `action` | `id`: 1 to 32 lower-case letters, digits, `-` or `_`, each once in a card; `label`: at most 40 characters |

Texts follow the rules of the [manifest](package-format.md#the-manifest). The whole answer is at most
16 KB, and unknown fields are refused.

Errors: **one broken rule refuses the whole answer**, logged with the reason. An error answer, or a
refused one, keeps the last valid card on the TV, marked as out of date, and the card is asked again
after its `refresh_seconds`; without a valid card the TV shows nothing for the extension, and it is
asked again after 60 s. How the daemon keeps the cards is in [widgets.md](../daemon/widgets.md).

### widget.action

The user chose an `action` block of the card. `id` is its `id`, `settings` every value. The result is
not read; the daemon then asks `widget.render` again, so the card shows what the action changed. Answer
quickly: the TV waits for both calls before it shows the new card.

```ts
on("widget.action", ({ id }) => {
  if (id === "next-city") city = (city + 1) % CITIES.length;
  return {};
});
```

An error answer, or none, makes the route of the action answer `502` `source_unreachable`, and the
card is not asked again.

## Messages without an answer

The handler's result is dropped, and an exception in it is ignored.

### Playback events

Sent to the running extensions that hold `playback.read`.

| Method | Parameters |
|---|---|
| `playback.started` | `{media_id, title, kind, duration_ms}`: `media_id` may be `null`, `duration_ms` 0 while unknown |
| `playback.paused` | `{position_ms}` |
| `playback.resumed` | `{position_ms}` |
| `playback.stopped` | `{reason, position_ms}`: `reason` is `stopped`, `ended` or `error` |

```ts
on("playback.started", ({ title, kind, duration_ms }) => console.log("started", title, kind, duration_ms));
on("playback.paused", ({ position_ms }) => console.log("paused at", position_ms));
on("playback.resumed", ({ position_ms }) => console.log("resumed at", position_ms));
on("playback.stopped", ({ reason, position_ms }) => console.log("stopped:", reason, position_ms));
```

The position every second, the tracks, the volume and the player errors are not sent. An extension that
starts while something plays receives `playback.started`, then `playback.paused` if it is paused.

### settings.changed

Sent to a running extension when the user changes at least one of its settings, with no permission
needed. `{settings}` holds every value, not only the changed one. The SDK has already put them in
`context.settings` when your handler runs: register one only to act on the change at once.

```ts
on("settings.changed", () => console.log("greeting is now", context.settings.greeting));
```

A stopped extension is not told: it gets the new values in `initialize` at its next start.

## Limits

| What | Limit | Beyond it |
|---|---|---|
| Answer to a call of the daemon | 5 s (`initialize` 15 s, `shutdown` 2 s) | The process is killed: a failure |
| Calls of the extension | 20 within one second | The call answers `-32002` |
| One message (one line) | 1 MiB | The process is killed: a failure |
| Messages sent, the answers to the daemon excepted | 1000 a second | The process is killed: a failure |
| JavaScript heap | 128 MB | Deno stops the process: a failure |
| Memory of the process | 256 MB | The process is killed: a failure |
| CPU | 50 % of one core, on average over 30 s | The process is killed: a failure |
| Failures | 3 within 5 minutes | The extension is not started again: it stays `failed` until the user starts it ([failures](../daemon/extension-runtime.md#failures)) |
| `source.list` | 100 videos a page, 200 pages | The run is `failed` |
| `source.list` | 10 000 videos | The next ones are not read |
| `next_cursor` | 1000 characters | The run is `failed` |
| `metadata.search` | 10 candidates | The answer is not used |

The other bounds that kill a process (stdout that is not JSON, input not read) and the stderr limits are
in the [runtime page](../daemon/extension-runtime.md#protocol).

## Errors

| Code | Meaning | `data` | What to do |
|---|---|---|---|
| `-32001` | Permission denied | `{permission}` | Declare it in the manifest, then remove and install the extension again |
| `-32002` | Rate limited | | Wait a second, and group or space the calls |
| `-32003` | Refused in the present state | `{code}`: `not_found`, `player_not_connected`, `nothing_playing`, `volume_unknown` | Not a bug: skip the action, or try again when the state changes |
| `-32601` | Method not found | | Check the name against this page |
| `-32602` | Wrong parameters; the message says why | | Fix the parameters |
| `-32600` | `params` is not an object | | Send an object, or nothing |
| `-32603` | The daemon method failed (logged by the daemon), or your handler threw | | Read the daemon log; do not retry in a loop |

```ts
async function pauseIfPossible() {
  try {
    await call("player.pause");
    return "paused";
  } catch (e) {
    const { code, data } = e as { code: number; data?: { code?: string; permission?: string } };
    if (code === -32001) return `missing permission ${data?.permission}`;
    if (code === -32003) return `not now: ${data?.code}`;
    throw e;
  }
}
```
