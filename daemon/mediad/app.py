"""HTTP API of the POC.

Every route but /health and /pair needs a Bearer token (ADR 0004, see auth.py).

shortcut: sources and devices live in memory, passwords included; the encrypted storage and
persistence issues replace this. The player channel (/ws/player) holds a single player: a
newer registration replaces the previous one.
"""

import logging
import os
import secrets
import time
import uuid
from collections.abc import Callable
from contextlib import asynccontextmanager
from dataclasses import asdict
from typing import Literal
from urllib.parse import urlparse

import httpx
from fastapi import Depends, FastAPI, HTTPException, Response, WebSocket, WebSocketDisconnect
from pydantic import BaseModel, Field, field_validator
from starlette.requests import HTTPConnection

from . import tmdb
from .auth import CODE_TTL, Auth, refuse
from .mdns import Registrar, ZeroconfRegistrar
from .recognize import is_video, recognize
from .webdav import WebDavError, walk

TIMEOUT = httpx.Timeout(10.0)
log = logging.getLogger("mediad")  # events only: never a token, a code or a source password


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


class PlayRequest(BaseModel):
    url: str = Field(min_length=1)  # an http URL or a file path the player can open
    title: str


class PairRequest(BaseModel):
    code: str
    device_name: str = Field(min_length=1, max_length=64)


class PositionReport(BaseModel):
    """What the player sends back over /ws/player (protocol in docs/daemon.md)."""

    type: Literal["position"]
    position_ms: int = Field(ge=0)
    duration_ms: int = Field(ge=0)
    playing: bool


def create_app(
    local_token: str,
    tmdb_token: str | None = None,
    webdav_transport: httpx.BaseTransport | None = None,
    tmdb_transport: httpx.BaseTransport | None = None,
    registrar: Registrar | None = None,
    clock: Callable[[], float] = time.monotonic,
) -> FastAPI:
    auth = Auth(local_token, clock)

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

    app = FastAPI(title="mediad (POC)", lifespan=lifespan)
    sources: dict[str, SourceIn] = {}
    player: WebSocket | None = None  # the desktop app, once it registered on /ws/player
    player_state: PositionReport | None = None  # its last report

    @app.get("/health")
    def health() -> dict:
        return {"status": "ok"}

    @app.post("/pairing", dependencies=[Depends(local_only)])
    async def start_pairing() -> dict:
        log.info("pairing code issued, valid %d s", CODE_TTL)
        return {"code": auth.new_code(), "expires_in": CODE_TTL}

    @app.post("/pair")
    async def pair(request: PairRequest, conn: HTTPConnection) -> dict:
        ip = conn.client.host if conn.client else "?"
        paired = auth.pair(request.code, request.device_name)
        if paired is None:
            log.warning("pairing refused for %r from %s: wrong, expired or unavailable code", request.device_name, ip)
            raise HTTPException(401, "wrong, expired or unavailable code")
        device, token = paired
        log.info("device paired: %s %r from %s", device.id, device.name, ip)
        return {"device_id": device.id, "token": token}

    @app.get("/devices", dependencies=[Depends(local_only)])
    async def list_devices() -> list[dict]:
        return [{"id": d.id, "name": d.name} for d in auth.devices.values()]

    @app.delete("/devices/{device_id}", status_code=204, dependencies=[Depends(local_only)])
    async def revoke_device(device_id: str) -> Response:
        device = auth.devices.pop(device_id, None)
        if device is None:
            raise HTTPException(404, "unknown device")
        log.info("device revoked: %s %r", device.id, device.name)
        return Response(status_code=204)

    @app.post("/sources", status_code=201, dependencies=[Depends(local_only)])
    def add_source(source: SourceIn) -> dict:
        source_id = uuid.uuid4().hex[:8]
        sources[source_id] = source
        return {"id": source_id, "url": source.url}

    @app.get("/sources", dependencies=[Depends(any_token)])
    def list_sources() -> list[dict]:
        return [{"id": i, "url": s.url} for i, s in sources.items()]  # never the password

    @app.post("/sources/{source_id}/scan", dependencies=[Depends(any_token)])
    def scan(source_id: str) -> dict:
        source = sources.get(source_id)
        if source is None:
            raise HTTPException(404, "unknown source")
        auth = (source.username, source.password or "") if source.username else None
        errors: list[str] = []
        try:
            with httpx.Client(auth=auth, timeout=TIMEOUT, transport=webdav_transport) as dav:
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

    @app.websocket("/ws/player", dependencies=[Depends(local_only)])
    async def register_player(ws: WebSocket) -> None:
        nonlocal player, player_state
        await ws.accept()
        player, player_state = ws, None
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

    @app.post("/player/play", dependencies=[Depends(any_token)])
    async def play(request: PlayRequest) -> dict:
        if player is None:
            raise HTTPException(409, "no player is connected")
        try:
            await player.send_json({"type": "play", "url": request.url, "title": request.title})
        except (WebSocketDisconnect, RuntimeError) as exc:  # the player left and we did not notice yet
            raise HTTPException(409, "no player is connected") from exc
        return {"status": "sent"}

    @app.get("/player", dependencies=[Depends(any_token)])
    def player_status() -> dict:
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
    return create_app(
        local_token,
        tmdb_token=os.environ.get("TMDB_READ_TOKEN") or None,
        registrar=ZeroconfRegistrar(os.environ.get("MEDIAD_MDNS_NAME", "Media daemon"), host, port)
        if advertise
        else None,
    )


def listen_address() -> tuple[str, int]:
    return os.environ.get("MEDIAD_HOST", "127.0.0.1"), int(os.environ.get("MEDIAD_PORT", "8000"))
