"""The home-screen widgets of the extensions (#466): the format, the refresh, the routes.

The format is checked on `widgets.check`; the refresh runs on `WidgetBoard` with a fake clock; the manager
and the routes run with the fake child of the protocol tests, which answers `widget.render` with the
`card.json` of its working folder.
"""

import asyncio
import json
import re
import sys
import time
from contextlib import contextmanager
from pathlib import Path

import pytest
from authed import LOCAL, authed
from extension_package import PNG, build, manifest
from test_extension_settings import SETTINGS
from test_profiles import phone

from mediad.api.app import create_app
from mediad.db import open_database
from mediad.extensions import manager as manager_module
from mediad.extensions.manager import ExtensionError, ExtensionManager
from mediad.extensions.widgets import (
    ICONS,
    MAX_BYTES,
    MAX_REFRESH,
    MIN_REFRESH,
    Widget,
    WidgetBoard,
    WidgetRefused,
    check,
)

FAKE = Path(__file__).with_name("fake_extension.py")
UI_SPEC = Path(__file__).resolve().parents[2] / "docs" / "design" / "ui-spec.md"
HELLO = "org.dvl.hello"
# The weather example of ADR 0006, section 5.
WEATHER = {
    "refresh_seconds": 900,
    "blocks": [
        {"type": "text", "style": "title", "text": "Lyon"},
        {"type": "icon", "name": "sun", "label": "Ensoleillé"},
        {"type": "value", "label": "Température", "value": "14", "unit": "°C"},
    ],
}


@pytest.fixture
def fake_child(monkeypatch):
    """Extensions run as tests/fake_extension.py instead of Deno; returns the 'runtime' to give."""

    async def no_check(*_):
        pass

    monkeypatch.setattr(ExtensionManager, "_check_imports", no_check)
    monkeypatch.setattr(manager_module, "launch_command", lambda *_: ([sys.executable, str(FAKE)], None))
    return Path(sys.executable)


@pytest.fixture
def code(tmp_path):
    """The files of an installed extension with one image."""
    (tmp_path / "assets").mkdir()
    (tmp_path / "assets" / "sky.png").write_bytes(PNG)
    (tmp_path / "main.ts").write_text("export {};\n")
    return tmp_path


def card(*blocks, refresh=900) -> dict:
    return {"refresh_seconds": refresh, "blocks": list(blocks)}


def text(value="Lyon") -> dict:
    return {"type": "text", "style": "body", "text": value}


# --- The format -------------------------------------------------------------------------------


def test_the_weather_example_of_the_adr_is_accepted(code):
    widget = check(WEATHER, code)
    assert [b.type for b in widget.blocks] == ["text", "icon", "value"]
    assert widget.refresh_seconds == 900


def test_the_icons_are_those_of_the_ui_specification():
    table = UI_SPEC.read_text(encoding="utf-8").partition("**Widget icons**")[2].partition("\n\n## ")[0]
    assert set(re.findall(r"\| `([a-z-]+)` \|", table)) == ICONS


def test_every_kind_of_block_is_accepted_with_its_longest_texts(code):
    blocks = [
        {"type": "text", "style": "title", "text": "T" * 80},
        {"type": "icon", "name": "rain", "label": "L" * 40},
        {"type": "image", "path": "assets/sky.png", "label": "Clear sky"},
        {"type": "value", "label": "Wind", "value": "V" * 16, "unit": "U" * 8},
        {"type": "value", "label": "Days", "value": "3"},  # no unit
        {"type": "action", "id": "next-city_2" + "x" * 21, "label": "Next city"},
    ]
    assert len(check(card(*blocks, refresh=MIN_REFRESH), code).blocks) == 6


