"""Home-screen widgets of the extensions (ADR 0006 section 5, story #466).

An extension that holds `widget` answers `widget.render` with a card made of blocks: data, never markup
or script. `check` validates an answer against that closed format; `WidgetBoard` asks every running
holder for its card, again every `refresh_seconds` and when its settings change, and keeps the last valid
one, marked stale when a later call fails. docs/daemon/widgets.md explains it.
"""

import asyncio
import json
import logging
from collections.abc import Awaitable, Callable
from dataclasses import dataclass, replace
from datetime import UTC, datetime
from pathlib import Path
from typing import Annotated, Any, Literal

from pydantic import AfterValidator, BaseModel, ConfigDict, Field, ValidationError, model_validator
from pydantic_core import PydanticCustomError

from .manifest import image_path, shown_text

log = logging.getLogger("mediad.extensions")

PERMISSION = "widget"
# The widget icons of docs/design/ui-spec.md, section 5: a closed list, each drawn by the clients.
ICONS = frozenset({
    "sun", "sun-cloud", "cloud", "rain", "storm", "snow", "fog", "wind", "moon", "thermometer",
    "info", "alert", "check", "star", "clock", "calendar", "film", "series", "music", "podcast", "news",
})  # fmt: skip
MAX_BLOCKS = 6
MAX_BYTES = 16 * 1024  # of one answer, as compact JSON in UTF-8
MIN_REFRESH = 60  # seconds; also the wait before asking again an extension that never gave a valid card
MAX_REFRESH = 24 * 3600  # a larger delay would never refresh the card, and a huge one does not fit a float
# An action id comes back in the address of POST /widgets/{extension_id}/actions/{action_id}.
ACTION_ID = r"^[a-z0-9][a-z0-9_-]{0,31}$"


def _fail(message: str) -> PydanticCustomError:
    return PydanticCustomError("widget", message)


def _icon(name: str) -> str:
    if name not in ICONS:
        raise _fail("is not a widget icon: see the list of docs/design/ui-spec.md, section 5")
    return name


Label = Annotated[str, shown_text(40)]  # what the screen reader says for the block


class _Strict(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)


class TextBlock(_Strict):
    type: Literal["text"]
    style: Literal["title", "body"]
    text: Annotated[str, shown_text(80)]


class IconBlock(_Strict):
    type: Literal["icon"]
    name: Annotated[str, AfterValidator(_icon)]
    label: Label


class ImageBlock(_Strict):
    type: Literal["image"]
    path: Annotated[str, AfterValidator(image_path)]  # assets/sky.png, checked at install (PNG or JPEG)
    label: Label


class ValueBlock(_Strict):
    type: Literal["value"]
    label: Label
    value: Annotated[str, shown_text(16)]
    unit: Annotated[str, shown_text(8)] | None = None


class ActionBlock(_Strict):
    type: Literal["action"]
    id: Annotated[str, Field(pattern=ACTION_ID)]
    label: Label


Block = Annotated[TextBlock | IconBlock | ImageBlock | ValueBlock | ActionBlock, Field(discriminator="type")]


class Widget(_Strict):
    """An answer to `widget.render`."""

    refresh_seconds: Annotated[int, Field(ge=MIN_REFRESH, le=MAX_REFRESH)]
    blocks: Annotated[list[Block], Field(min_length=1, max_length=MAX_BLOCKS)]

    @model_validator(mode="after")
    def _actions_once(self) -> "Widget":
        if len(set(self.actions)) != len(self.actions):
            raise _fail("two actions have the same id")
        return self

    @property
    def actions(self) -> list[str]:
        return [b.id for b in self.blocks if isinstance(b, ActionBlock)]


class WidgetRefused(Exception):
    """No card from this call: an answer outside the format, an error answer, or no answer; logged."""


def check(result: Any, code: Path) -> Widget:
    """The card in `result`, an answer to `widget.render` of the extension whose files are in `code`; one
    broken rule refuses it whole (WidgetRefused says which)."""
    # surrogatepass: a lone surrogate is counted here and refused by the text checks.
    size = len(json.dumps(result, ensure_ascii=False, separators=(",", ":")).encode(errors="surrogatepass"))
    if size > MAX_BYTES:
        raise WidgetRefused(f"the answer is {size} bytes, a widget is at most {MAX_BYTES}")
    try:
        widget = Widget.model_validate(result)
    except ValidationError as exc:
        first = exc.errors()[0]
        where = ".".join(str(part) for part in first["loc"])
        raise WidgetRefused(f"{where}: {first['msg']}" if where else first["msg"]) from None
    for index, block in enumerate(widget.blocks):
        if isinstance(block, ImageBlock) and asset(code, block.path) is None:
            raise WidgetRefused(f"blocks.{index}.path: {block.path} is not an image of the package")
    return widget


