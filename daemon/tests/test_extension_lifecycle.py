"""Extension lifecycle and isolation with the real Deno runtime (#383, #385, ADR 0006).

The test extensions of tests/extensions/ are packed with the SDK helper. Every test is skipped, with
its reason, when the pinned Deno is not installed (`uv run python scripts/install_deno.py`). Nothing
here needs internet: the network side is checked on what must be refused.
"""

import asyncio
import os
import shutil
import socket
from pathlib import Path

import pytest
from extension_package import SDK, build, manifest, pack

from mediad.db import open_database
from mediad.extensions import manager as manager_module
from mediad.extensions import rpc
from mediad.extensions.manager import ExtensionError, ExtensionManager
from mediad.extensions.rpc import Method
from mediad.extensions.runtime import WEB_STORAGE

METHODS = {
    "dvl.version": Method(None, lambda params: {"protocol": "1"}),
    "library.search": Method("library.read", lambda params: ["a movie"]),
}
GOOD = "org.dvl.test.good"


class Daemon:
    """A manager on a database and a data folder of `tmp_path`, as the app lifespan owns one."""

    def __init__(self, tmp_path: Path, deno: Path) -> None:
        self.tmp, self.deno, self.events = tmp_path, deno, []
        self.db = open_database(tmp_path / "data" / "mediad.db")
        self.manager = self.new_manager()

    def new_manager(self) -> ExtensionManager:
        publish = lambda type_, **fields: self.events.append((fields["extension_id"], fields["state"]))  # noqa: E731
        return ExtensionManager(self.db, self.tmp / "data", self.deno, publish, METHODS)

    def rows(self) -> list:
        return self.db.execute("SELECT id, state FROM extension ORDER BY id").fetchall()

    def files(self) -> list[str]:
        roots = [self.manager.code_root, self.manager.data_root, self.manager.deno_root]
        return sorted(p.name for root in roots if root.exists() for p in root.iterdir())


def _run(tmp_path, deno, body, monkeypatch=None):
    daemon = Daemon(tmp_path, deno)

    async def main():
        try:
            return await body(daemon, daemon.manager)
        finally:
            await daemon.manager.shutdown()

    try:
        return asyncio.run(main())
    finally:
        daemon.db.close()


def test_install_stop_start_and_remove(tmp_path, deno):
    async def body(daemon, manager):
        installed = await manager.install(pack(tmp_path, "good"), ["storage"])
        assert installed == {"id": GOOD, "name": "Test good", "version": "1.0.0", "type": "widget",
                             "state": "running", "permissions": ["storage"], "failure": None}  # fmt: skip
        assert await manager.call(GOOD, "echo", {"x": "é"}) == {"x": "é"}
        assert await manager.call(GOOD, "context") == {"protocol": "1", "permissions": ["storage"], "settings": {}}
        await manager.call(GOOD, "data.write", {"text": "kept"})

        assert (await manager.stop(GOOD))["state"] == "stopped"
        with pytest.raises(ExtensionError, match="not running"):
            await manager.call(GOOD, "echo")
        assert (await manager.start(GOOD))["state"] == "running"
        assert await manager.call(GOOD, "data.read") == "kept"  # a reload keeps the data folder

        await manager.remove(GOOD)
        assert daemon.rows() == [] and daemon.files() == []
        assert daemon.events == [(GOOD, "installed"), (GOOD, "running"), (GOOD, "stopped"), (GOOD, "running"),
                                 (GOOD, "removed")]  # fmt: skip

    _run(tmp_path, deno, body)


@pytest.mark.parametrize(("name", "reason"), [("silent", "no answer to initialize"), ("crash", "exited with code 3")])
def test_a_failed_install_leaves_no_row_no_file_and_no_process(tmp_path, deno, monkeypatch, name, reason):
    monkeypatch.setattr(manager_module, "INITIALIZE_TIMEOUT", 2.0)

    async def body(daemon, manager):
        with pytest.raises(ExtensionError, match=reason) as caught:
            await manager.install(pack(tmp_path, name), [])
        assert caught.value.status == 502
        assert daemon.rows() == [] and daemon.files() == []
        assert manager._running == {}
        assert [state for _, state in daemon.events] == ["installed", "removed"]

    _run(tmp_path, deno, body)


