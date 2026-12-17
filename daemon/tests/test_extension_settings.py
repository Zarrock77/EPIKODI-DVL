"""The settings of an extension (#461): checked, saved, sent to it, kept across a restart of the daemon.

The checks run on the manifest models; the manager and the routes run with the fake child of the
protocol tests, and one test runs the SDK under Deno (skipped without it).
"""

import asyncio
import sqlite3
import sys
from contextlib import contextmanager
from pathlib import Path

import pytest
from authed import LOCAL, authed
from extension_package import build, manifest, pack
from fastapi.testclient import TestClient
from test_profiles import phone

from mediad.api.app import create_app
from mediad.db import open_database
from mediad.extensions import manager as manager_module
from mediad.extensions import rpc, settings
from mediad.extensions.manager import ExtensionError, ExtensionManager
from mediad.extensions.manifest import Manifest

FAKE = Path(__file__).with_name("fake_extension.py")
HELLO = "org.dvl.hello"
SETTINGS = [
    {"type": "text", "id": "city", "label": "City", "default": "Lyon"},
    {"type": "number", "id": "refresh", "label": "Refresh (minutes)", "default": 15, "min": 5, "max": 120},
    {"type": "number", "id": "offset", "label": "Offset"},
    {"type": "choice", "id": "units", "label": "Units",
     "choices": [{"value": "metric", "label": "Metric"}, {"value": "imperial", "label": "Imperial"}]},
]  # fmt: skip
DEFAULTS = {"city": "Lyon", "refresh": 15.0, "offset": 0.0, "units": "metric"}
WEATHER = Manifest.model_validate(manifest(settings=SETTINGS))


@pytest.fixture
def fake_child(monkeypatch):
    """Extensions run as tests/fake_extension.py instead of Deno; returns the 'runtime' to give."""

    async def no_check(*_):
        pass

    monkeypatch.setattr(ExtensionManager, "_check_imports", no_check)
    monkeypatch.setattr(manager_module, "launch_command", lambda *_: ([sys.executable, str(FAKE)], None))
    return Path(sys.executable)


# --- The checks -----------------------------------------------------------------------------


def test_each_type_accepts_a_value_of_its_own():
    city, refresh, offset, units = WEATHER.settings
    assert [settings.default(s) for s in WEATHER.settings] == list(DEFAULTS.values())
    for setting, value in [(city, "Paris"), (city, ""), (city, "Ελλάδα"), (refresh, 5), (refresh, 120.0),
                           (offset, -1e6), (units, "imperial")]:  # fmt: skip
        assert settings.problem(setting, value) is None, (setting.id, value)


@pytest.mark.parametrize(
    ("index", "value", "reason"),
    [
        (0, 3, "must be a text"),
        (0, "x" * 201, "must be at most 200 characters"),
        (0, "Lyon\n", "must not hold control characters such as a line break"),
        (0, "Lyon\u202e", "must not hold direction marks, line separators or hidden characters"),
        (1, "15", "must be a number"),
        (1, True, "must be a number"),
        (1, 10**400, "must be a number"),
        (1, 4.9, "must be at least 5"),
        (1, 121, "must be at most 120"),
        (2, float("nan"), "must be a number"),
        (3, "kelvin", "must be one of: metric, imperial"),
        (3, 1, "must be one of: metric, imperial"),
    ],
)
def test_each_rule_refuses_with_its_reason(index, value, reason):
    assert settings.problem(WEATHER.settings[index], value) == reason


def _db_with_hello() -> sqlite3.Connection:
    db = open_database(None)
    db.execute(
        "INSERT INTO extension (id, name, version, type, api_version, author, path, state, installed_at) "
        "VALUES (?, 'Hello', '1.0.0', 'widget', 1, 'DVL team', '', 'installed', '')",
        (HELLO,),
    )
    return db


def test_a_change_saves_the_values_sent_and_null_gives_the_default_back():
    db = _db_with_hello()
    settings.change(db, HELLO, WEATHER, {"city": "Paris", "refresh": 30})
    settings.change(db, HELLO, WEATHER, {"units": "imperial"})
    assert settings.current(db, HELLO, WEATHER) == DEFAULTS | {"city": "Paris", "refresh": 30.0, "units": "imperial"}
    settings.change(db, HELLO, WEATHER, {"city": None})
    assert settings.current(db, HELLO, WEATHER) == DEFAULTS | {"refresh": 30.0, "units": "imperial"}
    assert db.execute("SELECT count(*) FROM extension_setting").fetchone() == (2,)


def test_one_refused_value_saves_nothing_and_names_each_setting():
    db = _db_with_hello()
    with pytest.raises(settings.SettingsRefused) as refused:
        settings.change(db, HELLO, WEATHER, {"city": "Paris", "refresh": 1, "colour": "red"})
    assert refused.value.problems == {"refresh": "must be at least 5", "colour": "this extension has no such setting"}
    assert settings.current(db, HELLO, WEATHER) == DEFAULTS


