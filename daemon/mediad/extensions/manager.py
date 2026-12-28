"""Install, start, stop and remove extensions while the daemon runs (ADR 0006 section 7, story #137).

`ExtensionManager` is owned by the app lifespan. Each extension is a Deno process (`runtime`), spoken to
through a `rpc.Channel`. Its code is copied to `extensions/<id>/` of the data folder and its own data
folder is `extension-data/<id>/`; what Deno writes for it is in `deno/<id>/`. Nothing is shared between
extensions, and the three folders are deleted with it. Every change of state is published as
`extension.changed` (ADR 0003, section 6). docs/daemon/extension-runtime.md explains it.
A running extension that fails is started again; at the third failure within 5 minutes it is left `failed`
(ADR 0006 section 6, #472).
The home-screen cards of the extensions that hold `widget` are kept by `widgets.WidgetBoard`.
"""

# The method `list` hides the built-in inside the class: Python 3.12 and 3.13 would evaluate `list[str]`
# on that method when the class is defined (the Docker image runs 3.12).
from __future__ import annotations

import asyncio
import contextlib
import hashlib
import json
import logging
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import time
import zipfile
from collections import defaultdict
from collections.abc import Awaitable, Callable
from datetime import UTC, datetime
from pathlib import Path
from typing import Literal
from urllib.parse import quote

from ..playback.player import Playback
from . import orphans, settings, widgets
from .manifest import ASSETS, MANIFEST, Manifest
from .package import validate_package
from .rpc import PROTOCOL_VERSION, Channel, ExtensionFailed, Method, Reason, RpcError
from .runtime import info_command, launch_command, outside_modules, prepare_deno_dir

log = logging.getLogger("mediad.extensions")

State = Literal["installed", "running", "stopped", "failed"]
STOP_GRACE = 2.0  # seconds `shutdown` has before the process is killed
# The first call includes Deno's start and the transpile of the code; a virus scan of a fresh binary
# took about 5 s on Windows, the timeout of the other calls.
INITIALIZE_TIMEOUT = 15.0
MAX_FAILURES = 3  # the third failure within FAILURE_WINDOW seconds leaves the extension `failed`
FAILURE_WINDOW = 5 * 60.0
# The methods that need no part of the daemon; `methods.daemon_methods` adds the library and the player.
METHODS = {"dvl.version": Method(None, lambda params: {"protocol": PROTOCOL_VERSION})}
# The events of /ws/events an extension is told about, and the permission for it (ADR 0006, note of #458).
PLAYBACK_EVENTS = {"playback.started", "playback.paused", "playback.resumed", "playback.stopped"}
PLAYBACK_READ = "playback.read"
STARTED_FIELDS = ("media_id", "title", "kind", "duration_ms")  # ADR 0006: the artwork is for the apps


class ExtensionError(Exception):
    """A request the manager refuses; `status` and `code` are those of the API answer (ADR 0003). `reason`:
    why the extension did not start, when that is what failed."""

    def __init__(self, status: int, code: str, message: str, reason: Reason = "cannot_start") -> None:
        super().__init__(message)
        self.status, self.code, self.reason = status, code, reason


