"""HTTP API of the POC.

Every route but /health and /pair needs a Bearer token (ADR 0004, see auth.py).
"""

import asyncio
import ipaddress
import logging
import mimetypes
import os
import posixpath
import re
import secrets
import shutil
import tempfile
import time
from collections.abc import Callable, Coroutine, Iterable, Iterator
from contextlib import asynccontextmanager, contextmanager
from dataclasses import dataclass, replace
from datetime import UTC, datetime
from functools import partial
from pathlib import Path
from typing import Literal
from urllib.parse import quote, urlencode, urlparse

import httpx
from fastapi import BackgroundTasks, Depends, FastAPI, HTTPException, Request, Response, WebSocket
from pydantic import BaseModel, Field, SecretStr
from starlette.background import BackgroundTask
from starlette.requests import HTTPConnection
from starlette.responses import FileResponse, JSONResponse, StreamingResponse

from ..config import Settings
from ..db import open_database
from ..extensions.manager import ExtensionError, ExtensionManager
from ..extensions.methods import daemon_methods
from ..extensions.runtime import find_deno
from ..library import enrich, extension_metadata, extension_videos, images, local, music, tmdb
from ..library.catalogue import AudioRead, update_catalogue
from ..library.credentials import KEY_FILE, Credentials, Login, LoginUnreadable, load_key
from ..library.enrich import count_pending, enrich_source
from ..library.freshness import CHECK_EVERY, KEEP_AT_MOST, REFRESH_AFTER, stamp, utc_now
from ..library.index import apply_scan
from ..library.local import LocalError
from ..library.paths import clean_relative_path
from ..library.recognize import is_video
from ..library.subtitles import MAX_SUBTITLE_BYTES, apply_subtitles, is_subtitle
from ..library.webdav import Entry, LoginRefused, NotAShare, ShareUnreachable, WebDavError, fingerprint, list_dir, walk
from ..playback.events import EventHub
from ..playback.player import (
    CommandRefused,
    Playback,
    PlayerChannel,
    Queue,
    SeekRequest,
    TrackId,
    Volume,
    VolumeRequest,
)
from ..profiles.parental import location_allowed, path_allowed
from ..profiles.progress import ProgressRecorder
from . import mdns
from .attempts import TooManyAttempts
from .auth import CODE_TTL, Auth, refuse
from .catalogue import add_catalogue_routes, artwork_of
from .errors import ApiError, install_error_codes
from .extensions import add_extension_routes
from .mdns import Registrar, ZeroconfRegistrar
from .profiles import add_profile_routes, current_profile_id

# Major version of the API (ADR 0003, section 5): in GET /health, the OpenAPI info and the mDNS TXT record.
API_VERSION = 1
TIMEOUT = httpx.Timeout(10.0)
MB = 1024 * 1024
log = logging.getLogger("mediad")  # events only: never a token, a code, a source login or a media path
_RANGE = re.compile(r"bytes=\d*-\d*")  # one range only; anything else is not forwarded
# The code and the fixed detail of each way a share can fail its connection check (POST /sources/check and
# POST /sources). Never the error text: it holds the share address and an OS message in the system's language.
SHARE_CHECK_ERRORS = {
    ShareUnreachable: ("source_unreachable", "the share cannot be reached"),
    LoginRefused: ("share_login_refused", "the share refused the login"),
    NotAShare: ("not_a_share", "the address answers, but not as a WebDAV share folder"),
}
# The key of the data folder cannot decrypt the login of a share (another machine, a new key): ADR 0008.
LOGIN_LOST = "the login of this share cannot be read on this machine: remove the source and add it again with its login"


SourceKind = Literal["local", "webdav"]
# What the user says the source holds; recognition still reads each file name (movie or episode).
SourceContent = Literal["movies", "series", "mixed"]


class SourceIn(BaseModel):
    kind: SourceKind
    url: str  # a folder of this machine (local) or a share URL (webdav)
    name: str = Field(min_length=1, max_length=64)
    content: SourceContent
    username: str | None = Field(default=None, repr=False)  # a secret too (ADR 0008)
    password: SecretStr | None = None  # its repr is '**********', so a log or an error cannot show it

    def login(self) -> Login | None:
        """The login of a share, None without a user name: what the check sends and what is saved."""
        return Login(self.username, self.password or SecretStr("")) if self.username else None


def checked_location(source: SourceIn) -> str:
    """The url to save for `source`, or HTTPException 422. Reads the disk for a local folder: not on the event loop."""
    if source.kind == "webdav":
        url = source.url.strip().rstrip("/")  # one spelling per share: " http://nas/m/ " is saved as "http://nas/m"
        parsed = urlparse(url)
        if parsed.scheme not in ("http", "https") or not parsed.hostname:
            raise HTTPException(422, "url must start with http:// or https://")
        if parsed.username or parsed.password:
            # The URL is echoed in lists and error messages, so it must never carry a secret.
            raise HTTPException(422, "put the login in username and password, not in the url")
        if source.password and not source.username:  # it would be dropped, and the share refuse an empty login
            raise HTTPException(422, "a password needs a user name")
        return url
    if source.username or source.password:
        raise HTTPException(422, "a local folder takes no login")
    folder = Path(source.url)
    if not folder.is_absolute():  # "C:Films" and "\Films" are relative on Windows too
        raise HTTPException(422, "url must be the absolute path of a folder")
    try:
        os.scandir(folder).close()
    except OSError:
        raise HTTPException(422, "this folder does not exist or cannot be read") from None
    return str(folder)  # one spelling per folder: "C:/Films/" is saved as "C:\Films"