def test_a_saved_value_that_the_manifest_no_longer_accepts_gives_the_default():
    db = _db_with_hello()
    settings.change(db, HELLO, WEATHER, {"refresh": 100, "units": "imperial", "city": "Paris"})
    db.execute("UPDATE extension_setting SET value = 'not json' WHERE setting_id = 'city'")
    narrower = Manifest.model_validate(
        manifest(
            settings=[
                {**SETTINGS[1], "max": 60},
                SETTINGS[0],
                {**SETTINGS[3], "choices": [{"value": "metric", "label": "Metric"}, {"value": "si", "label": "SI"}]},
            ]
        )  # fmt: skip
    )
    assert settings.current(db, HELLO, narrower) == {"refresh": 15.0, "city": "Lyon", "units": "metric"}


# --- The manager ----------------------------------------------------------------------------


def _run(tmp_path, runtime, body, db_path=None):
    """`body(manager)` on a manager of `tmp_path` whose extensions are the fake child."""

    async def main():
        db = open_database(db_path)
        manager = ExtensionManager(db, tmp_path, runtime, lambda *_, **__: None)
        try:
            return await body(manager)
        finally:
            await manager.shutdown()
            db.close()

    return asyncio.run(main())


async def _install(manager, tmp_path):
    await manager.install(build(tmp_path, manifest(settings=SETTINGS)), ["widget"])


async def _initialized(manager) -> dict:
    return (await manager.call(HELLO, "initialized"))["settings"]


async def _notified(manager) -> list:
    await asyncio.sleep(0)  # the writer of the channel goes first
    return [tuple(n) for n in await manager.call(HELLO, "notified")]


def test_a_change_reaches_the_running_extension_at_once_with_every_value(tmp_path, fake_child):
    async def body(manager):
        await _install(manager, tmp_path)
        assert await _initialized(manager) == DEFAULTS
        manager.change_settings(HELLO, {"city": "Paris"})
        manager.change_settings(HELLO, {"city": "Paris"})  # nothing changes: nothing is sent
        manager.change_settings(HELLO, {"units": None})
        assert await _notified(manager) == [("settings.changed", {"settings": DEFAULTS | {"city": "Paris"}})]

    _run(tmp_path, fake_child, body)


def test_a_change_while_it_initializes_is_sent_once_it_runs(tmp_path, fake_child, monkeypatch):
    managers = []
    call = rpc.Channel.call

    async def change_during_initialize(channel, method, params=None, timeout=None):
        result = await call(channel, method, params, timeout)
        if method == "initialize":  # answered, but the manager has not marked it running yet
            managers[0].change_settings(HELLO, {"refresh": 60})
        return result

    monkeypatch.setattr(rpc.Channel, "call", change_during_initialize)

    async def body(manager):
        managers.append(manager)
        await _install(manager, tmp_path)
        assert await _initialized(manager) == DEFAULTS
        assert await _notified(manager) == [("settings.changed", {"settings": DEFAULTS | {"refresh": 60.0}})]

    _run(tmp_path, fake_child, body)


def test_the_values_are_kept_across_a_stop_and_a_restart_of_the_daemon(tmp_path, fake_child):
    db_path = tmp_path / "mediad.db"

    async def first(manager):
        await _install(manager, tmp_path)
        await manager.stop(HELLO)
        manager.change_settings(HELLO, {"offset": -2.5})  # stopped: saved, sent at the next start
        await manager.start(HELLO)
        assert await _initialized(manager) == DEFAULTS | {"offset": -2.5}
        assert await _notified(manager) == []

    async def second(manager):
        await manager.startup()
        assert await _initialized(manager) == DEFAULTS | {"offset": -2.5}

    _run(tmp_path, fake_child, first, db_path)
    _run(tmp_path, fake_child, second, db_path)


def test_the_values_go_with_the_extension(tmp_path, fake_child):
    async def body(manager):
        await _install(manager, tmp_path)
        manager.change_settings(HELLO, {"city": "Paris"})
        await manager.remove(HELLO)
        with pytest.raises(ExtensionError, match="unknown extension"):
            manager.change_settings(HELLO, {"city": "Paris"})
        assert manager._db.execute("SELECT count(*) FROM extension_setting").fetchone() == (0,)
        await _install(manager, tmp_path)
        assert await _initialized(manager) == DEFAULTS

    _run(tmp_path, fake_child, body)


def test_damaged_files_answer_502_and_do_not_change_the_state(tmp_path, fake_child):
    async def body(manager):
        await _install(manager, tmp_path)
        (manager.code_root / HELLO / "manifest.json").write_text("{", encoding="utf-8")
        for read in (lambda: manager.get_settings(HELLO), lambda: manager.change_settings(HELLO, {})):
            with pytest.raises(ExtensionError, match="missing or damaged") as error:
                read()
            assert error.value.status == 502
        assert manager.get(HELLO)["state"] == "running"

    _run(tmp_path, fake_child, body)


