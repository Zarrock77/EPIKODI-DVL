"""HTTP API of the POC.

Every route but /health and /pair needs a Bearer token (ADR 0004, see auth.py).

shortcut: sources live in memory, passwords included (paired devices are in the database, see auth.py);
the encrypted storage and persistence issues replace this.
"""

import asyncio
import logging
import re
import secrets
import time
import uuid
from collections.abc import Callable
from contextlib import asynccontextmanager
from dataclasses import asdict, replace
from pathlib import Path
from typing import Literal
from urllib.parse import quote, urlparse

import httpx
from fastapi import BackgroundTasks, Depends, FastAPI, HTTPException, Request, Response, WebSocket
from pydantic import BaseModel, Field, field_validator
from starlette.background import BackgroundTask
from starlette.requests import HTTPConnection
from starlette.responses import StreamingResponse

from ..config import Settings
from ..db import open_database
from ..library import tmdb
from ..library.catalogue import update_catalogue
from ..library.enrich import count_pending, enrich_source
from ..library.index import apply_scan
from ..library.paths import clean_relative_path
from ..library.recognize import is_video, recognize
from ..library.webdav import WebDavError, fingerprint, walk
from ..playback.player import PlayerChannel, PositionState
from .auth import CODE_TTL, Auth, PairingBlocked, refuse
from .catalogue import add_catalogue_routes
from .errors import install_error_codes
from .mdns import Registrar, ZeroconfRegistrar

TIMEOUT = httpx.Timeout(10.0)
log = logging.getLogger("mediad")  # events only: never a token, a code, a source password or a media path
_RANGE = re.compile(r"bytes=\d*-\d*")  # one range only; anything else is not forwarded


class SourceIn(BaseModel):
    url: str
    username: str | None = None
    password: str | None = None

    @field_validator("url")
    @classmethod
    def plain_http_url(cls, url: str) -> str:
        parsed = urlparse(url)
        if parsed.scheme not in ("http", "https") or not parsed.hostname:
            raise ValueError("url must start with http:// or https://")
        if parsed.username or parsed.password:
            # The URL is echoed in lists and error messages, so it must never carry a secret.
            raise ValueError("put the login in username and password, not in the url")
        return url


def _credentials(source: SourceIn) -> tuple[str, str] | None:
    return (source.username, source.password or "") if source.username else None


class PlayRequest(BaseModel):
    url: str = Field(min_length=1)  # an http URL or a file path the player can open
    title: str


class PairRequest(BaseModel):
    code: str
    device_name: str = Field(min_length=1, max_length=64)


# Response models: they put the answers in the OpenAPI schema, so the generated Dart client is typed.
class Health(BaseModel):
    status: str


class PairingCode(BaseModel):
    code: str
    expires_in: int


class Paired(BaseModel):
    device_id: str
    token: str


class DeviceOut(BaseModel):
    id: str
    name: str


class SourceOut(BaseModel):
    id: str
    url: str


class Metadata(BaseModel):
    tmdb_id: int
    title: str | None
    year: int | None
    overview: str
    rating: float | None
    poster_url: str | None


class MediaItem(BaseModel):
    path: str
    size: int
    kind: str  # "movie", "episode" or "unknown" (no rule recognised the name)
    title: str
    year: int | None = None
    season: int | None = None
    episode: int | None = None
    metadata: Metadata | None


class ScanResult(BaseModel):
    source: str
    items: list[MediaItem]
    errors: list[str]
    tmdb: Literal["ok", "no_token", "unavailable"]
    attribution: str


class EnrichmentProgress(BaseModel):
    """The TMDB enrichment that follows each index run (docs/daemon/enrichment.md)."""

    state: Literal["idle", "running", "done", "no_token", "unavailable", "failed"] = "idle"
    matched: int = 0  # lookups of this run that found the item on TMDB
    not_found: int = 0
    left: int = 0  # lookups still to do: the next run asks them


class IndexProgress(BaseModel):
    state: Literal["idle", "running", "done", "failed"] = "idle"
    found: int = 0  # video files seen so far by the walk
    added: int = 0
    modified: int = 0
    deleted: int = 0
    renamed: int = 0
    to_review: int = 0  # files of the source that no rule recognised (flag media.to_review)
    error: str | None = None
    enrichment: EnrichmentProgress = Field(default_factory=EnrichmentProgress)


class Sent(BaseModel):
    status: str


class PlayerStatus(BaseModel):
    connected: bool
    state: PositionState | None