@pytest.mark.parametrize(
    ("answer", "reason"),
    [
        (card(*[text()] * 7), "blocks: List should have at most 6 items"),
        (card(), "blocks: List should have at least 1 item"),
        (card(text(), refresh=59), "refresh_seconds: Input should be greater than or equal to 60"),
        (card(text(), refresh=MAX_REFRESH + 1), "refresh_seconds: Input should be less than or equal to 86400"),
        (card(text(), refresh=10**400), "refresh_seconds: Input should be less than or equal to 86400"),
        (card(text(), refresh="900"), "refresh_seconds: Input should be a valid integer"),
        (card(text(), refresh=True), "refresh_seconds: Input should be a valid integer"),
        (card(text(), refresh=900.0), "refresh_seconds: Input should be a valid integer"),
        ({**card(text()), "html": "<b>x</b>"}, "html: Extra inputs are not permitted"),
        ({"blocks": [text()]}, "refresh_seconds: Field required"),
        ([], "Input should be a valid dictionary"),
        (None, "Input should be a valid dictionary"),
        (card({"type": "script", "text": "x"}), "blocks.0: Input tag 'script' found using 'type' does not match"),
        (card({"style": "body", "text": "x"}), "blocks.0: Unable to extract tag using discriminator 'type'"),
        (card({**text(), "color": "red"}), "blocks.0.text.color: Extra inputs are not permitted"),
        (card({**text(), "style": "huge"}), "blocks.0.text.style: Input should be 'title' or 'body'"),
        (card(text("T" * 81)), "blocks.0.text.text: must be at most 80 characters"),
        (card(text("Lyon\n")), "blocks.0.text.text: must not hold control characters"),
        (card(text("Lyon\u202e")), "blocks.0.text.text: must not hold direction marks"),
        (card(text("\u200b")), "blocks.0.text.text: must not be empty or only invisible characters"),
        (card({"type": "icon", "name": "sun"}), "blocks.0.icon.label: Field required"),
        (card({"type": "icon", "name": "skull", "label": "x"}), "blocks.0.icon.name: is not a widget icon"),
        (card({"type": "icon", "name": "sun", "label": "L" * 41}), "blocks.0.icon.label: must be at most 40"),
        (card({"type": "image", "path": "assets/sky.png"}), "blocks.0.image.label: Field required"),
        (card({"type": "image", "path": "main.ts", "label": "x"}), "blocks.0.image.path: must be a PNG or JPEG"),
        (card({"type": "value", "value": "14"}), "blocks.0.value.label: Field required"),
        (card({"type": "value", "label": "T", "value": "V" * 17}), "blocks.0.value.value: must be at most 16"),
        (card({"type": "value", "label": "T", "value": "1", "unit": "U" * 9}), "blocks.0.value.unit: must be at"),
        (card({"type": "value", "label": "T", "value": 14}), "blocks.0.value.value: Input should be a valid str"),
        (card({"type": "action", "id": "next"}), "blocks.0.action.label: Field required"),
        (card({"type": "action", "id": "x" * 33, "label": "Go"}), "blocks.0.action.id: String should match"),
        (card({"type": "action", "id": "Next/1", "label": "Go"}), "blocks.0.action.id: String should match"),
        (
            card({"type": "action", "id": "go", "label": "Go"}, {"type": "action", "id": "go", "label": "Again"}),
            "two actions have the same id",
        ),
    ],
)
def test_each_rule_refuses_the_whole_answer_with_its_reason(code, answer, reason):
    with pytest.raises(WidgetRefused) as refused:
        check(answer, code)
    assert reason in str(refused.value)


@pytest.mark.parametrize("path", ["assets/../main.ts", "assets/none.png", "assets/sky.gif", "/etc/x.png"])
def test_an_image_path_that_leaves_the_assets_or_names_no_image_is_refused(code, path):
    with pytest.raises(WidgetRefused, match="blocks.0"):
        check(card({"type": "image", "path": path, "label": "Sky"}), code)


def test_an_answer_over_16_kb_is_refused_before_its_fields_are_read(code):
    answer = card(text(), refresh=900) | {"padding": "x" * MAX_BYTES}
    with pytest.raises(WidgetRefused, match=f"a widget is at most {MAX_BYTES}"):
        check(answer, code)


# --- The refresh, on a fake clock --------------------------------------------------------------


class FakeClock:
    """The sleep of the refresh: it records each delay and returns when the test calls `tick`."""

    def __init__(self) -> None:
        self.delays: list[float] = []
        self._sleepers: list[asyncio.Future] = []

    async def sleep(self, delay: float) -> None:
        self.delays.append(delay)
        future = asyncio.get_running_loop().create_future()
        self._sleepers.append(future)
        await future

    def tick(self) -> None:
        for future in self._sleepers:
            if not future.done():
                future.set_result(None)
        self._sleepers.clear()


async def settle() -> None:
    """A few turns of the event loop: enough for the in-process `Scripted` render, and to give what must not
    happen a chance to happen. A real child needs `until`."""
    for _ in range(10):
        await asyncio.sleep(0)


async def until(condition, timeout: float = 10.0) -> None:
    """Wait for `condition()`: a real child answers after as many turns of the event loop as the load of the
    machine asks, never a fixed number."""
    async with asyncio.timeout(timeout):
        while not condition():
            await asyncio.sleep(0.01)