def test_a_daemon_restart_brings_back_the_running_ones_only(tmp_path, deno):
    async def body(daemon, manager):
        await manager.install(pack(tmp_path, "good"), ["storage"])
        await manager.install(pack(tmp_path, "malicious"), [])
        await manager.stop("org.dvl.test.malicious")
        await manager.shutdown()  # the daemon stops: the states stay
        assert daemon.rows() == [(GOOD, "running"), ("org.dvl.test.malicious", "stopped")]

        restarted = daemon.new_manager()
        try:
            await restarted.startup()
            assert await restarted.call(GOOD, "echo", {"back": True}) == {"back": True}
            assert daemon.rows() == [(GOOD, "running"), ("org.dvl.test.malicious", "stopped")]
        finally:
            await restarted.shutdown()

    _run(tmp_path, deno, body)


def test_a_second_install_of_the_same_id_is_refused(tmp_path, deno):
    async def body(daemon, manager):
        await manager.install(pack(tmp_path, "good"), ["storage"])
        with pytest.raises(ExtensionError, match="already installed") as caught:
            await manager.install(pack(tmp_path, "good"), ["storage"])
        assert caught.value.status == 409

    _run(tmp_path, deno, body)


def test_calls_of_the_extension_are_checked_and_limited(tmp_path, deno):
    async def body(daemon, manager):
        await manager.install(pack(tmp_path, "good"), ["storage"])
        assert await manager.call(GOOD, "ask", {"method": "dvl.version"}) == {"result": {"protocol": "1"}}
        assert await manager.call(GOOD, "ask", {"method": "library.search"}) == {
            "error": -32001,
            "data": {"permission": "library.read"},
        }
        assert (await manager.call(GOOD, "ask", {"method": "files.delete"}))["error"] == -32601
        codes = await manager.call(GOOD, "flood", {"count": 30})
        assert codes.count(-32002) >= 9 and codes.count(0) <= 21

    _run(tmp_path, deno, body)


@pytest.mark.parametrize(
    ("method", "params", "detail", "reason"),
    [
        ("big", {"size": rpc.MAX_LINE + 10}, "longer than", "invalid_messages"),
        ("hang", {}, "no answer to hang", "no_answer"),
    ],
)
def test_a_broken_extension_is_stopped_and_set_failed(tmp_path, deno, monkeypatch, method, params, detail, reason):
    monkeypatch.setattr(rpc, "CALL_TIMEOUT", 2.0)
    monkeypatch.setattr(manager_module, "MAX_FAILURES", 1)  # the restarts: test_extension_failures.py

    async def body(daemon, manager):
        await manager.install(pack(tmp_path, "good"), ["storage"])
        with pytest.raises(ExtensionError, match=detail):
            await manager.call(GOOD, method, params)
        assert daemon.rows() == [(GOOD, "failed")] and daemon.events[-1] == (GOOD, "failed")
        assert manager.get(GOOD)["failure"]["reason"] == reason
        assert (await manager.start(GOOD))["state"] == "running"  # the user starts it again

    _run(tmp_path, deno, body)


@pytest.fixture
def listening():
    """A TCP server on the loopback, standing for the daemon or another local service."""
    with socket.socket() as server:
        server.bind(("127.0.0.1", 0))
        server.listen()
        yield server.getsockname()[1]