def test_the_sdk_context_follows_a_change(tmp_path, deno):
    """Under Deno, with the SDK: `context.settings` holds the saved values, then the changed ones."""

    async def body(manager):
        await manager.install(pack(tmp_path, "good", settings=SETTINGS[:1]), ["storage"])
        manager.change_settings("org.dvl.test.good", {"city": "Paris"})
        for _ in range(100):
            context = await manager.call("org.dvl.test.good", "context")
            if context["settings"] == {"city": "Paris"}:
                break
            await asyncio.sleep(0.05)
        assert context["settings"] == {"city": "Paris"}

    _run(tmp_path, deno, body)


# --- The routes -----------------------------------------------------------------------------


@contextmanager
def _app_with_hello(tmp_path, runtime):
    """A client of a running app (one event loop for the extension process) where Hello is installed."""
    with authed(create_app(LOCAL, db_path=tmp_path / "data" / "mediad.db", deno=runtime)) as client:
        with build(tmp_path, manifest(settings=SETTINGS)).open("rb") as file:
            package = {"package": ("hello.dvlx", file)}
            answer = client.post("/extensions", files=package, data={"permissions": ["widget"]})
        assert answer.status_code == 201, answer.text
        yield client


def test_get_gives_each_setting_with_its_value_and_its_default(tmp_path, fake_child):
    with _app_with_hello(tmp_path, fake_child) as client:
        assert client.patch(f"/extensions/{HELLO}/settings", json={"units": "imperial"}).status_code == 200
        items = client.get(f"/extensions/{HELLO}/settings").json()["items"]
        assert phone(client).get(f"/extensions/{HELLO}/settings").json()["items"] == items  # any token reads
    choices = [{"value": "metric", "label": "Metric"}, {"value": "imperial", "label": "Imperial"}]
    assert items == [
        {"id": "city", "type": "text", "label": "City", "value": "Lyon", "default": "Lyon",
         "min": None, "max": None, "choices": []},
        {"id": "refresh", "type": "number", "label": "Refresh (minutes)", "value": 15.0, "default": 15.0,
         "min": 5.0, "max": 120.0, "choices": []},
        {"id": "offset", "type": "number", "label": "Offset", "value": 0.0, "default": 0.0,
         "min": None, "max": None, "choices": []},
        {"id": "units", "type": "choice", "label": "Units", "value": "imperial", "default": "metric",
         "min": None, "max": None, "choices": choices},
    ]  # fmt: skip


def test_patch_changes_the_values_sent_and_answers_every_setting(tmp_path, fake_child):
    with _app_with_hello(tmp_path, fake_child) as client:
        answer = client.patch(f"/extensions/{HELLO}/settings", json={"city": "Paris", "refresh": 20})
        assert answer.status_code == 200
        assert {s["id"]: s["value"] for s in answer.json()["items"]} == DEFAULTS | {"city": "Paris", "refresh": 20.0}
        answer = client.patch(f"/extensions/{HELLO}/settings", json={"city": None})
        assert {s["id"]: s["value"] for s in answer.json()["items"]} == DEFAULTS | {"refresh": 20.0}


def test_patch_refuses_with_422_the_name_of_each_setting_and_saves_nothing(tmp_path, fake_child):
    with _app_with_hello(tmp_path, fake_child) as client:
        answer = client.patch(f"/extensions/{HELLO}/settings", json={"city": "Paris", "units": "kelvin", "x": 1})
        assert answer.status_code == 422
        assert answer.json() == {
            "code": "invalid_body",
            "detail": [
                {"type": "setting", "loc": ["body", "units"], "msg": "must be one of: metric, imperial"},
                {"type": "setting", "loc": ["body", "x"], "msg": "this extension has no such setting"},
            ],
        }
        assert client.patch(f"/extensions/{HELLO}/settings", json=["city"]).status_code == 422
        values = {s["id"]: s["value"] for s in client.get(f"/extensions/{HELLO}/settings").json()["items"]}
        assert values == DEFAULTS


def test_patch_takes_the_local_token_and_an_unknown_extension_answers_404(tmp_path, fake_child):
    with _app_with_hello(tmp_path, fake_child) as client:
        assert phone(client).patch(f"/extensions/{HELLO}/settings", json={"city": "Paris"}).status_code == 403
        anonymous = TestClient(client.app)
        for answer in (anonymous.get(f"/extensions/{HELLO}/settings"),
                       anonymous.patch(f"/extensions/{HELLO}/settings", json={})):  # fmt: skip
            assert answer.status_code == 401
        for answer in (client.get("/extensions/x.y/settings"), client.patch("/extensions/x.y/settings", json={})):
            assert (answer.status_code, answer.json()["code"]) == (404, "not_found")