class Scripted:
    """A `render` that gives the answers the test puts in, one per call, and counts the calls."""

    def __init__(self) -> None:
        self.answers: asyncio.Queue = asyncio.Queue()
        self.calls = 0

    async def __call__(self, extension_id: str) -> Widget:
        self.calls += 1
        answer = await self.answers.get()
        if isinstance(answer, Exception):
            raise answer
        return Widget.model_validate(answer)


def test_the_card_is_asked_at_start_then_every_refresh_seconds_and_kept_stale_when_a_call_fails():
    async def main():
        render, clock, published = Scripted(), FakeClock(), []
        board = WidgetBoard(render, lambda type_, **fields: published.append((type_, fields)), clock.sleep)
        board.start("x")
        await render.answers.put(WEATHER)
        await settle()
        assert board.card("x").widget == Widget.model_validate(WEATHER)
        assert published == [("widget.changed", {"extension_id": "x"})]
        assert clock.delays == [900]

        clock.tick()  # the same card again: nothing to tell
        await render.answers.put(WEATHER)
        await settle()
        assert (render.calls, len(published), clock.delays) == (2, 1, [900, 900])

        clock.tick()  # the service is down: the last card stays, marked stale, told once
        await render.answers.put(WidgetRefused("no answer"))
        await settle()
        assert board.card("x").stale and board.card("x").widget == Widget.model_validate(WEATHER)
        assert len(published) == 2 and clock.delays[-1] == 900
        clock.tick()
        await render.answers.put(WidgetRefused("no answer"))
        await settle()
        assert len(published) == 2

        clock.tick()  # back, with a new card and a new delay
        await render.answers.put(card(text("Paris"), refresh=600))
        await settle()
        assert not board.card("x").stale and board.card("x").widget.blocks[0].text == "Paris"
        assert len(published) == 3 and clock.delays[-1] == 600

        board.stop("x")
        await settle()
        assert board.card("x") is None and len(published) == 4
        clock.tick()
        await settle()
        assert render.calls == 5  # no call after the stop

    asyncio.run(main())


def test_without_a_valid_card_nothing_is_shown_and_it_is_asked_again_after_a_minute():
    async def main():
        render, clock, published = Scripted(), FakeClock(), []
        board = WidgetBoard(render, lambda type_, **fields: published.append(type_), clock.sleep)
        board.start("x")
        await render.answers.put(WidgetRefused("blocks: List should have at most 6 items"))
        await settle()
        assert board.card("x") is None and published == [] and clock.delays == [MIN_REFRESH]
        board.stop("x")
        assert published == []  # nothing was shown: nothing goes

    asyncio.run(main())


def test_a_refresh_asks_at_once_and_one_asked_during_a_call_asks_again_after_it():
    async def main():
        render, clock = Scripted(), FakeClock()
        board = WidgetBoard(render, lambda *_, **__: None, clock.sleep)
        board.start("x")
        await settle()
        board.refresh("x")  # while the first call waits for its answer
        await render.answers.put(WEATHER)
        await settle()
        assert render.calls == 2  # without a tick of the clock
        await render.answers.put(WEATHER)
        await settle()
        board.refresh("x")
        await settle()
        assert render.calls == 3
        board.stop("x")
        board.refresh("x")  # a stopped extension: nothing to do
        await board.refreshed("x")

    asyncio.run(main())


def test_refreshed_returns_once_the_call_asked_after_it_is_over_or_the_extension_stops():
    async def main():
        render, clock = Scripted(), FakeClock()
        board = WidgetBoard(render, lambda *_, **__: None, clock.sleep)
        board.start("x")
        await settle()  # the first call waits for its answer
        waiting = asyncio.ensure_future(board.refreshed("x"))
        await render.answers.put(WEATHER)  # the answer of the call asked before
        await settle()
        assert not waiting.done() and render.calls == 2
        await render.answers.put(card(text("Paris")))
        await settle()
        assert waiting.done() and board.card("x").widget.blocks[0].text == "Paris"

        waiting = asyncio.ensure_future(board.refreshed("x"))
        await settle()
        board.stop("x")  # while that call waits: told at once
        await settle()
        assert waiting.done()

    asyncio.run(main())


# --- The manager, with the fake child ----------------------------------------------------------