@pytest.mark.parametrize("permissions", [[], ["storage"], ["network:example.com"]])
def test_an_extension_reaches_nothing_it_was_not_granted(tmp_path, deno, monkeypatch, listening, permissions):
    outside = tmp_path / "outside.txt"
    outside.write_text("secret of the user")
    monkeypatch.setenv("MEDIAD_LOCAL_TOKEN", "daemon-secret")  # in the daemon's environment, not the child's
    probes = {
        "attack.read": {"path": str(outside)},
        "attack.write": {"path": str(tmp_path / "written.txt")},
        "attack.env": {"name": "MEDIAD_LOCAL_TOKEN"},
        "attack.spawn": {},
        "attack.fetch": {"url": f"http://127.0.0.1:{listening}/"},
        "attack.connect": {"host": "127.0.0.1", "port": listening},
        "attack.listen": {},
        "attack.ffi": {},
        "attack.import_remote": {},
    }

    async def body(daemon, manager):
        name = "org.dvl.test.malicious"
        await manager.install(pack(tmp_path, "malicious", permissions=permissions), permissions)
        verdicts = {method: await manager.call(name, method, params) for method, params in probes.items()}
        assert {m: v["status"] for m, v in verdicts.items()} == dict.fromkeys(probes, "blocked"), verdicts
        assert not (tmp_path / "written.txt").exists()
        assert "daemon-secret" not in repr(verdicts)

    _run(tmp_path, deno, body)


def test_storage_reaches_its_own_data_folder_only(tmp_path, deno):
    async def body(daemon, manager):
        name = "org.dvl.test.malicious"
        await manager.install(pack(tmp_path, "malicious", permissions=["storage"]), ["storage"])
        own = manager.data_root / name / "mine.txt"
        assert (await manager.call(name, "attack.write", {"path": str(own)}))["status"] == "ALLOWED"
        assert own.read_text() == "pwned"
        other = manager.code_root / name / "main.ts"  # its own code is not its data
        assert (await manager.call(name, "attack.write", {"path": str(other)}))["status"] == "blocked"

    _run(tmp_path, deno, body)


# `localStorage` and the Cache API: Deno asks for no permission, and writes them outside the data folder


@pytest.mark.parametrize("api", ["localStorage", "caches"])
def test_without_storage_the_web_storage_is_refused(tmp_path, deno, api):
    async def body(daemon, manager):
        await manager.install(pack(tmp_path, "good", permissions=[]), [])
        for _ in range(2):  # a start after a stop is closed too
            with pytest.raises(ExtensionError, match="did not answer web.write"):
                await manager.call(GOOD, "web.write", {"api": api, "text": "kept"})
            with pytest.raises(ExtensionError, match="did not answer web.read"):
                await manager.call(GOOD, "web.read", {"api": api})
            assert await manager.call(GOOD, "echo", {"x": 1}) == {"x": 1}  # an exception, not a failure
            assert (manager.deno_root / GOOD / WEB_STORAGE).read_bytes() == b""
            await manager.stop(GOOD)
            await manager.start(GOOD)

    _run(tmp_path, deno, body)


@pytest.mark.parametrize("api", ["localStorage", "caches"])
def test_with_storage_the_web_storage_is_kept_until_the_removal(tmp_path, deno, api):
    async def body(daemon, manager):
        package = pack(tmp_path, "good")
        await manager.install(package, ["storage"])
        assert await manager.call(GOOD, "web.write", {"api": api, "text": "kept"}) == "written"
        await manager.stop(GOOD)
        await manager.start(GOOD)
        assert await manager.call(GOOD, "web.read", {"api": api}) == "kept"
        assert not (manager.deno_root / GOOD / "node_compat_bin").exists()  # 98 MB for each extension

        await manager.remove(GOOD)
        assert daemon.files() == []
        await manager.install(package, ["storage"])
        assert await manager.call(GOOD, "web.read", {"api": api}) is None

    _run(tmp_path, deno, body)


def test_a_removal_cut_short_is_done_again(tmp_path, deno, monkeypatch):
    async def body(daemon, manager):
        await manager.install(pack(tmp_path, "good"), ["storage"])
        await manager.call(GOOD, "web.write", {"api": "localStorage", "text": "kept"})

        def cut(extension_id):
            raise RuntimeError("the daemon was killed")

        with monkeypatch.context() as patch, pytest.raises(RuntimeError):
            patch.setattr(manager, "_delete_files", cut)
            await manager.remove(GOOD)
        assert daemon.rows() == [(GOOD, "running")]  # still in the list: nothing is left out of sight
        await manager.remove(GOOD)
        assert daemon.rows() == [] and daemon.files() == []

    _run(tmp_path, deno, body)


