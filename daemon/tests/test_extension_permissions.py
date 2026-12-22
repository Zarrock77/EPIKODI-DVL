"""The extension API, permission by permission (#468), with real Deno processes: the extension of
tests/extensions/probe/, installed with other permissions and another type in each test.

`CALLS` holds every method an extension can call, `SENT` every message the daemon sends to an extension. A
new one belongs there: the first test fails for a method, and for a message the second one when its name is
written in the call, the test of the messages in the daemon whatever its form. What `storage` and
`network:<host>` give is checked by Deno itself: test_extension_runtime.py and test_extension_lifecycle.py.
"""

import ast
import asyncio
import time
from pathlib import Path
from types import SimpleNamespace

import pytest
from authed import LOCAL, LOCAL_HEADERS, authed, webdav
from dav_mock import flat_share
from extension_package import pack
from rated_library import RATINGS, allowed_titles, build, ids, watch_as_child

import mediad
from mediad.api import app as app_module
from mediad.api.app import create_app
from mediad.db import open_database
from mediad.extensions import rpc
from mediad.extensions.manager import PLAYBACK_EVENTS, ExtensionManager
from mediad.extensions.manifest import PERMISSIONS
from mediad.extensions.methods import daemon_methods
from mediad.playback.player import Playback, PlayerChannel, Volume

# The permission each method needs (None: any extension may call it), and parameters it accepts.
CALLS = {
    "dvl.version": (None, {}),
    "library.search": ("library.read", {"query": "alien"}),
    "library.get": ("library.read", {"kind": "movie", "id": 1}),
    "player.pause": ("player.control", {}),
    "player.resume": ("player.control", {}),
    "player.stop": ("player.control", {}),
    "player.seek": ("player.control", {"position_ms": 5000}),
    "player.volume": ("player.control", {"level": 30}),
}
# The type and the permission an extension needs to get each message (None: any).
SENT = {
    "initialize": (None, None),
    "shutdown": (None, None),
    "settings.changed": (None, None),
    "source.list": ("source", "library.add"),
    "metadata.search": ("metadata", "library.write"),
    "widget.render": (None, "widget"),
    "widget.action": (None, "widget"),
    "playback.started": (None, "playback.read"),
    "playback.paused": (None, "playback.read"),
    "playback.resumed": (None, "playback.read"),
    "playback.stopped": (None, "playback.read"),
}


def all_but(permission: str) -> list[str]:
    return [p for p in PERMISSIONS if p != permission]


@pytest.fixture(scope="module")
def library(tmp_path_factory) -> Path:
    """The database of a library that holds one film."""
    path = tmp_path_factory.mktemp("library") / "mediad.db"
    client = authed(create_app(LOCAL, db_path=path, webdav_transport=flat_share("Films/Alien (1979).mkv")))
    source = client.post("/sources", json=webdav("http://nas/m")).json()["id"]
    client.post(f"/sources/{source}/index")
    return path


def _run(database: Path, folder: Path, deno: Path, body, player: PlayerChannel | None = None) -> None:
    """`body(install, manager)` on a manager with the real methods; `install(name, permissions)` gives the id."""

    async def main():
        db = open_database(database)
        methods = daemon_methods(db, player or PlayerChannel())
        manager = ExtensionManager(db, folder, deno, lambda *_, **__: None, methods)

        async def install(name: str, permissions: list[str]) -> str:
            package = pack(folder, "probe", id=f"org.dvl.test.{name}", permissions=permissions)
            return (await manager.install(package, permissions))["id"]

        try:
            await body(install, manager)
        finally:
            await manager.shutdown()
            db.execute("DELETE FROM extension")  # the next test installs its own
            db.close()

    asyncio.run(main())


# The tables are complete


def test_every_method_of_the_daemon_is_in_the_table():
    db = open_database(None)
    methods = daemon_methods(db, PlayerChannel())
    db.close()
    assert {name: m.permission for name, m in methods.items()} == {name: p for name, (p, _) in CALLS.items()}


def test_every_message_to_an_extension_is_in_the_table():
    names = set(PLAYBACK_EVENTS)  # `listen` passes them on by their type
    for path in Path(mediad.__file__).parent.rglob("*.py"):
        for node in ast.walk(ast.parse(path.read_text(encoding="utf-8"))):
            if not isinstance(node, ast.Call):
                continue
            # channel.call("x"), call(id, "x"), channel.notify("x", ...), partial(manager.call, id, "x")
            functions = {getattr(f, "attr", None) or getattr(f, "id", None) for f in (node.func, *node.args)}
            if functions & {"call", "notify"}:
                names |= {a.value for a in node.args if isinstance(a, ast.Constant) and isinstance(a.value, str)}
    assert names == set(SENT)


