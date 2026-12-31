# Lifecycle, limits and errors

Part of the [extension developer guide](README.md). When DVL starts and stops an extension, what it may
use, and how to find why it failed. How the daemon does it is in the
[extension runtime page](../daemon/extension-runtime.md).

## States

| State | On the TV | What it means | What is kept |
|---|---|---|---|
| `installed` | Not started | Its files are copied, its first start is under way | The package, the accepted permissions |
| `running` | Running | Its program runs, or is being started again after a failure | The same, its settings and its data folder |
| `stopped` | Stopped | The user stopped it. It has no card | The same |
| `failed` | Stopped because it crashed ([or another reason](#after-a-failure)) | It failed too often, or did not start. It has no card | The same, and the reason |
| `removed` | Not in the list any more | The user removed it | Nothing of the above |

- **It starts** when it is installed, when the user starts it, and with DVL if it was running before.
- **It stops** when the user stops or removes it, and with DVL. It receives
  [`shutdown`](api-reference.md#shutdown) and has 2 s.
- **Each start is a new program**: the variables are lost. What must survive goes in a file of the data
  folder, with the permission [`storage`](permissions.md#storage).
- **The data folder** is `extension-data/<id>/`, next to the database of the daemon: by default
  `~/.mediad/extension-data/<id>/`.
- **A new version** is installed after the old one is removed, so its files and settings start from zero.
- **In the library**, the videos of a `source` extension stay while it is stopped, and go when it is
  removed. The details given by a `metadata` extension stay, even after that.

The TV has no button to start, stop or remove an extension yet. With the token of
[the tutorial](tutorial.md#1-the-tools):

```
curl.exe -X POST -H "Authorization: Bearer $token" http://127.0.0.1:8000/extensions/org.dvl.example.watched-today/start
```

## Limits

They are the same on Windows and Linux.

| What | Limit | Above it |
|---|---|---|
| Time to answer the daemon | 5 s; 15 s for `initialize` | Stopped: `no_answer` |
| Time to answer `shutdown`, then end | 2 s | Stopped at once, which is not a failure |
| Messages that wait for the extension to read them | 32, or one for 5 s | Stopped: `no_answer` |
| Calls to the daemon | 20 a second | The call answers `-32002`, the extension goes on |
| Messages to the daemon, its answers excepted | 1000 a second | Stopped: `invalid_messages` |
| Size of one message | 1 MiB | Stopped: `invalid_messages` |
| JavaScript memory | 128 MB | Stopped: `too_much_memory` |
| Memory of the process | 256 MB, measured every 2 s | Stopped: `too_much_memory` |
| CPU | 50 % of one core, on average over 30 s | Stopped: `too_much_cpu` |
| Lines in the log | 20 a second | The other lines of that second are dropped, and the log says how many |
| Length of a line in the log | 500 characters | The end is cut |

A normal extension is far below:
[the measures](../daemon/extension-runtime.md#memory-and-cpu). The limits of one method, such as the
videos in a page, are in the [API reference](api-reference.md#limits).

## After a failure

« Stopped » in the table above is a failure, as is a program that ends by itself.

1. **The first and the second one**: the daemon starts the extension again at once. The TV says nothing;
   the card stays, marked « Not up to date » until the extension answers again.
2. **The third one within 5 minutes**: the extension is `failed`. The TV says « Weather was stopped
   because it crashed. The rest of DVL still works. » It stays stopped until the user starts it.

A start that fails counts too. But an installation whose start fails is refused and leaves nothing, and a
start by the user that fails is not tried again.

| Reason | The TV says « was stopped because… » | What to look for |
|---|---|---|
| `cannot_start` | it could not start | A syntax error, an import of a file outside the package, a file of the extension deleted from the disk |
| `crashed` | it crashed | An exception outside a handler, a promise that fails without an `await`, an `await call(...)` before `serve()`, `Deno.exit` |
| `no_answer` | it did not answer | A site that does not answer, a loop without `await` |
| `invalid_messages` | it sent messages DVL cannot use | Something written to stdout, a very long answer, calls in a loop |
| `too_much_memory` | it used too much memory | A list that only grows, a large file read at once |
| `too_much_cpu` | it slowed this computer down | A loop or a timer that never rests |

## Errors

An error is not a failure: the extension goes on running.

| What goes wrong | What the extension gets | What the user sees |
|---|---|---|
| A call to the daemon is refused | `call` rejects, with a [code](api-reference.md#errors) | Nothing, unless you say it |
| A permission is missing | [An exception, an error or nothing](permissions.md#the-permissions) | Nothing, unless you say it |
| The handler of `widget.render` throws, or its card breaks a rule | Nothing: the log says why | The last good card, marked « Not up to date »; no card if there was none |
| The handler of `widget.action` throws | Nothing | The card says « Next city did not work: », then the message of the exception |
| The handler of `source.list` throws | Nothing: the log says why | The library keeps the videos it had |
| The handler of `metadata.search` throws | Nothing: the log says why | The film has no details; it is asked again at the next start |
| The handler of a playback event or `settings.changed` throws | Nothing, **not even in the log**: catch and log it yourself | Nothing |

## Find the cause

**1. Read the log.** What the extension writes with `console.log`, and why it was stopped, go to the
terminal of the daemon: the first one of [the tutorial](tutorial.md#1-the-tools). When the TV app starts the
daemon itself, they go to the terminal that the app was started from. No file is written
([logging](../daemon/configuration.md#logging)).

```
INFO    mediad.extensions: extension org.dvl.weather: 'asking for Lyon'
WARNING mediad.extensions: extension org.dvl.weather stopped: it exited with code 1
WARNING mediad.extensions: extension org.dvl.weather is started again (failure 1 of 3)
```

**2. Ask for the last failure.** The daemon keeps it, also once the extension runs again: `failure` holds
the reason, a detail for you and the time.

```
curl.exe -H "Authorization: Bearer $token" http://127.0.0.1:8000/extensions
```

**3. Run the extension by hand**, without DVL, to see the whole error. Copy
[`dvl.ts`](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/extensions/sdk/dvl.ts) next to `main.ts`, and
from that folder:

```
../EPIKODI-DVL/daemon/bin/deno run --no-prompt --allow-read=. --allow-write=. main.ts
```

`--allow-read=. --allow-write=.` stands for `storage`; write `--allow-net=<host>:443` for a
`network:<host>`, and nothing for the others. Then play the daemon: type one message per line, and the
answers are written below. Ctrl+C ends it.

```
{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocol":"1","permissions":["widget"],"settings":{"limit":120}}}
{"jsonrpc":"2.0","id":2,"method":"widget.render","params":{"settings":{"limit":120}}}
```

When the extension calls the daemon, its call is written too: answer it with its `id`, for example
`{"jsonrpc":"2.0","id":1,"result":{"items":[],"total":0}}`.

## Good habits

- **Give each call to the internet a time limit**, below the 5 s of the daemon. A site that is slow for a
  few minutes would otherwise stop your extension.
- **Keep the last good result**, and say how old it is: an old temperature is better than no card.
- **Save when something changes**, not only in `shutdown`: a failure or a power cut does not send it.
- **Let the program rest**: between two messages, a normal extension does nothing.

This card does the first two. The tests of the daemon run it.

```ts title="main.ts"
import { on, serve } from "./dvl.ts";

const FORECAST = "https://api.open-meteo.com/v1/forecast?latitude=45.76&longitude=4.84&current=temperature_2m";
let last: { celsius: number; at: Date } | null = null; // the last good result

async function refresh() {
  try {
    const answer = await fetch(FORECAST, { signal: AbortSignal.timeout(3000) }); // 3 s
    if (!answer.ok) throw new Error(`the site answered ${answer.status}`);
    const { current } = await answer.json();
    last = { celsius: Math.round(current.temperature_2m), at: new Date() };
  } catch (e) {
    console.error("weather not refreshed:", String(e));
  }
}

on("widget.render", async () => {
  await refresh();
  if (!last) throw new Error("no weather yet"); // no card: the daemon asks again after 60 s
  return {
    refresh_seconds: 900,
    blocks: [
      { type: "text", style: "title", text: "Weather in Lyon" },
      { type: "value", label: "Temperature", value: String(last.celsius), unit: "°C" },
      { type: "text", style: "body", text: `At ${last.at.toTimeString().slice(0, 5)}` },
    ],
  };
});

await serve();
```