class PlayRequest(BaseModel):
    url: str = Field(min_length=1)  # an http URL or a file path the player can open
    title: str


class AudioTrackRequest(BaseModel):
    id: TrackId  # an `id` of the `playback.tracks` event


class SubtitlesRequest(BaseModel):
    id: TrackId | None  # required: null turns the subtitles off


class KeyRequest(BaseModel):
    """A key of the remote on the phone (ADR 0003, section 8)."""

    key: Literal["up", "down", "left", "right", "ok", "back", "home", "play_pause"]


class PairRequest(BaseModel):
    code: str
    device_name: str = Field(min_length=1, max_length=64)


# Response models: they put the answers in the OpenAPI schema, so the generated Dart client is typed.
class Health(BaseModel):
    status: str
    # Defaults: a client built later can read an older daemon, which had neither field.
    api_version: int = API_VERSION  # a client of another major version asks the user to update
    daemon_id: str | None = None  # the `id` of the mDNS TXT record, for a phone that typed the address


class PairingCode(BaseModel):
    code: str
    expires_in: int
    pairing_uri: str | None  # content of the QR code (ADR 0004); None when no phone can reach the daemon


class Paired(BaseModel):
    device_id: str
    token: str


class DeviceOut(BaseModel):
    id: str
    name: str


class SourceOut(BaseModel):
    id: str
    kind: Literal["local", "webdav", "extension"]  # "extension": created and removed with a `source` extension
    url: str
    name: str
    content: SourceContent
    last_scan_at: str | None  # end of the last complete index, ISO 8601 UTC


class EnrichmentProgress(BaseModel):
    """The TMDB enrichment that follows each index run (docs/daemon/enrichment.md)."""

    state: Literal["idle", "running", "done", "no_token", "token_refused", "unavailable", "failed"] = "idle"
    matched: int = 0  # lookups of this run that found the item, on TMDB or by an extension
    not_found: int = 0
    left: int = 0  # lookups still to do: the next run asks them


class IndexProgress(BaseModel):
    state: Literal["idle", "running", "done", "failed"] = "idle"
    found: int = 0  # video and audio files seen so far by the walk
    added: int = 0
    modified: int = 0
    deleted: int = 0
    renamed: int = 0
    to_review: int = 0  # files of the source that no rule recognised (flag media.to_review)
    error: str | None = None
    enrichment: EnrichmentProgress = Field(default_factory=EnrichmentProgress)


@dataclass(frozen=True)
class SourceReader:
    """How an index run reads one source: its files, and for one file its fingerprint and its tags."""

    files: Iterable[Entry]
    fingerprint: Callable[[Entry], str | None]
    tags: Callable[[Entry], tuple[music.TrackInfo | None, music.Cover | None]]


class Folder(BaseModel):
    name: str
    path: str  # absolute, ready to be listed again or saved as a local source


class FolderList(BaseModel):
    path: str | None  # None for the list of roots
    parent: str | None  # None at a root: list the roots instead
    folders: list[Folder]


class Sent(BaseModel):
    status: str


class PlayerStatus(BaseModel):
    connected: bool
    state: Playback | None
    volume: Volume | None = None  # defaults: a client built later can read an older daemon
    queue: Queue = Field(default_factory=Queue)


def private_files(db_path: Path | None) -> Callable[[Path], bool]:
    """Whether a resolved file is the key, the database or one of its side files (`-wal`, `.bak`...)."""
    if db_path is None:
        return lambda file: False
    folder = db_path.parent.resolve()
    names = (KEY_FILE.casefold(), db_path.name.casefold(), db_path.resolve().name.casefold())

    def private(file: Path) -> bool:
        name = file.name.casefold()  # Windows folders ignore case
        return file.parent == folder and (name == names[0] or name.startswith(names[1:]))

    return private