def _run(tmp_path, runtime, body):
    """`body(manager, clock, published)` on a manager of `tmp_path` whose extensions are the fake child."""

    async def main():
        db = open_database(None)
        clock, published = FakeClock(), []
        manager = ExtensionManager(
            db, tmp_path, runtime, lambda type_, **fields: published.append((type_, fields)), sleep=clock.sleep
        )
        try:
            return await body(manager, clock, published)
        finally:
            await manager.shutdown()
            db.close()

    return asyncio.run(main())


def _card_file(manager, extension_id: str, answer) -> None:
    """What the fake child answers to `widget.render`; None for an error answer."""
    folder = manager.data_root / extension_id
    folder.mkdir(parents=True, exist_ok=True)
    if answer is None:
        (folder / "card.json").unlink(missing_ok=True)
    else:
        (folder / "card.json").write_text(json.dumps(answer), encoding="utf-8")


async def _install(manager, tmp_path, extension_id=HELLO, permissions=("widget",), answer=WEATHER):
    folder = tmp_path / extension_id
    folder.mkdir()
    fields = manifest(id=extension_id, permissions=list(permissions), settings=SETTINGS[:1])
    _card_file(manager, extension_id, answer)
    await manager.install(build(folder, fields, {"assets/sky.png": PNG}), list(permissions))
    if "widget" in permissions:
        await _rendered(manager, extension_id, at_least=1)  # its first call of widget.render
    else:
        await settle()  # a call that must not come has its chance to come


async def _rendered(manager, extension_id=HELLO, at_least=0) -> list:
    """The calls of `widget.render` the fake child got, once it got `at_least` of them."""
    async with asyncio.timeout(10):
        while len(calls := await manager.call(extension_id, "rendered")) < at_least:
            await asyncio.sleep(0.01)
    return calls


def test_a_running_holder_is_asked_with_its_settings_and_its_card_is_listed(tmp_path, fake_child):
    image = {"type": "image", "path": "assets/sky.png", "label": "Clear sky"}

    async def body(manager, clock, published):
        await _install(manager, tmp_path, answer={**WEATHER, "blocks": [*WEATHER["blocks"], image]})
        assert await _rendered(manager) == [{"settings": {"city": "Lyon"}}]
        await until(lambda: clock.delays)
        (item,) = manager.widget_list()
        assert (item["extension_id"], item["name"], item["stale"]) == (HELLO, "Hello", False)
        assert item["blocks"][:2] == [
            {"type": "text", "style": "title", "text": "Lyon"},
            {"type": "icon", "name": "sun", "label": "Ensoleillé"},
        ]
        assert item["blocks"][3] == {
            "type": "image",
            "label": "Clear sky",
            "url": f"/extensions/{HELLO}/assets/sky.png",
        }
        assert ("widget.changed", {"extension_id": HELLO}) in published
        assert clock.delays == [900]

    _run(tmp_path, fake_child, body)


def test_a_change_of_its_settings_asks_for_the_card_again(tmp_path, fake_child):
    async def body(manager, clock, published):
        await _install(manager, tmp_path)
        manager.change_settings(HELLO, {"city": "Paris"})
        assert await _rendered(manager, at_least=2) == [{"settings": {"city": "Lyon"}}, {"settings": {"city": "Paris"}}]
        manager.change_settings(HELLO, {"city": "Paris"})  # no change: no call
        await settle()
        assert len(await _rendered(manager)) == 2

    _run(tmp_path, fake_child, body)


def test_an_extension_without_the_widget_permission_is_never_asked(tmp_path, fake_child):
    async def body(manager, clock, published):
        await _install(manager, tmp_path, permissions=["storage"])
        assert await _rendered(manager) == []
        assert manager.widget_list() == []
        with pytest.raises(ExtensionError) as refused:
            await manager.widget_action(HELLO, "next")
        assert refused.value.status == 404

    _run(tmp_path, fake_child, body)


def test_a_widget_that_fails_changes_nothing_for_the_others(tmp_path, fake_child):
    async def body(manager, clock, published):
        await _install(manager, tmp_path)
        await _install(manager, tmp_path, "org.dvl.broken", answer=card(*[text()] * 7))
        await until(manager.widget_list)
        assert [w["extension_id"] for w in manager.widget_list()] == [HELLO]
        assert manager.get("org.dvl.broken")["state"] == "running"

        _card_file(manager, HELLO, None)  # Hello's service is down: its last card stays, stale
        manager.widgets.refresh(HELLO)
        await until(lambda: manager.widget_list()[0]["stale"])
        (item,) = manager.widget_list()
        assert item["stale"] and item["blocks"][0]["text"] == "Lyon"

    _run(tmp_path, fake_child, body)


