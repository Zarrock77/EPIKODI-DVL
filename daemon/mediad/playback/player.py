"""The player channel: the desktop app registers on /ws/player, receives commands and reports what it plays.

Protocol in docs/daemon/player-channel.md. Each report updates the playback state kept here and is
published as an event (docs/daemon/events.md).

shortcut: a single player, in memory; a newer registration replaces the previous one.
shortcut: the queue is only the item that plays (#125 and #163 bring the queue routes).
shortcut: `playback.position` is published at the rate the player reports (about 1 per second for the
desktop app); a faster player is not throttled.
"""

import contextlib
import logging
from collections.abc import Callable
from typing import Annotated, Literal

from fastapi import WebSocket, WebSocketDisconnect
from pydantic import BaseModel, Field, TypeAdapter

from mediad.api.errors import ApiError

log = logging.getLogger("mediad.playback")

Publish = Callable[..., None]  # publish(type, **fields), see events.EventHub.publish


# What the daemon keeps and serves (GET /player, the snapshot of /ws/events).
class Playback(BaseModel):
    media_id: str | None = None  # null for a cast, or when the player has not said what it plays
    title: str | None = None
    kind: str | None = None
    position_ms: int = 0
    duration_ms: int = 0  # 0 until known
    playing: bool = False


class Volume(BaseModel):
    level: int = Field(ge=0, le=100)
    muted: bool


class QueueItem(BaseModel):
    media_id: str | None
    title: str | None


class Queue(BaseModel):
    items: list[QueueItem] = []
    index: int | None = None  # null when the queue is empty


# What the player sends back over /ws/player.

# A time from the player: at most what an SQLite integer holds, so the progress can always save it.
Milliseconds = Annotated[int, Field(ge=0, le=2**63 - 1)]


class Started(BaseModel):
    type: Literal["started"]
    media_id: str | None = None
    title: str = Field(max_length=500)
    kind: str = Field(min_length=1, max_length=32)
    duration_ms: Milliseconds


class Paused(BaseModel):
    type: Literal["paused"]
    position_ms: Milliseconds


class Resumed(BaseModel):
    type: Literal["resumed"]
    position_ms: Milliseconds


class PositionReport(BaseModel):
    type: Literal["position"]
    position_ms: Milliseconds
    duration_ms: Milliseconds
    playing: bool


class Stopped(BaseModel):
    type: Literal["stopped"]
    reason: Literal["stopped", "ended", "error"]
    position_ms: Milliseconds


class ErrorReport(BaseModel):
    type: Literal["error"]
    code: str = Field(min_length=1, max_length=64)
    detail: str = Field(max_length=500)


class VolumeReport(Volume):
    type: Literal["volume"]


Report = Annotated[
    Started | Paused | Resumed | PositionReport | Stopped | ErrorReport | VolumeReport,
    Field(discriminator="type"),
]
_reports: TypeAdapter[Report] = TypeAdapter(Report)


def _dump(model: BaseModel | None) -> dict | None:
    return model.model_dump() if model else None


class PlayerChannel:
    def __init__(self, publish: Publish = lambda *_, **__: None) -> None:
        self.player: WebSocket | None = None  # the desktop app, once it registered
        self.playback: Playback | None = None  # what it plays, from its reports
        self.volume: Volume | None = None  # its last reported volume, kept when it leaves
        self._publish = publish
        self._told_what_plays = False  # the registered player sent `started` at least once

    async def serve(self, ws: WebSocket) -> None:
        """Hold the registration of `ws` until it disconnects."""
        await ws.accept()
        previous, self.player = self.player, ws
        self._told_what_plays = False
        self._stop("error")  # the media of a replaced player is gone with it
        self._publish("player.connected")
        if previous is not None:  # a newer registration wins: tell the old one instead of leaving it open
            with contextlib.suppress(RuntimeError):  # it was already closed
                await previous.close(1000)
        log.info("player connected")
        try:
            while True:
                try:
                    message = await ws.receive_json()
                except (WebSocketDisconnect, RuntimeError):  # it left, or it was replaced and we closed it
                    break
                except ValueError:  # not JSON
                    continue
                try:
                    report = _reports.validate_python(message)
                except ValueError:  # not a report (pydantic's error is a ValueError too)
                    continue
                if self.player is ws:  # a replaced player no longer drives the state
                    self._apply(report)  # outside the except above: a bug here is not taken for a leave
        finally:
            if self.player is ws:
                self.player = None
                self._stop("error")  # it left (or crashed) in the middle of a media
                self._publish("player.disconnected")
                log.info("player disconnected")

    def _apply(self, report: Report) -> None:
        playback = self.playback
        match report:
            case Started():
                self._told_what_plays = True
                if playback is not None:  # a new media replaces the one that played: it is over
                    self._publish("playback.stopped", reason="stopped", position_ms=playback.position_ms)
                self.playback = Playback(**report.model_dump(exclude={"type"}), playing=True)
                self._publish("playback.started", **report.model_dump(exclude={"type"}))
                self._publish_queue()
            case Paused() | Resumed() if playback is not None:
                playback.playing, playback.position_ms = isinstance(report, Resumed), report.position_ms
                self._publish(f"playback.{report.type}", position_ms=report.position_ms)
            case PositionReport() if playback is not None or not self._told_what_plays:
                # A position while idle from a player that reports `started` is a late one, sent before its
                # `stopped`: it must not bring the playback back. An older player that only sends positions
                # (no `started`) still gets an unknown media.
                if playback is None:
                    self.playback = playback = Playback()
                    self._publish_queue()
                playback.position_ms, playback.duration_ms = report.position_ms, report.duration_ms
                playback.playing = report.playing
                self._publish("playback.position", position_ms=report.position_ms, duration_ms=report.duration_ms)
            case Stopped():
                if playback is not None:
                    playback.position_ms = report.position_ms
                self._stop(report.reason)
            case ErrorReport():
                self._publish("playback.error", code=report.code, detail=report.detail)
            case VolumeReport():
                self.volume = Volume(level=report.level, muted=report.muted)
                self._publish("volume", **self.volume.model_dump())

    def _stop(self, reason: str) -> None:
        if self.playback is None:
            return
        position_ms, self.playback = self.playback.position_ms, None
        self._publish("playback.stopped", reason=reason, position_ms=position_ms)
        self._publish_queue()

    def queue(self) -> Queue:
        if self.playback is None:
            return Queue()
        return Queue(items=[QueueItem(media_id=self.playback.media_id, title=self.playback.title)], index=0)

    def _publish_queue(self) -> None:
        self._publish("queue", **self.queue().model_dump())

    async def send(self, command: dict) -> dict:
        if self.player is None:
            raise ApiError(409, "no player is connected", "player_not_connected")
        try:
            await self.player.send_json(command)
        except (WebSocketDisconnect, RuntimeError) as exc:  # the player left and we did not notice yet
            raise ApiError(409, "no player is connected", "player_not_connected") from exc
        return {"status": "sent"}

    def status(self) -> dict:
        """GET /player: the same state as the snapshot of /ws/events."""
        return {
            "connected": self.player is not None,
            "state": _dump(self.playback),
            "volume": _dump(self.volume),
            "queue": self.queue().model_dump(),
        }

    def snapshot(self) -> dict:
        status = self.status()
        return {
            "player_connected": status["connected"],
            "playback": status["state"],
            "volume": status["volume"],
            "queue": status["queue"],
            "profile_id": None,  # shortcut: profiles come with #130
        }
