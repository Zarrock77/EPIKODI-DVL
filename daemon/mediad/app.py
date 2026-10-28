"""HTTP API of the POC.

Every route but /health and /pair needs a Bearer token (ADR 0004, see auth.py).

shortcut: sources live in memory, passwords included (paired devices are in SQLite, see auth.py);
the encrypted storage and persistence issues replace this. The player channel (/ws/player) holds a single player: a
newer registration replaces the previous one.
"""

import logging
import os
import re
import secrets
import time
import uuid
from collections.abc import Callable
from contextlib import asynccontextmanager
from dataclasses import asdict
from pathlib import Path
from typing import Literal
from urllib.parse import quote, unquote, urlparse

import httpx
from fastapi import Depends, FastAPI, HTTPException, Request, Response, WebSocket, WebSocketDisconnect
from pydantic import BaseModel, Field, field_validator
from starlette.background import BackgroundTask
from starlette.requests import HTTPConnection
from starlette.responses import StreamingResponse

from . import tmdb
from .auth import CODE_TTL, Auth, PairingBlocked, refuse
from .mdns import Registrar, ZeroconfRegistrar
from .recognize import is_video, recognize
from .webdav import WebDavError, walk

TIMEOUT = httpx.Timeout(10.0)
log = logging.getLogger("mediad")  # events only: never a token, a code, a source password or a media path
_RANGE = re.compile(r"bytes=\d*-\d*")  # one range only; anything else is not forwarded
_FORBIDDEN_IN_PATH = re.compile(r"[\\\x00-\x1f\x7f]|://")  # backslash, control characters, a scheme


def clean_relative_path(path: str) -> bool:
    """True for a path as returned by a scan: starts with "/", stays inside the source."""
    if not path.startswith("/") or _FORBIDDEN_IN_PATH.search(path):
        return False
    try:
        path.encode()  # a lone surrogate cannot be sent upstream
    except UnicodeEncodeError:
        return False
    decoded = unquote(path)  # "%2e%2e" must not slip through
    return not _FORBIDDEN_IN_PATH.search(decoded) and not {"..", "."} & set(decoded.split("/"))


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


class PositionState(BaseModel):
    position_ms: int = Field(ge=0)
    duration_ms: int = Field(ge=0)
    playing: bool


class PositionReport(PositionState):
    """What the player sends back over /ws/player (protocol in docs/daemon/player-channel.md)."""

    type: Literal["position"]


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
    kind: str  # "movie" or "episode"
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
    registrar: Registrar | None = None,
    clock: Callable[[], float] = time.monotonic,
    db_path: str = ":memory:",
) -> FastAPI:
    auth = Auth(local_token, clock, db_path)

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

    # operationId = function name, so the generated Dart methods are called health(), scan()...
    app = FastAPI(title="mediad (POC)", lifespan=lifespan, generate_unique_id_function=lambda route: route.name)
    sources: dict[str, SourceIn] = {}
    player: WebSocket | None = None  # the desktop app, once it registered on /ws/player
    player_state: PositionReport | None = None  # its last report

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
                if status == "ok" and key not in cache:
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
        nonlocal player, player_state
        await ws.accept()
        previous, player, player_state = player, ws, None
        if previous is not None:  # a newer registration wins: tell the old one instead of leaving it open
            try:
                await previous.close(1000)
            except RuntimeError:  # it was already closed
                pass
        log.info("player connected")
        try:
            while True:
                try:
                    report = PositionReport.model_validate(await ws.receive_json())
                except ValueError:  # not JSON, or not a report (pydantic's error is a ValueError too)
                    continue
                if player is ws:  # a replaced player no longer drives the state
                    player_state = report
        except WebSocketDisconnect:
            pass
        finally:
            if player is ws:
                player, player_state = None, None
                log.info("player disconnected")

    async def send_to_player(command: dict) -> Sent:
        if player is None:
            raise HTTPException(409, "no player is connected")
        try:
            await player.send_json(command)
        except (WebSocketDisconnect, RuntimeError) as exc:  # the player left and we did not notice yet
            raise HTTPException(409, "no player is connected") from exc
        return {"status": "sent"}

    @app.post("/player/play", dependencies=[Depends(any_token)], tags=["player"])
    async def play(request: PlayRequest) -> Sent:
        return await send_to_player({"type": "play", "url": request.url, "title": request.title})

    @app.post("/player/pause", dependencies=[Depends(any_token)], tags=["player"])
    async def pause() -> Sent:
        return await send_to_player({"type": "pause"})

    @app.post("/player/resume", dependencies=[Depends(any_token)], tags=["player"])
    async def resume() -> Sent:
        return await send_to_player({"type": "resume"})

    @app.get("/player", dependencies=[Depends(any_token)], tags=["player"])
    def player_status() -> PlayerStatus:
        state = player_state.model_dump(exclude={"type"}) if player_state else None
        return {"connected": player is not None, "state": state}

    return app


def create_app_from_env() -> FastAPI:
    host, port = listen_address()
    # Off in a container: it cannot see the host network, so it would advertise a wrong address.
    advertise = os.environ.get("MEDIAD_MDNS", "on") != "off"
    local_token = os.environ.get("MEDIAD_LOCAL_TOKEN")
    if not local_token:  # started by hand: show the token once, for development
        local_token = secrets.token_hex(32)
        print(f"MEDIAD_LOCAL_TOKEN={local_token}", flush=True)
    db_path = Path(os.environ.get("MEDIAD_DB") or Path.home() / ".mediad" / "mediad.db").expanduser()
    db_path.parent.mkdir(parents=True, exist_ok=True)
    log.info("database %s", db_path)
    return create_app(
        local_token,
        tmdb_token=os.environ.get("TMDB_READ_TOKEN") or None,
        registrar=ZeroconfRegistrar(os.environ.get("MEDIAD_MDNS_NAME", "Media daemon"), host, port)
        if advertise
        else None,
        db_path=str(db_path),
    )


def listen_address() -> tuple[str, int]:
    return os.environ.get("MEDIAD_HOST", "127.0.0.1"), int(os.environ.get("MEDIAD_PORT", "8000"))