class ExtensionManager:
    def __init__(
        self,
        db: sqlite3.Connection,
        folder: Path,
        deno: Path | None,
        publish: Callable[..., None],
        methods: dict[str, Method] = METHODS,
        running: Callable[[str], None] = lambda extension_id: None,  # told once an extension runs
        playing: Callable[[], Playback | None] = lambda: None,
        sleep: Callable[[float], Awaitable[None]] = asyncio.sleep,  # the clock of the widget refresh
        clock: Callable[[], float] = time.monotonic,  # the clock of the failures
    ) -> None:
        """`folder` is the daemon data folder; `deno` None means no runtime: nothing can start."""
        self._db, self._deno, self._publish, self._methods = db, deno, publish, methods
        self._on_running = running
        self._playing = playing  # what plays now, told to an extension that starts
        folder = folder.resolve()  # a relative MEDIAD_DB: the process runs in another working folder
        self.code_root, self.data_root, self.deno_root = (
            folder / "extensions",
            folder / "extension-data",
            folder / "deno",
        )
        self._running: dict[str, Channel] = {}
        # One install, start, stop or remove at a time for each extension: a slow one holds no other.
        self._locks: defaultdict[str, asyncio.Lock] = defaultdict(asyncio.Lock)
        self._clock = clock
        self._failures: dict[str, list[float]] = {}  # the times of the last failures; lost with the daemon
        self._restarts: dict[str, asyncio.Task] = {}  # the last start of each one by the daemon
        self._closing = False  # the daemon stops: nothing is started again
        self.widgets = widgets.WidgetBoard(self._render_widget, publish, sleep)

    # --- Reading ------------------------------------------------------------------------------

    def list(self) -> list[dict]:
        rows = self._db.execute("SELECT id, name, version, type, state FROM extension ORDER BY name, id").fetchall()
        return [
            {"id": i, "name": n, "version": v, "type": t, "state": s, "permissions": self._permissions(i),
             "failure": self._failure(i)}
            for i, n, v, t, s in rows
        ]  # fmt: skip

    def get(self, extension_id: str) -> dict:
        found = [e for e in self.list() if e["id"] == extension_id]
        if not found:
            raise ExtensionError(404, "not_found", "unknown extension")
        return found[0]

    def _failure(self, extension_id: str) -> dict | None:
        """Its last failure, also once it runs again; None when it never failed."""
        reason, detail, at = self._db.execute(
            "SELECT failure_reason, failure_detail, failed_at FROM extension WHERE id = ?", (extension_id,)
        ).fetchone()
        return None if reason is None else {"reason": reason, "detail": detail, "at": at}

    def _permissions(self, extension_id: str) -> list[str]:
        rows = self._db.execute(
            "SELECT permission FROM extension_permission WHERE extension_id = ? ORDER BY permission", (extension_id,)
        )
        return [p for (p,) in rows]

    def get_settings(self, extension_id: str) -> list[dict]:
        """The settings its manifest declares, in order, each with its `value` and its `default`."""
        self.get(extension_id)
        manifest = self._manifest(extension_id)
        values = settings.current(self._db, extension_id, manifest)
        return [{**s.model_dump(), "value": values[s.id], "default": settings.default(s)} for s in manifest.settings]

    def widget_list(self) -> list[dict]:
        """The cards of the running extensions that gave one, in the order of `list`. The path of an image
        becomes the address of its route."""
        items = []
        for extension in self.list():
            card = self.widgets.card(extension["id"])
            if card is None:
                continue
            blocks = [block.model_dump(exclude_none=True) for block in card.widget.blocks]
            for block in blocks:
                if "path" in block:
                    block["url"] = f"/extensions/{quote(extension['id'])}/{quote(block.pop('path'))}"
            items.append(
                {"extension_id": extension["id"], "name": extension["name"], "blocks": blocks,
                 "updated_at": card.updated_at, "stale": card.stale}
            )  # fmt: skip
        return items

    def asset(self, extension_id: str, name: str) -> Path:
        """The file of the image `assets/<name>` of an installed extension."""
        self.get(extension_id)
        found = widgets.asset(self._code(extension_id), ASSETS + name)
        if found is None:
            raise ExtensionError(404, "not_found", "the extension has no such image")
        return found

    async def inspect(self, package: Path) -> dict:
        """What the user must know before they install a package; nothing of it is kept nor run."""
        manifest = await asyncio.to_thread(validate_package, package)  # PackageError: 422 with every problem
        installed = self._db.execute("SELECT version FROM extension WHERE id = ?", (manifest.id,)).fetchone()
        shown = manifest.model_dump(include={"id", "name", "version", "author", "description", "type", "permissions"})
        digest = await asyncio.to_thread(_digest, package)
        return {**shown, "installed_version": installed[0] if installed else None, "sha256": digest}

    # --- Changing -----------------------------------------------------------------------------

    async def install(self, package: Path, accepted: list[str], sha256: str | None = None) -> dict:
        """Validate, copy, record, spawn and initialize; any failure leaves no row, no file and no process.

        `sha256` is the digest `inspect` gave, when the user accepted what it showed: another package is refused,
        even with the same permissions.
        """
        if sha256 is not None and await asyncio.to_thread(_digest, package) != sha256.lower():
            raise ExtensionError(422, "package_changed", "the package is not the one that was read: choose it again")
        manifest = await asyncio.to_thread(validate_package, package)  # PackageError: 422 with every problem
        if sorted(set(accepted)) != sorted(set(manifest.permissions)):
            # All of them or no installation (#142).
            raise ExtensionError(
                422, "permissions_not_accepted", "accept exactly the permissions the extension declares"
            )
        async with self._locks[manifest.id]:
            if self._db.execute("SELECT 1 FROM extension WHERE id = ?", (manifest.id,)).fetchone():
                raise ExtensionError(409, "conflict", f"{manifest.id} is already installed: remove it first")
            self._runtime()
            code = self.code_root / manifest.id
            await asyncio.to_thread(_extract, package, code)
            try:
                self._record(manifest, code)
            except Exception:
                shutil.rmtree(code, ignore_errors=True)
                raise
            try:
                await self._spawn(manifest.id)
            except ExtensionError:
                await asyncio.to_thread(self._delete_files, manifest.id)
                self._db.execute("DELETE FROM extension WHERE id = ?", (manifest.id,))
                self._publish("extension.changed", extension_id=manifest.id, state="removed")
                raise
            log.info("extension installed: %s %s", manifest.id, manifest.version)
        return self.get(manifest.id)

    async def start(self, extension_id: str) -> dict:
        """Start an extension the user stopped or that failed, once: a failure is told to the user, who decides."""
        async with self._locks[extension_id]:
            if self.get(extension_id)["state"] != "running":  # else it runs, or a restart is under way
                self._failures.pop(extension_id, None)
                self._runtime()
                try:
                    await self._spawn(extension_id)
                except ExtensionError as exc:
                    self._give_up(extension_id, exc.reason, str(exc))
                    raise
        return self.get(extension_id)

    async def stop(self, extension_id: str) -> dict:
        self._cancel_restart(extension_id)  # it may hold the lock: the stop does not wait for its end
        async with self._locks[extension_id]:
            self.get(extension_id)
            await self._stop_process(extension_id)
            self._set_state(extension_id, "stopped")
        return self.get(extension_id)

    async def remove(self, extension_id: str) -> None:
        self._cancel_restart(extension_id)
        async with self._locks[extension_id]:
            self.get(extension_id)
            await self._stop_process(extension_id)
            self._failures.pop(extension_id, None)
            # The row last: a removal cut short leaves the extension in the list, to be removed again.
            await asyncio.to_thread(self._delete_files, extension_id)
            self._db.execute("DELETE FROM extension WHERE id = ?", (extension_id,))
            self._publish("extension.changed", extension_id=extension_id, state="removed")
            log.info("extension removed: %s", extension_id)

    def change_settings(self, extension_id: str, changes: dict) -> list[dict]:
        """Save the values in `changes` (`None` gives the default back) and send every value to the extension
        if it runs. settings.SettingsRefused saves nothing. No await: a stop or a removal cannot come between."""
        self.get(extension_id)
        manifest = self._manifest(extension_id)
        before = settings.current(self._db, extension_id, manifest)
        settings.change(self._db, extension_id, manifest, changes)
        after = settings.current(self._db, extension_id, manifest)
        channel = self._running.get(extension_id)
        if after != before:
            log.info("extension %s: settings changed (%s)", extension_id, ", ".join(changes))
            if channel is not None:
                channel.notify("settings.changed", {"settings": after})
                self.widgets.refresh(extension_id)  # its card may show them
        return self.get_settings(extension_id)

    async def widget_action(self, extension_id: str, action_id: str) -> None:
        """Run an action of the card of an extension (`widget.action`), then ask it for its card again and
        return once it answered, so the card read next shows what the action changed."""
        self.get(extension_id)
        card = self.widgets.card(extension_id)
        if card is None or action_id not in card.widget.actions:
            raise ExtensionError(404, "not_found", "the widget of this extension has no such action")
        values = settings.current(self._db, extension_id, self._manifest(extension_id))
        await self.call(extension_id, "widget.action", {"id": action_id, "settings": values})
        await self.widgets.refreshed(extension_id)

    async def call(self, extension_id: str, method: str, params: dict | None = None):
        """Call a method of a running extension (the extension points of #139 go through here)."""
        channel = self._running.get(extension_id)
        if channel is None:
            raise ExtensionError(409, "conflict", f"{extension_id} is not running")
        try:
            return await channel.call(method, params)
        except (ExtensionFailed, RpcError) as exc:
            raise ExtensionError(502, "source_unreachable", f"{extension_id} did not answer {method}: {exc}") from None

    async def _render_widget(self, extension_id: str) -> widgets.Widget:
        """The card of a running extension (`widget.render`), checked; widgets.WidgetRefused otherwise."""
        try:
            code = self._code(extension_id)
            values = settings.current(self._db, extension_id, self._manifest(extension_id))
            result = await self.call(extension_id, "widget.render", {"settings": values})
        except ExtensionError as exc:
            raise widgets.WidgetRefused(str(exc)) from None
        return widgets.check(result, code)

    def listen(self, type_: str, fields: dict) -> None:
        """Pass a playback event on to the running extensions; never waits for one."""
        if type_ in PLAYBACK_EVENTS:
            if type_ == "playback.started":
                fields = {key: fields[key] for key in STARTED_FIELDS}
            for channel in self._running.values():
                channel.notify(type_, fields, PLAYBACK_READ)

    async def startup(self) -> None:
        """At daemon start, start again the extensions that were running, all at once; a failure of any
        kind concerns only that one, and counts. The app lifespan runs it in the background: the API never
        waits for it."""
        self._delete_orphan_caches()
        rows = self._db.execute("SELECT id FROM extension WHERE state = 'running'").fetchall()
        await asyncio.gather(*(self._restart(extension_id) for (extension_id,) in rows), return_exceptions=True)

    async def shutdown(self) -> None:
        """At daemon stop: stop the processes all at once, keep the states, so the running ones come back
        at the next start."""
        self._closing = True
        for extension_id in self._restarts:
            self._cancel_restart(extension_id)
        await asyncio.gather(*self._restarts.values(), return_exceptions=True)

        async def stop(extension_id: str) -> None:
            async with self._locks[extension_id]:
                await self._stop_process(extension_id)

        # Not only the running ones: the card of one that failed just before is still kept up to date.
        await asyncio.gather(*(stop(extension_id) for extension_id in list(self._locks)))

    # --- Inside -------------------------------------------------------------------------------

    def _runtime(self) -> Path:
        if self._deno is None:
            raise ExtensionError(
                503, "runtime_missing", "the Deno runtime is missing: set MEDIAD_DENO or run scripts/install_deno.py"
            )
        return self._deno

    def _record(self, manifest: Manifest, code: Path) -> None:
        now = datetime.now(UTC).isoformat()
        self._db.execute("BEGIN")
        try:
            self._db.execute(
                "INSERT INTO extension (id, name, version, type, api_version, author, path, state, installed_at) "
                "VALUES (?, ?, ?, ?, ?, ?, ?, 'installed', ?)",
                (manifest.id, manifest.name, manifest.version, manifest.type, manifest.api_version, manifest.author,
                 str(code), now),
            )  # fmt: skip
            self._db.executemany(
                "INSERT INTO extension_permission (extension_id, permission, granted_at) VALUES (?, ?, ?)",
                [(manifest.id, p, now) for p in manifest.permissions],
            )
            if manifest.type == "source" and "library.add" in manifest.permissions:
                # Its videos are a source of the library (#463), deleted with it by cascade.
                self._db.execute(
                    "INSERT INTO source (kind, url, name, content, extension_id) "
                    "VALUES ('extension', '', ?, 'movies', ?)",
                    (manifest.name, manifest.id),
                )
            self._db.execute("COMMIT")
        except BaseException:
            self._db.execute("ROLLBACK")
            raise
        self._publish("extension.changed", extension_id=manifest.id, state="installed")

    def _code(self, extension_id: str) -> Path:
        (path,) = self._db.execute("SELECT path FROM extension WHERE id = ?", (extension_id,)).fetchone()
        return Path(path)

    def _manifest(self, extension_id: str) -> Manifest:
        """The manifest of the installed version, read again from its files."""
        try:  # an antivirus quarantine, a partial copy of the data folder, stricter manifest rules
            return Manifest.model_validate_json((self._code(extension_id) / MANIFEST).read_bytes())
        except (OSError, ValueError):
            raise ExtensionError(
                502, "source_unreachable", "its files are missing or damaged: remove the extension, then install it"
            ) from None

    async def _spawn(self, extension_id: str) -> None:
        """Start the process, `initialize` it, then `running`; on failure it is killed, ExtensionError says why
        and the caller decides what follows."""
        code = self._code(extension_id)
        manifest = self._manifest(extension_id)
        permissions = self._permissions(extension_id)
        data, deno_dir = self.data_root / extension_id, self.deno_root / extension_id
        try:
            data.mkdir(parents=True, exist_ok=True)
            prepare_deno_dir(deno_dir, permissions)
        except OSError as exc:
            raise ExtensionError(502, "source_unreachable", f"the extension cannot start: {exc.strerror}") from None
        await self._check_imports(extension_id, code, code / manifest.entry, deno_dir)
        argv, env = launch_command(self._runtime(), code / manifest.entry, deno_dir, permissions)
        try:
            process = await asyncio.create_subprocess_exec(
                *argv,
                stdin=asyncio.subprocess.PIPE,
                stdout=asyncio.subprocess.PIPE,
                stderr=asyncio.subprocess.PIPE,
                env=env,
                cwd=data,
                limit=1024 * 1024 + 2,  # rpc.MAX_LINE and its line break: a longer line is a failure
                **orphans.spawn_options(),
            )
        except OSError as exc:
            raise ExtensionError(502, "source_unreachable", f"the extension cannot start: {exc.strerror}") from None
        orphans.tie(process.pid)
        failed = lambda reason, detail: self._failed(extension_id, reason, detail)  # noqa: E731
        channel = Channel(process, extension_id, permissions, self._methods, failed)
        sent = settings.current(self._db, extension_id, manifest)
        try:
            await channel.call(
                "initialize",
                {"protocol": PROTOCOL_VERSION, "permissions": permissions, "settings": sent},
                timeout=INITIALIZE_TIMEOUT,
            )
        except (ExtensionFailed, RpcError) as exc:
            detail = channel.failure or f"initialize answered an error ({exc})"
            await channel.close()
            message = f"the extension did not start: {detail}"
            raise ExtensionError(502, "source_unreachable", message, channel.failure_reason or "cannot_start") from None
        except BaseException:  # cancelled while it starts (the daemon stops): no process is left behind
            await channel.close()
            raise
        # No await between these lines: an event published while it initialized is in what plays now,
        # and every later one is queued behind it.
        self._running[extension_id] = channel
        if (now := settings.current(self._db, extension_id, manifest)) != sent:  # changed while it initialized
            channel.notify("settings.changed", {"settings": now})
        self._tell_what_plays(channel)
        self._set_state(extension_id, "running")
        log.info("extension started: %s", extension_id)
        self._on_running(extension_id)
        if widgets.PERMISSION in permissions:
            self.widgets.start(extension_id)

    def _tell_what_plays(self, channel: Channel) -> None:
        playback = self._playing()
        if playback is None or playback.kind is None:  # idle, or a player that only reports a position
            return
        started = playback.model_dump(include=set(STARTED_FIELDS))
        channel.notify("playback.started", started, PLAYBACK_READ)
        if not playback.playing:
            channel.notify("playback.paused", {"position_ms": playback.position_ms}, PLAYBACK_READ)

    async def _check_imports(self, extension_id: str, code: Path, entry: Path, deno_dir: Path) -> None:
        """Refuse a start whose code imports a file outside `code`: Deno loads a module without asking for
        the read permission, so `import s from "file:///.../secret.json"` would read any file of the user."""
        argv, env = info_command(self._runtime(), entry, deno_dir)
        try:
            process = await asyncio.create_subprocess_exec(
                *argv,
                stdin=asyncio.subprocess.DEVNULL,
                stdout=asyncio.subprocess.PIPE,
                stderr=asyncio.subprocess.DEVNULL,
                env=env,
                cwd=code,
                creationflags=subprocess.CREATE_NO_WINDOW if sys.platform == "win32" else 0,
            )
        except OSError as exc:
            raise ExtensionError(502, "source_unreachable", f"the extension cannot start: {exc.strerror}") from None
        try:
            out, _ = await asyncio.wait_for(process.communicate(), INITIALIZE_TIMEOUT)
            outside = outside_modules(json.loads(out), code, entry) if process.returncode == 0 else None
        except (TimeoutError, ValueError, AttributeError):
            outside = None
        finally:
            if process.returncode is None:
                process.kill()
                await process.wait()
        if outside is None:
            raise ExtensionError(502, "source_unreachable", "the code of the extension cannot be read by Deno")
        if outside:
            log.warning("extension %s imports %d files outside its folder: not started", extension_id, len(outside))
            raise ExtensionError(
                422, "invalid_package", "the extension imports files that are not in its package: it is not started"
            )

    def _failed(self, extension_id: str, reason: Reason, detail: str) -> None:
        """The process of a running extension broke (crash, timeout, oversized line)."""
        if self._running.pop(extension_id, None) is not None:
            self._count_failure(extension_id, reason, detail)

    def _count_failure(self, extension_id: str, reason: Reason, detail: str) -> None:
        """Start the extension again; at the MAX_FAILURES-th failure within FAILURE_WINDOW, give up.

        A restart changes no state and publishes nothing: the extension is still `running` for the clients,
        its card stays, stale until it answers again, and a call in between answers 409.
        """
        now = self._clock()
        failures = [t for t in self._failures.get(extension_id, []) if now - t < FAILURE_WINDOW] + [now]
        self._failures[extension_id] = failures
        if len(failures) >= MAX_FAILURES:
            self._give_up(extension_id, reason, detail)
            return
        self._keep_failure(extension_id, reason, detail)
        if not self._closing:
            log.warning("extension %s is started again (failure %d of %d)", extension_id, len(failures), MAX_FAILURES)
            self._restart(extension_id)

    def _restart(self, extension_id: str) -> asyncio.Task:
        """Start an extension without a request of the user; a stop or a removal cancels it."""

        async def restart() -> None:
            async with self._locks[extension_id]:
                try:
                    self._runtime()
                    await self._spawn(extension_id)
                except ExtensionError as exc:
                    log.warning("extension %s not started again: %s", extension_id, exc)
                    self._count_failure(extension_id, exc.reason, str(exc))
                except Exception as exc:
                    log.exception("extension %s not started again", extension_id)
                    self._count_failure(extension_id, "cannot_start", type(exc).__name__)

        self._restarts[extension_id] = task = asyncio.create_task(restart())
        return task

    def _cancel_restart(self, extension_id: str) -> None:
        if (restart := self._restarts.get(extension_id)) is not None:
            restart.cancel()

    def _keep_failure(self, extension_id: str, reason: Reason, detail: str) -> None:
        self._db.execute(
            "UPDATE extension SET failure_reason = ?, failure_detail = ?, failed_at = ? WHERE id = ?",
            (reason, detail, datetime.now(UTC).isoformat(), extension_id),
        )

    def _give_up(self, extension_id: str, reason: Reason, detail: str) -> None:
        """Leave the extension `failed`, with the reason, until the user starts it."""
        self._keep_failure(extension_id, reason, detail)
        self.widgets.stop(extension_id)
        self._set_state(extension_id, "failed")

    async def _stop_process(self, extension_id: str) -> None:
        """`shutdown`, then kill after STOP_GRACE seconds if the process is still there."""
        self._cancel_restart(extension_id)  # of a failure that came while this waited for the lock
        self.widgets.stop(extension_id)  # first: no call of its card while it stops
        channel = self._running.pop(extension_id, None)
        if channel is not None:
            await channel.stop(STOP_GRACE)
            log.info("extension stopped: %s", extension_id)

    def _set_state(self, extension_id: str, state: State) -> None:
        changed = self._db.execute(
            "UPDATE extension SET state = ? WHERE id = ? AND state != ?", (state, extension_id, state)
        ).rowcount
        if changed:
            failure = {"failure": self._failure(extension_id)} if state == "failed" else {}
            self._publish("extension.changed", extension_id=extension_id, state=state, **failure)

    def _delete_files(self, extension_id: str) -> None:
        for root in (self.code_root, self.data_root, self.deno_root):
            shutil.rmtree(root / extension_id, ignore_errors=True)

    def _delete_orphan_caches(self) -> None:
        """Delete what Deno wrote for extensions that are no longer installed: the content of `deno/` when all
        of them shared it (version 0.4.0), or a file in use during a removal. No await: nothing is installed
        in between."""
        installed = {i for (i,) in self._db.execute("SELECT id FROM extension")}
        for path in self.deno_root.glob("*"):
            if path.is_dir():
                if path.name not in installed:
                    shutil.rmtree(path, ignore_errors=True)
            else:
                with contextlib.suppress(OSError):
                    path.unlink()


def _digest(package: Path) -> str:
    """The SHA-256 of a package, in hexadecimal."""
    with package.open("rb") as file:
        return hashlib.file_digest(file, "sha256").hexdigest()


def _extract(package: Path, code: Path) -> None:
    """Copy the files of a validated package to `code`, through a temporary folder renamed at the end."""
    code.parent.mkdir(parents=True, exist_ok=True)
    temporary = Path(tempfile.mkdtemp(prefix=f".{code.name}.", dir=code.parent))
    try:
        with zipfile.ZipFile(package) as archive:
            for entry in archive.infolist():
                if entry.is_dir():
                    continue
                # The names were checked by validate_package: relative, no "..", no link.
                target = temporary.joinpath(*entry.filename.split("/"))
                target.parent.mkdir(parents=True, exist_ok=True)
                with archive.open(entry) as source, target.open("wb") as out:
                    shutil.copyfileobj(source, out)
        shutil.rmtree(code, ignore_errors=True)  # left by a crash during an earlier install: it has no row
        temporary.replace(code)
    except BaseException:
        shutil.rmtree(temporary, ignore_errors=True)
        raise