def create_app(
    local_token: str,
    tmdb_token: str | None = None,
    webdav_transport: httpx.BaseTransport | None = None,
    tmdb_transport: httpx.BaseTransport | None = None,
    tmdb_language: str = tmdb.LANGUAGE,
    registrar: Registrar | None = None,
    clock: Callable[[], float] = time.monotonic,
    db_path: Path | None = None,
    host: str | None = "127.0.0.1",  # None: no QR code, the daemon does not know the address phones reach
    port: int = 8000,
    image_cache_bytes: int = Settings.image_cache_mb * MB,
    deno: Path | None = None,  # MEDIAD_DENO; None: next to mediad, else daemon/bin (extensions/runtime.py)
    wall_clock: Callable[[], datetime] = utc_now,  # the dates of the TMDB data (ADR 0011)
) -> FastAPI:
    """The API; the database at `db_path` is created or migrated here (in memory when None).

    The image cache is the folder `cache/images/` next to the database; in memory, no image is kept.
    """
    db = open_database(db_path)
    image_folder = images.folder_of(db_path) if db_path else None
    if image_folder:
        image_folder.mkdir(parents=True, exist_ok=True)
        images.evict(db, image_folder, image_cache_bytes)  # the cap may have been lowered
    auth = Auth(local_token, clock, db)
    credentials = Credentials(load_key(db_path.parent if db_path else None))  # next to the database (ADR 0008)
    private = private_files(db_path)
    daemon_id = db.execute("SELECT id FROM daemon").fetchone()[0]  # created by migration 0010

    async def any_token(conn: HTTPConnection) -> None:
        if auth.role(conn) is None:
            raise refuse(conn, 401)

    async def local_only(conn: HTTPConnection) -> None:
        role = auth.role(conn)
        if role != "local":
            raise refuse(conn, 401 if role is None else 403)

    @asynccontextmanager
    async def lifespan(_: FastAPI):
        if registrar:
            await registrar.register({"api": str(API_VERSION), "id": daemon_id})
        # The extensions that were running before the stop, in the background: /health never waits for them.
        starting = asyncio.create_task(extensions.startup())
        fresh = asyncio.create_task(keep_fresh())  # the TMDB data, at startup then every day (ADR 0011)
        try:
            yield
        finally:
            if registrar:  # first: the desktop app kills the daemon 3 s after asking it to stop
                await registrar.unregister()
            for task in [starting, fresh, *tasks]:
                task.cancel()
            await asyncio.gather(starting, fresh, *tasks, return_exceptions=True)
            await extensions.shutdown()
            db.close()
            if not db_path:  # in memory: the extension folders were temporary too
                shutil.rmtree(data_folder, ignore_errors=True)

    # operationId = function name, so the generated Dart methods are called health(), scan()...
    # No built-in docs pages: they would be open. The schema is served below, behind a token.
    app = FastAPI(
        title="mediad (POC)",
        version=str(API_VERSION),
        lifespan=lifespan,
        generate_unique_id_function=lambda route: route.name,
        openapi_url=None,
        docs_url=None,
        redoc_url=None,
    )
    install_error_codes(app)

    @app.exception_handler(CommandRefused)
    async def refused(request: Request, exc: CommandRefused) -> JSONResponse:
        return JSONResponse({"detail": str(exc), "code": exc.code}, status_code=409)

    add_catalogue_routes(app, db, any_token, image_folder)
    events = EventHub(lambda: {**player.snapshot(), "profile_id": current_profile_id(db)})
    add_profile_routes(app, db, any_token, local_only, events.publish, clock)
    progress = ProgressRecorder(db, clock)

    def publish(type_: str, **fields) -> None:
        # Saved first: a client that reads the progress when it hears `playback.stopped` finds it.
        progress.listen(type_, fields)
        events.publish(type_, **fields)
        extensions.listen(type_, fields)  # queued, never waited for

    player = PlayerChannel(publish, partial(artwork_of, db))
    # Extensions live in the data folder next to the database; in memory, in a temporary folder.
    data_folder = db_path.parent if db_path else Path(tempfile.mkdtemp(prefix="mediad-"))
    extensions = ExtensionManager(
        db,
        data_folder,
        find_deno(deno),
        events.publish,
        daemon_methods(db, player),
        playing=lambda: player.playback,
        running=lambda extension_id: extension_runs(extension_id),
    )
    add_extension_routes(app, extensions, any_token, local_only)
    indexing: dict[str, IndexProgress] = {}  # shortcut: lost at restart, the next index starts again
    enrich_again: set[str] = set()  # sources indexed again while their enrichment was running
    # Downloads and eviction work on the whole image table, not on one source: one run at a time.
    image_lock = asyncio.Lock()
    tasks: set[asyncio.Task] = set()  # what an extension that starts leads to, outside any request
    # The sources TMDB is asked for: not those of the extensions, which give the details of their videos.
    own_sources = "SELECT CAST(id AS TEXT) FROM source WHERE kind != 'extension'"

    def in_background(work: Coroutine) -> None:
        task = asyncio.create_task(work)
        tasks.add(task)
        task.add_done_callback(tasks.discard)

    def extension_runs(extension_id: str) -> None:
        first_listing(extension_id)
        if extension_metadata.ask_again(db, extension_id):
            in_background(enrich_all())

    async def enrich_all() -> None:
        """Ask for the pending titles of every source, one source after the other (#465)."""
        for (source_id,) in db.execute(own_sources).fetchall():
            if count_pending(db, source_id):  # 0 too when the source was removed meanwhile
                indexing.setdefault(source_id, IndexProgress())
                await run_enrichment(source_id)

    def first_listing(extension_id: str) -> None:
        """Index the source of an extension that starts, if it was never listed completely (#463)."""
        row = db.execute(
            "SELECT CAST(id AS TEXT) FROM source WHERE extension_id = ? AND last_scan_at IS NULL", (extension_id,)
        ).fetchone()
        if row is None or indexing.get(row[0], IndexProgress()).state == "running":
            return
        indexing[row[0]] = IndexProgress(state="running")
        in_background(run_index(get_source(row[0])))

    async def list_videos(source_id: str, progress: IndexProgress) -> None:
        """The index run of an extension source: its videos from `source.list`, then their posters.

        TMDB is not asked: the extension gives the details, and the licence is its own.
        """
        (extension_id,) = db.execute("SELECT extension_id FROM source WHERE id = ?", (source_id,)).fetchone()
        try:
            videos = await extension_videos.listing(
                partial(extensions.call, extension_id, "source.list"),
                extension_id,
                extensions.get(extension_id)["permissions"],
                lambda found: setattr(progress, "found", found),
            )
            # Written after an await: the extension may be gone, and its source id given to another one.
            if not db.execute(
                "SELECT 1 FROM source WHERE id = ? AND extension_id = ?", (source_id, extension_id)
            ).fetchone():
                progress.state, progress.error = "failed", "the extension was removed"
                return
            changes = extension_videos.save(db, source_id, videos)
        except (ExtensionError, extension_videos.BadListing) as exc:  # nothing is added or removed
            log.warning("index %s: %s", source_id, exc)
            progress.state, progress.error = "failed", str(exc)
            return
        except Exception:
            log.exception("index %s failed", source_id)
            progress.state, progress.error = "failed", "internal error"
            return
        db.execute("UPDATE source SET last_scan_at = ? WHERE id = ?", (datetime.now(UTC).isoformat(), source_id))
        progress.added, progress.modified, progress.deleted = changes.added, changes.modified, changes.deleted
        progress.state = "done"
        log.info("index %s: %d videos, %s", source_id, len(videos), changes)
        if image_folder:
            with httpx.Client(timeout=TIMEOUT, transport=tmdb_transport) as http:
                async with image_lock:
                    await images.download(db, http, image_folder, image_cache_bytes, wall_clock())
                    images.evict(db, image_folder, image_cache_bytes)

    async def run_enrichment(source_id: str) -> None:
        """Ask TMDB, then the metadata extensions, for what the index run found; a run that is already going
        takes it in turn."""
        progress = indexing[source_id].enrichment
        if progress.state == "running":
            enrich_again.add(source_id)
            return
        if not tmdb_token and not extension_metadata.providers(db):  # the library stays usable without metadata
            progress.state, progress.left = "no_token", count_pending(db, source_id)
            return
        with httpx.Client(timeout=TIMEOUT, transport=tmdb_transport) as http:
            api = tmdb.Tmdb(http, tmdb_token, tmdb_language) if tmdb_token else None
            ask_extensions = partial(extension_metadata.find, db, extensions.call, tmdb_language)
            while (current := indexing.get(source_id)) is not None:  # None: the source was removed
                progress = current.enrichment = EnrichmentProgress(state="running")
                outcome = "failed"  # published once the images are there too: a client then reads the library again
                moment = wall_clock()
                try:
                    old = stamp(moment - REFRESH_AFTER) if api else ""  # without TMDB nothing is refreshed
                    await enrich_source(db, source_id, api, ask_extensions, progress, stamp(moment), old)
                    outcome = "done" if api else "no_token"  # what is left waits for TMDB
                except tmdb.TokenRefused:  # every lookup would be refused too: the items wait for a good token
                    outcome = "token_refused"
                    log.warning(
                        "enrichment %s stopped: TMDB refused the token; a newer DVL, or a valid TMDB_READ_TOKEN, "
                        "is needed",
                        source_id,
                    )
                except tmdb.TmdbUnavailable as exc:  # stop asking: the items wait for the next run
                    outcome = "unavailable"
                    log.warning("enrichment %s stopped: %s", source_id, exc)
                except Exception:
                    log.exception("enrichment %s failed", source_id)
                try:
                    if image_folder:
                        # Images are asked only from a provider that answered; a failed download fails nothing.
                        # A second source waits here, then finds the files the first one fetched.
                        async with image_lock:
                            if outcome in ("done", "no_token"):
                                downloaded = await images.download(db, http, image_folder, image_cache_bytes, moment)
                                if api and not downloaded:
                                    outcome = "unavailable"
                            images.evict(db, image_folder, image_cache_bytes)
                except Exception:
                    log.exception("images of the enrichment %s failed", source_id)
                    outcome = "failed"
                progress.state = outcome
                log.info(
                    "enrichment %s: %d matched, %d not found, %d left, %s",
                    source_id, progress.matched, progress.not_found, progress.left, progress.state,
                )  # fmt: skip
                if source_id not in enrich_again:
                    return
                enrich_again.discard(source_id)

    def expire_old() -> None:
        """Delete the TMDB data and image files that could not be refreshed within 6 months (ADR 0011)."""
        before = stamp(wall_clock() - KEEP_AT_MOST)
        rows = enrich.expire(db, before)
        files = images.expire(db, image_folder, before) if image_folder else 0
        if rows or files:
            log.info("TMDB data older than 6 months deleted: %d rows, %d images", rows, files)

    async def keep_fresh() -> None:
        """At startup, then every day: delete what is too old, then ask TMDB for what is old or still to ask,
        and the image host for the images of a source that are old or were deleted.

        A source being indexed is left out: its index starts its enrichment when it ends. So is the source
        of an extension, which gives the details of its videos itself (#463).
        """
        # shortcut: an image the host refuses, or that a full cache leaves out, stays due: its source then
        # gets a run every day, which asks TMDB nothing more and the image host at most for that image.
        while True:
            try:
                expire_old()
                old = stamp(wall_clock() - REFRESH_AFTER)
                for (source_id,) in db.execute(own_sources).fetchall():
                    running = indexing.get(source_id, IndexProgress()).state == "running"
                    due = count_pending(db, source_id, old) or (
                        image_folder and enrich.count_stale_images(db, source_id, old)
                    )
                    if tmdb_token and not running and due:
                        indexing.setdefault(source_id, IndexProgress())
                        await run_enrichment(source_id)
            except Exception:
                log.exception("the daily check of the TMDB data failed")
            await asyncio.sleep(CHECK_EVERY.total_seconds())

    # The routes that touch `db` are async: the database stays on the event loop thread.

    def get_source(source_id: str) -> SourceOut:
        row = db.execute(
            "SELECT CAST(id AS TEXT), kind, url, name, content, last_scan_at FROM source WHERE id = ?", (source_id,)
        ).fetchone()
        if row is None:
            raise HTTPException(404, "unknown source")
        # The id comes back from the database, so "1" and "01" are the same key in `indexing`.
        return SourceOut(**dict(zip(SourceOut.model_fields, row, strict=True)))

    def login_of(source: SourceOut) -> tuple[str, str] | None:
        """The httpx `auth` of a share (None without a login), or LoginUnreadable. On the event loop thread."""
        (ref,) = db.execute("SELECT credential_ref FROM source WHERE id = ?", (source.id,)).fetchone()
        return None if ref is None else credentials.decrypt(ref).httpx_auth()

    @contextmanager
    def read_source(source: SourceOut, login: tuple[str, str] | None, errors: list[str]) -> Iterator[SourceReader]:
        """The files of `source` (skipped folders go to `errors`), and how to fingerprint one and read its tags."""
        if source.kind == "local":

            def local_tags(e: Entry) -> tuple[music.TrackInfo | None, music.Cover | None]:
                try:
                    file = local.resolve(source.url, e.path)
                except OSError as exc:
                    raise music.ReadFailed(type(exc).__name__) from None
                return music.read_local(file) if file else (None, None)

            yield SourceReader(local.walk(source.url, errors), partial(local.fingerprint, source.url), local_tags)
            return
        with httpx.Client(auth=login, timeout=TIMEOUT, transport=webdav_transport) as dav:
            yield SourceReader(
                walk(dav, source.url, errors=errors),
                partial(fingerprint, dav, source.url),
                lambda e: music.read_remote(dav, source.url, e.path, e.size),
            )

    def checked_source(source: SourceIn) -> str:
        """checked_location, then, for a share, one PROPFIND with its login: the url to save, or an ApiError.

        Reads the disk or the network: never on the event loop.
        """
        url = checked_location(source)
        if source.kind == "webdav":
            login = source.login()
            auth = None if login is None else login.httpx_auth()
            with httpx.Client(auth=auth, timeout=TIMEOUT, transport=webdav_transport) as dav:
                try:
                    list_dir(dav, url)
                except WebDavError as exc:
                    code, detail = SHARE_CHECK_ERRORS[type(exc)]
                    log.info("share check failed: %s", code)  # never the url: it may name the user's NAS
                    raise ApiError(502, detail, code) from None
        return url

    def begin_index(source: SourceOut, background: BackgroundTasks) -> IndexProgress:
        if indexing.get(source.id, IndexProgress()).state == "running":
            raise HTTPException(409, "this source is already being indexed")
        previous = indexing.get(source.id, IndexProgress())
        indexing[source.id] = IndexProgress(state="running", enrichment=previous.enrichment)
        background.add_task(run_index, source)
        return indexing[source.id]

    async def run_index(source: SourceOut) -> None:
        source_id = source.id
        progress = indexing[source_id]
        if source.kind == "extension":
            await list_videos(source_id, progress)
            return
        entries, errors = [], []
        audio: dict[str, AudioRead] = {}  # tags read by this run, by path
        subtitles: list[str] = []
        folders: set[str] = set()  # the folders the walk read, for the subtitles of an incomplete walk
        known = {
            path: (size, mtime, status, print_, recognized)
            for path, size, mtime, status, print_, recognized in db.execute(
                "SELECT path, size, mtime, status, fingerprint, recognized_path FROM media WHERE source_id = ?",
                (source_id,),
            )
        }

        def read_audio(reader: SourceReader, e: Entry) -> AudioRead:
            """The tags of an audio file and its saved cover; a file that cannot be read now is marked so."""
            try:
                tags, cover = reader.tags(e)
            except music.ReadFailed as exc:  # never the path: only the source id and the error class
                log.info("index %s: an audio file cannot be read now, kept for the next run (%s)", source_id, exc)
                return AudioRead(None, read=False)
            saved = None
            if cover and image_folder:
                try:
                    saved = images.save_embedded(image_folder, cover.data, cover.suffix)
                except OSError as exc:  # a full disk, for example: the track goes on without its cover
                    log.warning("index %s: a cover cannot be saved (%s)", source_id, type(exc).__name__)
            return AudioRead(tags, saved)

        def walk_source(login: tuple[str, str] | None) -> None:
            with read_source(source, login, errors) as reader:
                for e in reader.files:
                    folders.add(posixpath.dirname(e.path))
                    if is_subtitle(e.path):
                        if e.size <= MAX_SUBTITLE_BYTES:
                            subtitles.append(e.path)
                        continue
                    if not (is_video(e.path) or music.is_audio(e.path)):
                        continue
                    row = known.get(e.path)
                    changed = row is None or row[:3] != (e.size, e.mtime, "ok")
                    # Only new, changed or not yet fingerprinted files cost two reads of the file.
                    if changed or row[3] is None:
                        e = replace(e, fingerprint=reader.fingerprint(e))
                    # Tags too: a new, changed or not yet catalogued audio file (a few blocks on a share).
                    if music.is_audio(e.path) and (changed or row[4] != e.path):
                        audio[e.path] = read_audio(reader, e)
                    entries.append(e)
                    progress.found += 1

        try:
            try:
                # The login is read here: the database stays on the event loop thread.
                await asyncio.to_thread(walk_source, login_of(source))
                changes = apply_scan(db, source_id, entries, complete=not errors)
                linked = apply_subtitles(db, source_id, subtitles, folders if errors else None)
                if not errors:
                    now = datetime.now(UTC).isoformat()
                    db.execute("UPDATE source SET last_scan_at = ? WHERE id = ?", (now, source_id))
            except (WebDavError, LocalError) as exc:
                progress.state, progress.error = "failed", str(exc)
                return
            except LoginUnreadable:
                log.warning("index %s: the stored login cannot be decrypted", source_id)
                progress.state, progress.error = "failed", LOGIN_LOST
                return
            except Exception:
                log.exception("index %s failed", source_id)
                progress.state, progress.error = "failed", "internal error"
                return
            progress.added, progress.modified, progress.deleted = changes.added, changes.modified, changes.deleted
            progress.renamed = changes.renamed
            try:  # the files are indexed even when their recognition fails; the next run retries it
                update_catalogue(db, source_id, audio)
            except Exception:
                log.exception("catalogue %s failed", source_id)
                progress.state, progress.error = "failed", "recognition failed"
                return
        finally:  # a cover saved by this run that no image row took: no album, or a failed run
            if image_folder:
                images.drop_unlinked(db, image_folder, [read.cover for read in audio.values() if read.cover])
        progress.to_review = db.execute(
            "SELECT count(*) FROM media WHERE source_id = ? AND status = 'ok' AND to_review = 1", (source_id,)
        ).fetchone()[0]
        progress.error = f"{len(errors)} folders skipped" if errors else None
        progress.state = "done"
        log.info(
            "index %s: %d files, %d subtitle files, %s, %d skipped folders",
            source_id, len(entries), linked, changes, len(errors),
        )  # fmt: skip
        await run_enrichment(source_id)  # after the index is done: a client never waits for TMDB

    @app.get("/openapi.json", include_in_schema=False, dependencies=[Depends(any_token)])
    def openapi_schema() -> dict:
        return app.openapi()

    @app.get("/health", tags=["health"])
    def health() -> Health:
        return {"status": "ok", "api_version": API_VERSION, "daemon_id": daemon_id}

    @app.post("/pairing", dependencies=[Depends(local_only)], tags=["pairing"])
    async def start_pairing() -> PairingCode:
        code = auth.new_code()
        uri = None
        if host is not None:
            try:  # per request (the network may change), off the event loop: a name lookup can be slow
                address = await asyncio.to_thread(mdns.advertised_address, host)
            except OSError:  # an IPv6 bind such as "::" (the lookup is IPv4 only) or an unknown name
                address = None
            if address and not ipaddress.ip_address(address).is_loopback:
                uri = f"mediad://pair?{urlencode({'v': 1, 'host': address, 'port': port, 'code': code})}"
        log.info("pairing code issued, valid %d s, %s", CODE_TTL, "with a QR code" if uri else "no QR code")
        return {"code": code, "expires_in": CODE_TTL, "pairing_uri": uri}

    @app.post("/pair", tags=["pairing"])
    async def pair(request: PairRequest, conn: HTTPConnection) -> Paired:
        ip = conn.client.host if conn.client else "?"
        try:
            paired = auth.pair(request.code, request.device_name, ip)
        except TooManyAttempts as exc:
            log.warning("pairing blocked for %s: too many wrong codes, retry in %d s", ip, exc.retry_after)
            raise HTTPException(429, str(exc), headers={"Retry-After": str(exc.retry_after)}) from exc
        if paired is None:
            log.warning("pairing refused for %r from %s: wrong, expired or unavailable code", request.device_name, ip)
            raise HTTPException(401, "wrong, expired or unavailable code")
        device, token = paired
        log.info("device paired: %s %r from %s", device.id, device.name, ip)
        return {"device_id": device.id, "token": token}

    @app.get("/devices", dependencies=[Depends(local_only)], tags=["devices"])
    async def list_devices() -> list[DeviceOut]:
        return [{"id": d.id, "name": d.name} for d in auth.devices.values()]

    @app.delete("/devices/{device_id}", status_code=204, dependencies=[Depends(local_only)], tags=["devices"])
    async def revoke_device(device_id: str) -> Response:
        device = auth.revoke(device_id)
        if device is None:
            raise HTTPException(404, "unknown device")
        events.close_device(device.id)
        log.info("device revoked: %s %r", device.id, device.name)
        return Response(status_code=204)

    @app.post("/sources", status_code=201, dependencies=[Depends(local_only)], tags=["sources"])
    async def add_source(source: SourceIn, background: BackgroundTasks) -> SourceOut:
        # A sleeping network drive can take the OS timeout to answer: never on the event loop.
        url = await asyncio.to_thread(checked_source, source)  # a share that fails its check is not saved
        login = source.login()
        ref = None if login is None else credentials.encrypt(login)
        (source_id,) = db.execute(
            "INSERT INTO source (kind, url, name, content, credential_ref) VALUES (?, ?, ?, ?, ?)"
            " RETURNING CAST(id AS TEXT)",
            (source.kind, url, source.name, source.content, ref),
        ).fetchone()
        log.info("source added: %s (%s)", source_id, source.kind)
        saved = get_source(source_id)
        begin_index(saved, background)  # follow it with GET /sources/{id}/index
        return saved

    @app.post("/sources/check", status_code=204, dependencies=[Depends(local_only)], tags=["sources"])
    async def check_source(source: SourceIn) -> Response:
        """Check a source before saving it: `204`, or the error `POST /sources` would answer."""
        await asyncio.to_thread(checked_source, source)
        return Response(status_code=204)

    @app.get("/sources", dependencies=[Depends(any_token)], tags=["sources"])
    async def list_sources() -> list[SourceOut]:
        return [get_source(i) for (i,) in db.execute("SELECT id FROM source ORDER BY id").fetchall()]

    @app.delete("/sources/{source_id}", status_code=204, dependencies=[Depends(local_only)], tags=["sources"])
    async def delete_source(source_id: str) -> Response:
        source = get_source(source_id)
        if source.kind == "extension":
            raise HTTPException(409, "this source belongs to an extension: remove the extension")
        if indexing.get(source.id, IndexProgress()).state == "running":
            raise HTTPException(409, "this source is being indexed: remove it once the index is done")
        # Its media go too (ON DELETE CASCADE), and its encrypted login with the row.
        db.execute("DELETE FROM source WHERE id = ?", (source.id,))
        indexing.pop(source.id, None)
        log.info("source removed: %s", source.id)
        return Response(status_code=204)

    @app.post("/sources/{source_id}/index", status_code=202, dependencies=[Depends(any_token)], tags=["sources"])
    async def start_index(source_id: str, background: BackgroundTasks) -> IndexProgress:
        return begin_index(get_source(source_id), background)

    @app.get("/sources/{source_id}/index", dependencies=[Depends(any_token)], tags=["sources"])
    async def index_progress(source_id: str) -> IndexProgress:
        source = get_source(source_id)
        if source.id in indexing:
            return indexing[source.id]
        progress = IndexProgress()  # no run since the daemon started
        if not tmdb_token:  # known without a run, unlike the other states
            progress.enrichment = EnrichmentProgress(state="no_token", left=count_pending(db, source.id))
        return progress

    @app.get("/folders", dependencies=[Depends(local_only)], tags=["sources"])
    def list_folders(path: str | None = None) -> FolderList:
        """The sub folders of `path` (an absolute folder of this machine), or the roots without `path`."""
        if path is None:
            return {"path": None, "parent": None, "folders": [{"name": r, "path": r} for r in local.roots()]}
        folder = Path(path)
        if not folder.is_absolute():
            raise HTTPException(400, "path must be absolute")
        try:
            found = local.subfolders(folder)
        except (FileNotFoundError, NotADirectoryError) as exc:
            raise HTTPException(404, "no such folder") from exc
        except OSError as exc:
            raise HTTPException(403, "this folder cannot be read") from exc
        return {
            "path": str(folder),
            "parent": None if folder.parent == folder else str(folder.parent),  # None at a root
            "folders": [{"name": f.name, "path": str(f)} for f in found],
        }

    @app.get("/sources/{source_id}/stream", dependencies=[Depends(any_token)], tags=["sources"])
    async def stream(source_id: str, path: str, request: Request) -> Response:
        source = get_source(source_id)
        if source.kind == "extension":  # the player opens the address of the video itself
            raise HTTPException(404, "this source has no file to stream")
        if not clean_relative_path(path):
            raise HTTPException(400, "path must be a clean relative path as returned by a scan")
        if not path_allowed(db, source.id, path):  # answered like a file the source does not have
            raise HTTPException(404, "the source has no such file")
        if source.kind == "local":
            return await asyncio.to_thread(serve_file, source, path)  # disk reads off the event loop
        # The URL is the registered one plus the quoted path: the host can never change (SSRF).
        url = source.url.rstrip("/") + quote(path)
        headers = {"Accept-Encoding": "identity"}  # raw bytes: sizes and ranges must match the file
        wanted = request.headers.get("range", "")
        if _RANGE.fullmatch(wanted):
            headers["Range"] = wanted
        try:
            login = login_of(source)
        except LoginUnreadable as exc:  # answered like a login the share refused (502)
            log.warning("stream %s: the stored login cannot be decrypted", source_id)
            raise HTTPException(502, LOGIN_LOST) from exc
        client = httpx.AsyncClient(auth=login, timeout=TIMEOUT, transport=webdav_transport)

        async def close() -> None:  # idempotent: runs when the body ends, fails or the client leaves
            await upstream.aclose()
            await client.aclose()

        try:
            upstream = await client.send(client.build_request("GET", url, headers=headers), stream=True)
        except httpx.HTTPError as exc:
            await client.aclose()
            log.warning("stream %s: share unreachable (%s)", source_id, type(exc).__name__)
            raise HTTPException(502, "the share cannot be reached") from exc
        if upstream.status_code not in (200, 206, 404, 416):
            await close()
            log.warning("stream %s: share answered %d", source_id, upstream.status_code)
            raise HTTPException(502, f"the share answered {upstream.status_code}")
        if upstream.status_code in (404, 416):  # the client's mistake, not the share's
            await close()
            raise HTTPException(upstream.status_code, "the share has no such file or range")

        async def body():
            try:
                async for chunk in upstream.aiter_raw():
                    yield chunk
            finally:
                await close()

        kept = {k: upstream.headers[k] for k in ("content-length", "content-range") if k in upstream.headers}
        return StreamingResponse(
            body(),
            status_code=upstream.status_code,
            media_type=upstream.headers.get("content-type", "application/octet-stream"),
            headers={**kept, "Accept-Ranges": upstream.headers.get("accept-ranges", "none")},
            background=BackgroundTask(close),
        )

    def serve_file(source: SourceOut, path: str) -> FileResponse:
        """A file of a local source; Starlette answers the `Range` header (200, 206 or 416)."""
        try:
            file = local.resolve(source.url, path)
            # A local source may hold the data folder: its key and database are never served (ADR 0008).
            if file is None or private(file):
                raise HTTPException(404, "the source has no such file")
            with file.open("rb"):  # an unreadable file is refused here, not half way through the answer
                pass
            stat = file.stat()
        # shortcut: a file deleted after this check fails inside FileResponse and the server error log holds the
        # path; open the file here and stream the handle if that log ever matters.
        except OSError as exc:  # never the path: only the source id and the error class
            log.warning("stream %s: file cannot be read (%s)", source.id, type(exc).__name__)
            raise HTTPException(502, "the file cannot be read") from exc
        media_type = mimetypes.guess_type(file.name)[0] or "application/octet-stream"
        return FileResponse(file, stat_result=stat, media_type=media_type)

    @app.websocket("/ws/player", dependencies=[Depends(local_only)])
    async def register_player(ws: WebSocket) -> None:
        await player.serve(ws)

    @app.websocket("/ws/events", dependencies=[Depends(any_token)])
    async def listen_events(ws: WebSocket) -> None:
        role, device = auth.identify(ws)
        if role is None:  # revoked after any_token: it must not be served as the local client
            raise refuse(ws, 401)
        await events.serve(ws, device.id if device else None)

    @app.post("/player/play", dependencies=[Depends(any_token)], tags=["player"])
    async def play(request: PlayRequest) -> Sent:
        if not location_allowed(db, request.url):  # one answer, for a hidden file as for an unknown one
            raise HTTPException(404, "the library has no such media")
        return await player.send({"type": "play", "url": request.url, "title": request.title})

    @app.post("/player/pause", dependencies=[Depends(any_token)], tags=["player"])
    async def pause() -> Sent:
        return await player.send({"type": "pause"})

    @app.post("/player/resume", dependencies=[Depends(any_token)], tags=["player"])
    async def resume() -> Sent:
        return await player.send({"type": "resume"})

    @app.post("/player/stop", dependencies=[Depends(any_token)], tags=["player"])
    async def stop() -> Sent:
        return await player.send({"type": "stop"})

    @app.post("/player/seek", dependencies=[Depends(any_token)], tags=["player"])
    async def seek(request: SeekRequest) -> Sent:
        return await player.seek(request.position_ms, request.delta_ms)

    @app.post("/player/volume", dependencies=[Depends(any_token)], tags=["player"])
    async def set_volume(request: VolumeRequest) -> Sent:
        return await player.set_volume(request.level, request.delta, request.muted)

    @app.post("/player/audio-track", dependencies=[Depends(any_token)], tags=["player"])
    async def select_audio_track(request: AudioTrackRequest) -> Sent:
        return await player.select_audio_track(request.id)

    @app.post("/player/subtitles", dependencies=[Depends(any_token)], tags=["player"])
    async def select_subtitles(request: SubtitlesRequest) -> Sent:
        return await player.select_subtitles(request.id)

    @app.post("/remote/key", dependencies=[Depends(any_token)], tags=["remote"])
    async def press_key(request: KeyRequest) -> Sent:
        # Sent now or never: a key pressed while the TV app is away must not fire once it is back.
        return await player.send({"type": "key", "key": request.key})

    @app.get("/player", dependencies=[Depends(any_token)], tags=["player"])
    def player_status() -> PlayerStatus:
        return player.status()

    return app


def create_app_from_settings(settings: Settings) -> FastAPI:
    local_token = settings.local_token
    if not local_token:  # started by hand: show the token once, for development
        local_token = secrets.token_hex(32)
        print(f"MEDIAD_LOCAL_TOKEN={local_token}", flush=True)
    return create_app(
        local_token,
        tmdb_token=settings.tmdb_token,
        tmdb_language=settings.tmdb_language,
        # Off in a container: it cannot see the host network, so it would advertise a wrong address.
        registrar=ZeroconfRegistrar(settings.mdns_name, settings.host, settings.port) if settings.mdns else None,
        db_path=settings.db_path,
        # mDNS off (a container): its own address is not the one phones reach, so no QR code.
        host=settings.host if settings.mdns else None,
        port=settings.port,
        image_cache_bytes=settings.image_cache_mb * MB,
        deno=settings.deno,
    )