def test_every_permission_is_in_a_table():
    used = {p for p, _ in CALLS.values()} | {p for _, p in SENT.values()}
    assert used - {None} == set(PERMISSIONS) - {"storage"}  # given by Deno: see the top of this file


# The calls of an extension

CHECKED = sorted({p for p, _ in CALLS.values() if p})


@pytest.mark.parametrize(
    "held",
    [[], *([p] for p in CHECKED), *map(all_but, CHECKED)],
    ids=["none", *(f"only {p}" for p in CHECKED), *(f"all but {p}" for p in CHECKED)],
)
def test_each_call_needs_its_permission(tmp_path, deno, library, held):
    commands = []

    async def send_json(command: dict) -> None:
        commands.append(command["type"])

    player = PlayerChannel()
    player.player = SimpleNamespace(send_json=send_json)
    player.playback = Playback(media_id="1", position_ms=10_000, duration_ms=60_000, playing=True)
    player.volume = Volume(level=40, muted=False)

    async def body(install, manager):
        probe = await install("probe", held)
        answers = await manager.call(probe, "try", {"calls": [(name, params) for name, (_, params) in CALLS.items()]})
        for (name, (needed, _)), answer in zip(CALLS.items(), answers, strict=True):
            if needed is None or needed in held:
                assert answer.get("result"), (name, answer)
            else:
                assert answer == {"error": {"code": -32001, "data": {"permission": needed}}}, name

    _run(library, tmp_path, deno, body, player)
    # A refused command never reached the TV.
    assert commands == (["pause", "resume", "stop", "seek", "volume"] if "player.control" in held else [])


# The messages of the daemon


def test_each_extension_gets_only_the_messages_of_its_type_and_permissions(tmp_path, deno, monkeypatch):
    managers = []

    class Kept(ExtensionManager):
        def __init__(self, *args, **kwargs) -> None:
            super().__init__(*args, **kwargs)
            managers.append(self)

    monkeypatch.setattr(app_module, "ExtensionManager", Kept)
    # What is really written to each extension: the probe notes only the messages it knows.
    sent: dict[str, set[str]] = {}
    send = rpc.Channel._send

    async def spy(channel: rpc.Channel, message: dict, timeout: float | None = None) -> None:
        if "method" in message:
            sent.setdefault(channel.extension_id, set()).add(message["method"])
        await send(channel, message, timeout)

    monkeypatch.setattr(rpc.Channel, "_send", spy)
    share = flat_share("Films/Nothing Like It 2001.mkv")  # no TMDB here: the extensions are asked for it
    app = create_app(LOCAL, db_path=tmp_path / "data" / "mediad.db", deno=deno, webdav_transport=share)
    [manager] = managers
    installed = {}  # the type and the permissions, by id

    def expected(extension: str) -> set[str]:
        type_, held = installed[extension]
        return {
            message
            for message, (needed_type, permission) in SENT.items()
            if needed_type in (None, type_) and (permission is None or permission in held)
        } - {"shutdown"}  # the process ends with it: nothing can be asked after

    with authed(app) as client, client.websocket_connect("/ws/player", headers=LOCAL_HEADERS) as tv:

        def asked(extension: str) -> set[str]:
            return set(client.portal.call(manager.call, extension, "asked"))

        def until(ready) -> None:
            """Wait for `ready()`, 10 s at most: the assertion after it then says what is missing."""
            deadline = time.monotonic() + 10
            while not ready() and time.monotonic() < deadline:
                time.sleep(0.02)

        for type_, permission in sorted({(t or "playback", p) for t, p in SENT.values() if p}):
            for name, held in (("only", [permission]), ("all-but", all_but(permission))):
                extension = f"org.dvl.test.{name}-{permission.replace('.', '-')}"
                package = pack(tmp_path, "probe", id=extension, type=type_, permissions=held)
                client.portal.call(manager.install, package, held)
                installed[extension] = type_, held

        source = client.post("/sources", json=webdav("http://nas/m")).json()["id"]
        client.post(f"/sources/{source}/index")
        for report in (
            {"type": "started", "title": "Spring", "kind": "movie", "duration_ms": 60_000},
            {"type": "paused", "position_ms": 10},
            {"type": "resumed", "position_ms": 10},
            {"type": "stopped", "reason": "stopped", "position_ms": 20},
        ):
            tv.send_json(report)
        cards = {extension for extension, (_, held) in installed.items() if "widget" in held}
        until(lambda: {card["extension_id"] for card in client.get("/widgets").json()["items"]} >= cards)
        for extension in installed:
            assert client.patch(f"/extensions/{extension}/settings", json={"word": "two"}).status_code == 200
            action = client.post(f"/widgets/{extension}/actions/go")
            assert action.status_code == (204 if extension in cards else 404), extension

        # Every message that must come came; then nothing else did, to any of them.
        until(lambda: all(asked(e) >= expected(e) for e in installed))
        assert {e: asked(e) for e in installed} == {e: expected(e) for e in installed}
        assert {e: sent[e] - {"asked"} for e in installed} == {e: expected(e) for e in installed}