def test_an_action_is_sent_with_the_settings_then_the_card_is_asked_again(tmp_path, fake_child):
    action = {"type": "action", "id": "next", "label": "Next city"}

    async def body(manager, clock, published):
        await _install(manager, tmp_path, answer=card(text(), action))
        await until(manager.widget_list)
        await manager.widget_action(HELLO, "next")  # returns once the card was asked again
        assert len(await _rendered(manager)) == 2
        assert await manager.call(HELLO, "actions") == [{"id": "next", "settings": {"city": "Lyon"}}]
        with pytest.raises(ExtensionError) as refused:
            await manager.widget_action(HELLO, "previous")
        assert refused.value.status == 404

    _run(tmp_path, fake_child, body)


def test_a_stop_or_a_removal_takes_the_card_away_and_says_so(tmp_path, fake_child):
    async def body(manager, clock, published):
        await _install(manager, tmp_path)
        await until(manager.widget_list)
        published.clear()
        await manager.stop(HELLO)
        assert manager.widget_list() == []
        assert ("widget.changed", {"extension_id": HELLO}) in published
        await manager.start(HELLO)
        await until(manager.widget_list)
        assert len(manager.widget_list()) == 1
        await manager.remove(HELLO)
        assert manager.widget_list() == []

    _run(tmp_path, fake_child, body)


# --- The routes -------------------------------------------------------------------------------


@contextmanager
def _app_with_hello(tmp_path, runtime, answer):
    """A client of a running app where Hello is installed and answers `answer` to `widget.render`."""
    data = tmp_path / "data"
    (data / "extension-data" / HELLO).mkdir(parents=True)
    (data / "extension-data" / HELLO / "card.json").write_text(json.dumps(answer), encoding="utf-8")
    with authed(create_app(LOCAL, db_path=data / "mediad.db", deno=runtime)) as client:
        package = build(tmp_path, manifest(), {"assets/sky.png": PNG, "assets/deep/moon.jpg": b"\xff\xd8\xff\xe0"})
        with package.open("rb") as file:
            answered = client.post(
                "/extensions", files={"package": ("hello.dvlx", file)}, data={"permissions": ["widget"]}
            )
        assert answered.status_code == 201, answered.text
        for _ in range(200):  # the first card comes in the background
            if client.get("/widgets").json()["items"]:
                break
            time.sleep(0.02)
        yield client


def test_get_widgets_lists_the_card_and_an_action_runs_with_the_local_token(tmp_path, fake_child):
    action = {"type": "action", "id": "next", "label": "Next city"}
    with _app_with_hello(tmp_path, fake_child, card(text(), action)) as client:
        (item,) = client.get("/widgets").json()["items"]
        assert item["blocks"][1] == {
            "type": "action", "style": None, "text": None, "name": None, "label": "Next city", "url": None,
            "value": None, "unit": None, "id": "next",
        }  # fmt: skip
        assert item["stale"] is False and item["updated_at"]
        assert client.post(f"/widgets/{HELLO}/actions/next").status_code == 204
        missing = client.post(f"/widgets/{HELLO}/actions/previous")
        assert (missing.status_code, missing.json()["code"]) == (404, "not_found")
        assert client.post("/widgets/org.dvl.nobody/actions/next").status_code == 404
        device = phone(client)
        assert device.get("/widgets").status_code == 200
        assert device.post(f"/widgets/{HELLO}/actions/next").status_code == 403


def test_the_asset_route_serves_the_images_of_the_package_and_nothing_else(tmp_path, fake_child):
    with _app_with_hello(tmp_path, fake_child, WEATHER) as client:
        image = client.get(f"/extensions/{HELLO}/assets/sky.png")
        assert (image.status_code, image.content) == (200, PNG)
        assert image.headers["content-type"] == "image/png"
        assert image.headers["x-content-type-options"] == "nosniff"
        assert client.get(f"/extensions/{HELLO}/assets/deep/moon.jpg").headers["content-type"] == "image/jpeg"
        for name in ["..%2Fmanifest.json", "..%2Fmain.ts", "none.png", "%2Fetc%2Fpasswd", "deep"]:
            answered = client.get(f"/extensions/{HELLO}/assets/{name}")
            assert answered.status_code == 404, name
        assert client.get("/extensions/org.dvl.nobody/assets/sky.png").status_code == 404