def asset(code: Path, path: str) -> Path | None:
    """The file of the image `path` (assets/...) of the extension whose files are in `code`, or None when
    `path` names no image of its assets/ folder."""
    try:
        image_path(path)
    except ValueError:
        return None
    folder = (code / "assets").resolve()
    file = (code / path).resolve()
    return file if file.is_relative_to(folder) and file.is_file() else None


@dataclass(frozen=True)
class Card:
    widget: Widget
    updated_at: datetime  # of the last valid answer
    stale: bool = False  # a later call failed: this is the last valid answer


class WidgetBoard:
    """The cards of the running extensions that hold `widget`, each kept up to date by a task of its own.

    `render` asks an extension for its card (WidgetRefused when there is none); `publish` sends
    `widget.changed` when a card appears, changes, turns stale or goes; `sleep` is the clock of the
    refresh, replaced by the tests.
    """

    def __init__(
        self,
        render: Callable[[str], Awaitable[Widget]],
        publish: Callable[..., None],
        sleep: Callable[[float], Awaitable[None]] = asyncio.sleep,
    ) -> None:
        self._render, self._publish, self._sleep = render, publish, sleep
        self._cards: dict[str, Card] = {}
        self._tasks: dict[str, asyncio.Task] = {}
        self._wake: dict[str, asyncio.Event] = {}
        self._asked: dict[str, asyncio.Future] = {}  # resolved once the next call is over

    def card(self, extension_id: str) -> Card | None:
        return self._cards.get(extension_id)

    def start(self, extension_id: str) -> None:
        """Ask the extension for its card now, then every `refresh_seconds`."""
        if (task := self._tasks.get(extension_id)) is not None:
            task.cancel()
        self._wake[extension_id] = asyncio.Event()
        self._tasks[extension_id] = asyncio.create_task(self._run(extension_id), name=f"widget of {extension_id}")

    def refresh(self, extension_id: str) -> None:
        """Ask again now (its settings changed, an action ran); a call under way is followed by another."""
        if (wake := self._wake.get(extension_id)) is not None:
            wake.set()

    async def refreshed(self, extension_id: str) -> None:
        """Ask again now, and return once that call is over: a client that reads the card then gets it."""
        if (wake := self._wake.get(extension_id)) is None:
            return
        asked = self._asked.get(extension_id)
        if asked is None or asked.done():
            asked = self._asked[extension_id] = asyncio.get_running_loop().create_future()
        wake.set()
        await asked

    def stop(self, extension_id: str) -> None:
        """The extension no longer runs: no more calls, and its card goes."""
        self._wake.pop(extension_id, None)
        if (asked := self._asked.pop(extension_id, None)) is not None and not asked.done():
            asked.set_result(None)
        if (task := self._tasks.pop(extension_id, None)) is not None:
            task.cancel()
        if self._cards.pop(extension_id, None) is not None:
            self._publish("widget.changed", extension_id=extension_id)

    async def _run(self, extension_id: str) -> None:
        wake = self._wake[extension_id]
        while self._current(extension_id):  # a later start or a stop replaced it
            wake.clear()  # before the call: a refresh asked while it runs asks again after it
            asked = self._asked.pop(extension_id, None)  # asked before this call: told when it is over
            try:
                delay = await self._update(extension_id)
            finally:
                if asked is not None and not asked.done():
                    asked.set_result(None)
            sleeping = asyncio.ensure_future(self._sleep(delay))
            waking = asyncio.ensure_future(wake.wait())
            try:
                await asyncio.wait((sleeping, waking), return_when=asyncio.FIRST_COMPLETED)
            finally:
                sleeping.cancel()
                waking.cancel()

    async def _update(self, extension_id: str) -> float:
        """One call; the seconds until the next one."""
        before = self._cards.get(extension_id)
        try:
            widget = await self._render(extension_id)
        except WidgetRefused as exc:
            log.warning("extension %s: widget not updated: %s", extension_id, exc)
            if before is not None and not before.stale and self._current(extension_id):
                self._cards[extension_id] = replace(before, stale=True)
                self._publish("widget.changed", extension_id=extension_id)
            return before.widget.refresh_seconds if before is not None else MIN_REFRESH
        if self._current(extension_id):  # not stopped while it answered
            self._cards[extension_id] = Card(widget, datetime.now(UTC))
            if before is None or before.stale or before.widget != widget:
                self._publish("widget.changed", extension_id=extension_id)
        return widget.refresh_seconds

    def _current(self, extension_id: str) -> bool:
        return self._tasks.get(extension_id) is asyncio.current_task()