def test_an_extension_that_starts_during_a_film_is_told_only_with_playback_read(tmp_path, deno):
    playing = Playback(media_id="1", title="Alien", kind="movie", duration_ms=60, position_ms=10, playing=False)

    async def main():
        db = open_database(None)
        manager = ExtensionManager(db, tmp_path, deno, lambda *_, **__: None, playing=lambda: playing)

        async def install(name: str, permissions: list[str]) -> str:
            package = pack(tmp_path, "probe", id=f"org.dvl.test.{name}", permissions=permissions)
            return (await manager.install(package, permissions))["id"]

        try:
            deaf = await install("deaf", all_but("playback.read"))
            reader = await install("reader", ["playback.read"])
            told = ["initialize", "playback.started", "playback.paused"]
            for _ in range(500):  # the messages are written by another task
                if await manager.call(reader, "asked") == told:
                    break
                await asyncio.sleep(0.02)
            assert await manager.call(reader, "asked") == told
            # Only `initialize` and no event of what plays; `widget` may have it asked for its card meanwhile.
            asked = await manager.call(deaf, "asked")
            assert (asked[0], [m for m in asked if m.startswith("playback.")]) == ("initialize", [])
        finally:
            await manager.shutdown()
            db.close()

    asyncio.run(main())


# A child profile


def test_an_extension_sees_only_what_the_active_profile_may_see(tmp_path, deno, monkeypatch):
    monkeypatch.setattr(rpc, "RATE", 1000)  # every title is asked for twice in a row
    client = build(tmp_path)  # its profile is an adult one
    movies = ids(tmp_path, "SELECT title, id FROM movie WHERE title != 'test5'")
    series = ids(tmp_path, "SELECT title, id FROM series")
    assert (sorted(movies), len(series)) == (sorted(RATINGS), len(RATINGS))
    searches = [("library.search", {"query": title}) for title in RATINGS]
    details = [("library.get", {"kind": "movie", "id": i}) for i in movies.values()]
    details += [("library.get", {"kind": "series", "id": i}) for i in series.values()]

    async def body(install, manager):
        probe = await install("probe", ["library.read"])

        async def titles() -> tuple[list[str], list[str]]:
            """The titles the searches give, and those of the details."""
            answers = await manager.call(probe, "try", {"calls": searches + details})
            pages = [a["result"] for a in answers[: len(searches)]]
            assert all(page["total"] == len(page["items"]) for page in pages)
            read = answers[len(searches) :]
            refused = [a["error"] for a in read if "error" in a]
            assert all(e == {"code": -32003, "data": {"code": "not_found"}} for e in refused)
            found = [item["title"] for page in pages for item in page["items"]]
            return sorted(found), sorted(a["result"]["title"] for a in read if "result" in a)

        def both(names: list[str]) -> tuple[list[str], list[str]]:
            shown = sorted([*names, *(f"{name} Tales" for name in names)])
            return shown, shown

        assert await titles() == both([*RATINGS])
        await asyncio.to_thread(watch_as_child, client, 12)  # while the extension runs
        assert await titles() == both(allowed_titles(12))  # neither the ones above 12, nor the unrated one

    _run(tmp_path / "data" / "mediad.db", tmp_path, deno, body)


# Several extensions


def test_a_slow_extension_does_not_delay_the_others(tmp_path, deno, library, monkeypatch):
    monkeypatch.setattr(rpc, "CALL_TIMEOUT", 30.0)  # the slow one is not stopped for its silence here
    permissions = ["library.read", "playback.read", "storage", "widget"]

    async def body(install, manager):
        async def heard(extension: str) -> None:
            """Wait until it was told that the playback started."""
            async with asyncio.timeout(10):
                while "playback.started" not in await manager.call(extension, "asked"):
                    await asyncio.sleep(0.02)

        slow = await install("slow", permissions)
        holding = asyncio.create_task(manager.call(slow, "hold"))
        quick = await install("quick", permissions)  # it starts,
        [answer] = await manager.call(quick, "try", {"calls": [("library.search", {"query": "alien"})]})
        assert answer["result"]["total"] == 1  # its calls are answered,
        manager.listen("playback.started", {"media_id": "1", "title": "Alien", "kind": "movie", "duration_ms": 60})
        await heard(quick)  # it hears what plays,
        await manager.widgets.refreshed(quick)
        await manager.widget_action(quick, "go")  # and its card works,
        assert not holding.done()  # all while the other one answers nothing

        (manager.data_root / slow / "go").touch()
        await holding
        await heard(slow)  # what it missed was waiting for it

    _run(library, tmp_path, deno, body)