def create_app(
    local_token: str,
    tmdb_token: str | None = None,
    webdav_transport: httpx.BaseTransport | None = None,
    tmdb_transport: httpx.BaseTransport | None = None,
    tmdb_language: str = tmdb.LANGUAGE,
    registrar: Registrar | None = None,
    clock: Callable[[], float] = time.monotonic,
    db_path: Path | None = None,
) -> FastAPI:
    """The API; the database at `db_path` is created or migrated here (in memory when None)."""
    db = open_database(db_path)
    auth = Auth(local_token, clock, db)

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
            await registrar.register()
        try:
            yield
        finally:
            if registrar:
                await registrar.unregister()
            db.close()

    # operationId = function name, so the generated Dart methods are called health(), scan()...
    # No built-in docs pages: they would be open. The schema is served below, behind a token.
    app = FastAPI(
        title="mediad (POC)",
        lifespan=lifespan,
        generate_unique_id_function=lambda route: route.name,
        openapi_url=None,
        docs_url=None,
        redoc_url=None,
    )
    install_error_codes(app)
    add_catalogue_routes(app, db, any_token)
    sources: dict[str, SourceIn] = {}
    player = PlayerChannel()
    indexing: dict[str, IndexProgress] = {}  # shortcut: lost at restart, the next index starts again
    enrich_again: set[str] = set()  # sources indexed again while their enrichment was running

    async def run_enrichment(source_id: str) -> None:
        """Ask TMDB for what the index run found; a run that is already going takes it in turn."""
        progress = indexing[source_id].enrichment
        if progress.state == "running":
            enrich_again.add(source_id)
            return
        if not tmdb_token:  # the library stays usable without metadata
            progress.state, progress.left = "no_token", count_pending(db, source_id)
            return
        with httpx.Client(timeout=TIMEOUT, transport=tmdb_transport) as http:
            api = tmdb.Tmdb(http, tmdb_token, tmdb_language)
            while True:
                progress = indexing[source_id].enrichment = EnrichmentProgress(state="running")
                try:
                    await enrich_source(db, source_id, api, progress)
                    progress.state = "done"
                except tmdb.TmdbUnavailable as exc:  # stop asking: the items wait for the next run
                    progress.state = "unavailable"
                    log.warning("enrichment %s stopped: %s", source_id, exc)
                except Exception:
                    log.exception("enrichment %s failed", source_id)
                    progress.state = "failed"
                log.info(
                    "enrichment %s: %d matched, %d not found, %d left, %s",
                    source_id, progress.matched, progress.not_found, progress.left, progress.state,
                )  # fmt: skip
                if source_id not in enrich_again:
                    return
                enrich_again.discard(source_id)

    async def run_index(source_id: str, source: SourceIn) -> None:
        progress = indexing[source_id]
        entries, errors = [], []
        known = {
            path: (size, mtime, status, print_)
            for path, size, mtime, status, print_ in db.execute(
                "SELECT path, size, mtime, status, fingerprint FROM media WHERE source_id = ?", (source_id,)
            )
        }

        def walk_source() -> None:
            with httpx.Client(auth=_credentials(source), timeout=TIMEOUT, transport=webdav_transport) as dav:
                for e in walk(dav, source.url, errors=errors):
                    if is_video(e.path):
                        row = known.get(e.path)
                        # Only new, changed or not yet fingerprinted files cost two reads of the share.
                        if row is None or row[:3] != (e.size, e.mtime, "ok") or row[3] is None:
                            e = replace(e, fingerprint=fingerprint(dav, source.url, e))
                        entries.append(e)
                        progress.found += 1

        try:
            await asyncio.to_thread(walk_source)  # the database stays on the event loop thread
            changes = apply_scan(db, source_id, entries, complete=not errors)
        except WebDavError as exc:
            progress.state, progress.error = "failed", str(exc)
            return
        except Exception:
            log.exception("index %s failed", source_id)
            progress.state, progress.error = "failed", "internal error"
            return
        progress.added, progress.modified, progress.deleted = changes.added, changes.modified, changes.deleted
        progress.renamed = changes.renamed
        try:  # the files are indexed even when their recognition fails; the next run retries it
            update_catalogue(db, source_id)
        except Exception:
            log.exception("catalogue %s failed", source_id)
            progress.state, progress.error = "failed", "recognition failed"
            return
        progress.to_review = db.execute(
            "SELECT count(*) FROM media WHERE source_id = ? AND status = 'ok' AND to_review = 1", (source_id,)
        ).fetchone()[0]
        progress.error = f"{len(errors)} folders skipped" if errors else None
        progress.state = "done"
        log.info("index %s: %d videos, %s, %d skipped folders", source_id, len(entries), changes, len(errors))
        await run_enrichment(source_id)  # after the index is done: a client never waits for TMDB

    @app.get("/openapi.json", include_in_schema=False, dependencies=[Depends(any_token)])
    def openapi_schema() -> dict:
        return app.openapi()

    @app.get("/health", tags=["health"])
    def health() -> Health:
        return {"status": "ok"}

    @app.post("/pairing", dependencies=[Depends(local_only)], tags=["pairing"])
    async def start_pairing() -> PairingCode:
        log.info("pairing code issued, valid %d s", CODE_TTL)
        return {"code": auth.new_code(), "expires_in": CODE_TTL}

    @app.post("/pair", tags=["pairing"])
    async def pair(request: PairRequest, conn: HTTPConnection) -> Paired:
        ip = conn.client.host if conn.client else "?"
        try:
            paired = auth.pair(request.code, request.device_name, ip)
        except PairingBlocked as exc:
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
        log.info("device revoked: %s %r", device.id, device.name)
        return Response(status_code=204)

    @app.post("/sources", status_code=201, dependencies=[Depends(local_only)], tags=["sources"])
    def add_source(source: SourceIn) -> SourceOut:
        source_id = uuid.uuid4().hex[:8]
        sources[source_id] = source
        return {"id": source_id, "url": source.url}

    @app.get("/sources", dependencies=[Depends(any_token)], tags=["sources"])
    def list_sources() -> list[SourceOut]:
        return [{"id": i, "url": s.url} for i, s in sources.items()]  # never the password

    @app.post("/sources/{source_id}/scan", dependencies=[Depends(any_token)], tags=["sources"])
    def scan(source_id: str) -> ScanResult:
        source = sources.get(source_id)
        if source is None:
            raise HTTPException(404, "unknown source")
        errors: list[str] = []
        try:
            with httpx.Client(auth=_credentials(source), timeout=TIMEOUT, transport=webdav_transport) as dav:
                files = [e for e in walk(dav, source.url, errors=errors) if is_video(e.path)]
        except WebDavError as exc:
            raise HTTPException(502, str(exc)) from exc

        status = "ok" if tmdb_token else "no_token"
        cache: dict[tuple, dict | None] = {}  # one lookup per distinct title in this scan
        items = []
        with httpx.Client(timeout=TIMEOUT, transport=tmdb_transport) as api:
            for entry in files:
                found = recognize(entry.path)
                key = (found.kind, found.title, found.year)
                if status == "ok" and found.kind != "unknown" and key not in cache:
                    try:
                        cache[key] = tmdb.lookup(api, tmdb_token, found)
                    except tmdb.TmdbUnavailable:
                        status = "unavailable"  # stop asking: every call would wait for the timeout
                info = cache.get(key)
                items.append({"path": entry.path, "size": entry.size, **asdict(found), "metadata": info})
        log.info("scan %s: %d videos, %d skipped folders, tmdb %s", source_id, len(items), len(errors), status)
        return {
            "source": source_id,
            "items": items,
            "errors": errors,
            "tmdb": status,
            "attribution": tmdb.ATTRIBUTION,
        }

    @app.post("/sources/{source_id}/index", status_code=202, dependencies=[Depends(any_token)], tags=["sources"])
    def start_index(source_id: str, background: BackgroundTasks) -> IndexProgress:
        source = sources.get(source_id)
        if source is None:
            raise HTTPException(404, "unknown source")
        if indexing.get(source_id, IndexProgress()).state == "running":
            raise HTTPException(409, "this source is already being indexed")
        previous = indexing.get(source_id, IndexProgress())
        indexing[source_id] = IndexProgress(state="running", enrichment=previous.enrichment)
        background.add_task(run_index, source_id, source)
        return indexing[source_id]

    @app.get("/sources/{source_id}/index", dependencies=[Depends(any_token)], tags=["sources"])
    def index_progress(source_id: str) -> IndexProgress:
        if source_id not in sources:
            raise HTTPException(404, "unknown source")
        return indexing.get(source_id, IndexProgress())

    @app.get("/sources/{source_id}/stream", dependencies=[Depends(any_token)], tags=["sources"])
    async def stream(source_id: str, path: str, request: Request) -> StreamingResponse:
        source = sources.get(source_id)
        if source is None:
            raise HTTPException(404, "unknown source")
        if not clean_relative_path(path):
            raise HTTPException(400, "path must be a clean relative path as returned by a scan")
        # The URL is the registered one plus the quoted path: the host can never change (SSRF).
        url = source.url.rstrip("/") + quote(path)
        headers = {"Accept-Encoding": "identity"}  # raw bytes: sizes and ranges must match the file
        wanted = request.headers.get("range", "")
        if _RANGE.fullmatch(wanted):
            headers["Range"] = wanted
        client = httpx.AsyncClient(auth=_credentials(source), timeout=TIMEOUT, transport=webdav_transport)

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

    @app.websocket("/ws/player", dependencies=[Depends(local_only)])
    async def register_player(ws: WebSocket) -> None:
        await player.serve(ws)

    @app.post("/player/play", dependencies=[Depends(any_token)], tags=["player"])
    async def play(request: PlayRequest) -> Sent:
        return await player.send({"type": "play", "url": request.url, "title": request.title})

    @app.post("/player/pause", dependencies=[Depends(any_token)], tags=["player"])
    async def pause() -> Sent:
        return await player.send({"type": "pause"})

    @app.post("/player/resume", dependencies=[Depends(any_token)], tags=["player"])
    async def resume() -> Sent:
        return await player.send({"type": "resume"})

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
    )