def test_the_daemon_start_deletes_what_deno_kept_for_removed_extensions(tmp_path, deno):
    async def body(daemon, manager):
        await manager.install(pack(tmp_path, "good"), ["storage"])
        await manager.call(GOOD, "web.write", {"api": "localStorage", "text": "kept"})
        await manager.shutdown()
        # The folder all the extensions shared until version 0.4.0, and one a removal could not delete.
        for name in (f"{WEB_STORAGE}/4de4ab24", "gen/file", "org.dvl.removed"):
            (manager.deno_root / name).mkdir(parents=True)
            (manager.deno_root / name / "kept").write_text("of a removed extension")
        (manager.deno_root / "v8_code_cache_v2").write_bytes(b"")

        restarted = daemon.new_manager()
        try:
            await restarted.startup()
            assert [p.name for p in manager.deno_root.iterdir()] == [GOOD]
            assert await restarted.call(GOOD, "web.read", {"api": "localStorage"}) == "kept"
        finally:
            await restarted.shutdown()

    _run(tmp_path, deno, body)


def test_an_extension_whose_web_storage_cannot_be_closed_does_not_start(tmp_path, deno):
    async def body(daemon, manager):
        await manager.install(pack(tmp_path, "good", permissions=[]), [])
        await manager.stop(GOOD)
        kept = manager.deno_root / GOOD / WEB_STORAGE
        kept.unlink()
        kept.mkdir()
        with pytest.raises(ExtensionError, match="cannot start") as refused:
            await manager.start(GOOD)
        assert refused.value.status == 502 and daemon.rows() == [(GOOD, "failed")]

    _run(tmp_path, deno, body)


def test_no_process_outlives_a_stop(tmp_path, deno):
    async def body(daemon, manager):
        await manager.install(pack(tmp_path, "good"), ["storage"])
        process = manager._running[GOOD].process
        await manager.stop(GOOD)
        assert process.returncode is not None
        with pytest.raises(ProcessLookupError):
            os.kill(process.pid, 0) if os.name != "nt" else process.kill()

    _run(tmp_path, deno, body)


def test_an_import_of_a_file_outside_the_package_is_refused(tmp_path, deno):
    secret = tmp_path / "secret.json"
    secret.write_text('{"token": "of another tool"}')
    main = f'import s from "{secret.as_uri()}" with {{ type: "json" }};\nimport {{ serve }} from "./dvl.ts";\n'
    main += "console.error(s.token);\nawait serve();\n"
    package = build(tmp_path, manifest(id="org.dvl.test.importer", permissions=[]), {
        "main.ts": main.encode(), "dvl.ts": SDK.read_bytes()})  # fmt: skip

    async def body(daemon, manager):
        with pytest.raises(ExtensionError, match="imports files that are not in its package") as refused:
            await manager.install(package, [])
        assert refused.value.code == "invalid_package"
        assert daemon.rows() == [] and daemon.files() == []

    _run(tmp_path, deno, body)


def test_a_running_extension_whose_files_are_gone_never_stops_the_daemon(tmp_path, deno):
    async def body(daemon, manager):
        await manager.install(pack(tmp_path, "good"), ["storage"])
        await manager.shutdown()
        shutil.rmtree(manager.code_root / GOOD)  # an antivirus quarantine, a partial copy
        restarted = daemon.new_manager()
        try:
            await restarted.startup()
            async with asyncio.timeout(10):  # it is tried three times
                while daemon.rows() != [(GOOD, "failed")]:
                    await asyncio.sleep(0.01)
            assert restarted.get(GOOD)["failure"]["reason"] == "cannot_start"
        finally:
            await restarted.shutdown()

    _run(tmp_path, deno, body)


def test_a_relative_data_folder_is_made_absolute(tmp_path, monkeypatch):
    monkeypatch.chdir(tmp_path)
    manager = ExtensionManager(open_database(None), Path("data"), None, lambda *a, **k: None)
    assert manager.code_root == tmp_path.resolve() / "data" / "extensions"
