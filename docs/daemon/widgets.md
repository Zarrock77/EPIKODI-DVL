# Daemon: home-screen widgets of the extensions

Part of the [daemon documentation](README.md).

An extension that holds the `widget` permission gives a card for the home screen: **data**, never
markup or script (ADR 0006, section 5). The daemon asks for it, checks it, keeps it and gives it to the
clients; the desktop app draws it with its own components (#467, in the
[widget slot](../desktop/home-screen.md#the-widget-slot)). The format, for authors, is in the
[API reference](../extensions/api-reference.md#widgetrender).

## Files

| File | Role |
|---|---|
| `mediad/extensions/widgets.py` | The format (`Widget` and its blocks), `check`, `asset`, the closed list of icons (`ICONS`), and `WidgetBoard`: the cards and their refresh |
| `mediad/extensions/manager.py` | Starts and stops the refresh with the extension, asks `widget.render` with the settings, runs `widget.action`, lists the cards (`widget_list`) and finds an image (`asset`) |
| `mediad/api/extensions.py` | `GET /widgets`, `POST /widgets/{extension_id}/actions/{action_id}`, `GET /extensions/{extension_id}/assets/{name}` |
| `tests/test_extension_widgets.py` | The tests, below |

## When the card is asked

- **Who**: only a running extension that holds `widget`. Its `type` does not matter (ADR 0006, note of
  #458). An extension without the permission is never asked, and has no card.
- **When**: once it runs (install, start, daemon start), then every `refresh_seconds` of its last valid
  answer; again at once when its settings change (`PATCH /extensions/{id}/settings`), and after one of
  its actions. A refresh asked while a call is under way gives one more call after it.
- **With what**: `widget.render` gets `{"settings": {...}}`, every value as `initialize` gives them
  ([Settings](extension-runtime.md#settings)).
- **The calls are the protocol's**: 5 s for an answer, else the process is killed and started again, or
  left `failed` ([failures](extension-runtime.md#failures)). During a restart the card stays, stale; it
  goes once the extension is `failed`.

Each extension has its own task (`WidgetBoard`): a slow or broken widget never delays another one.

## What is checked

Against a closed format; **one broken rule refuses the whole answer**, logged with the first reason
(`extension org.dvl.weather: widget not updated: blocks.2.icon.name: is not a widget icon...`):

- the answer is at most 16 KB, as compact JSON in UTF-8;
- `refresh_seconds`, a whole number from 60 to 86 400 (a day); `blocks`, 1 to 6, nothing else;
- each block is one of `text` (`style` `title` or `body`, `text` ≤ 80), `icon` (`name` from the
  [widget icons](../design/ui-spec.md#5-icons), `label` ≤ 40), `image` (`path` of a PNG or JPEG of the
  `assets/` folder of the package, `label` ≤ 40), `value` (`label` ≤ 40, `value` ≤ 16, optional
  `unit` ≤ 8) or `action` (`id`, `label` ≤ 40), with no other field;
- texts have the rules of the manifest texts: no control character, direction mark or hidden
  character, and something visible;
- an action `id` is 1 to 32 lower-case letters, digits, `-` or `_`, starting with a letter or a digit,
  each once in a card: it comes back in the address of its route;
- an image must be a file of the package, inside `assets/`; the images were checked at install (PNG or
  JPEG signature, 256 KB at most).

## What is kept

- A valid answer replaces the card. `widget.changed` is published on [`/ws/events`](events.md) when a
  card appears, changes or comes back from stale; the same card again changes nothing but its time.
- A call that fails (an error answer, a refused answer, no answer from an extension that runs) keeps
  the last valid card, marked `stale`, and the card is asked again after its `refresh_seconds`. Without
  a valid card there is nothing to show: the extension is asked again after 60 s.
- When the extension stops (stop, failure, removal, daemon stop) its card goes, with `widget.changed`.
- The cards are in memory only: after a daemon restart they come back with the first answers.

## API

| Method | Path | Answer |
|---|---|---|
| GET | `/widgets` | `{"items": [...]}`: per card, `extension_id`, `name` (of the extension), `blocks`, `updated_at` (the last valid answer) and `stale`, in the order of `GET /extensions`. A block gives the fields of its `type` and `null` for the others; an image gives `url`, the path of its route, instead of its package path. Any token. |
| POST | `/widgets/{extension_id}/actions/{action_id}` | Calls `widget.action` with `{"id", "settings"}`, then asks for the card again, and answers once that call is over: `GET /widgets` read next shows what the action changed. Local token only. `204`; `404` `not_found` for an unknown extension, or an action its card does not show; `502` `source_unreachable` when the extension answers an error or nothing. |
| GET | `/extensions/{extension_id}/assets/{name}` | An image of the `assets/` folder of the package (`image/png` or `image/jpeg`, with `X-Content-Type-Options: nosniff`), and no other file. Any token. `404` for anything else: a path that leaves the folder, a file that is not an image, an unknown extension. |

The routes are also in [api.md](api.md).

## Running the tests

```
cd daemon
uv run pytest tests/test_extension_widgets.py tests/test_extension_reference.py
```

- `test_extension_widgets.py`: the weather example of ADR 0006 and every kind of block at its limits;
  one refusal per rule; image paths that leave the folder; the 16 KB bound; the refresh on a fake clock
  (`FakeClock`: every `refresh_seconds`, stale and back, a refresh during a call, nothing after a stop);
  then, with the fake child (`tests/fake_extension.py` answers the `card.json` of its data folder): the
  settings sent, a change of them, an extension without the permission, a broken widget next to a
  good one, an action, a stop and a removal; the routes, their tokens and the images.
- `test_extension_reference.py`: the widget of the [API reference](../extensions/api-reference.md), under
  Deno, its action and a change of its settings.

## Known limits

- The desktop app does not draw the cards yet (#467); no delivered extension has a widget yet (#153).
- The phone gets the cards (`GET /widgets` takes any token) but cannot run an action: the route takes
  the local token.
- The format allows cards taller than the slot of the home screen; the lines that do not fit are left
  out of the picture there ([home-screen.md](../desktop/home-screen.md#the-widget-slot)).
- A card is shown to every profile, a child one included: it is never an item of the library, so
  parental control does not filter it ([profiles.md](profiles.md#what-a-child-profile-sees)). A
  widget is only what its extension writes, and the person who installs an extension chooses it.
