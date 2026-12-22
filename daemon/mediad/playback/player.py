"""The player channel: the desktop app registers on /ws/player, receives commands and reports what it plays.

Protocol in docs/daemon/player-channel.md. Each report updates the playback state kept here and is
published as an event (docs/daemon/events.md).

shortcut: a single player, in memory; a newer registration replaces the previous one.
shortcut: the queue is only the item that plays (#125 and #163 bring the queue routes).
shortcut: `playback.position` is published at the rate the player reports (about 1 per second for the
desktop app); a faster player is not throttled.
shortcut: a seek or volume delta starts from the last report, so two deltas sent before the player
reports the first one give the same value.
"""

import contextlib
import logging
from collections.abc import Callable
from typing import Annotated, Literal, Self

from fastapi import WebSocket, WebSocketDisconnect
from pydantic import BaseModel, Field, TypeAdapter, model_validator

log = logging.getLogger("mediad.playback")

Publish = Callable[..., None]  # publish(type, **fields), see events.EventHub.publish


class CommandRefused(Exception):
    """The state does not allow the command (the API answers 409); `code` is the stable error code."""

    def __init__(self, detail: str, code: str) -> None:
        super().__init__(detail)
        self.code = code


# A time from the player: at most what an SQLite integer holds, so the progress can always save it.
MAX_MS = 2**63 - 1
Milliseconds = Annotated[int, Field(ge=0, le=MAX_MS)]
# The furthest seek the desktop app applies: a Dart `Duration` holds microseconds in a 64-bit integer.
MAX_SEEK_MS = MAX_MS // 1000

# The id of an audio or subtitle track, as the player names it (libmpv's track id for the desktop app).
TrackId = Annotated[str, Field(min_length=1, max_length=64)]


class Track(BaseModel):
    id: TrackId
    language: str | None = Field(default=None, max_length=32)  # as the media says it (`fr`, `eng`), when known
    title: str | None = Field(default=None, max_length=200)


class Tracks(BaseModel):
    audio: list[Track] = Field(default=[], max_length=100)
    subtitles: list[Track] = Field(default=[], max_length=100)
    audio_id: TrackId | None = None  # the selected audio track, null when there is none
    subtitle_id: TrackId | None = None  # the selected subtitles, null when they are off


# What the daemon keeps and serves (GET /player, the snapshot of /ws/events).
class Playback(BaseModel):
    media_id: str | None = None  # null for a cast, or when the player has not said what it plays
    title: str | None = None
    kind: str | None = None
    position_ms: int = 0
    duration_ms: int = 0  # 0 until known
    playing: bool = False
    tracks: Tracks | None = None  # null until the player reports them
    artwork: str | None = None  # daemon URL of the small poster, null without one (music covers: #125)


class Volume(BaseModel):
    level: int = Field(ge=0, le=100)
    muted: bool


class QueueItem(BaseModel):
    media_id: str | None
    title: str | None


class Queue(BaseModel):
    items: list[QueueItem] = []
    index: int | None = None  # null when the queue is empty


# The commands that need checking, sent by a client (/player/*) or an extension (extensions/methods.py).


def _exactly_one(body: BaseModel, *fields: str) -> None:
    if sum(getattr(body, field) is not None for field in fields) != 1:
        raise ValueError(f"give exactly one of {', '.join(fields)}")  # a 422, like any invalid body


class SeekRequest(BaseModel):
    position_ms: Milliseconds | None = None  # where to go
    delta_ms: int | None = Field(default=None, ge=-MAX_MS, le=MAX_MS)  # or how far from the last reported position

    @model_validator(mode="after")
    def _one_target(self) -> Self:
        _exactly_one(self, "position_ms", "delta_ms")
        return self


class VolumeRequest(BaseModel):
    level: int | None = Field(default=None, ge=0, le=100)
    delta: int | None = Field(default=None, ge=-100, le=100)  # from the last reported level
    muted: bool | None = None

    @model_validator(mode="after")
    def _one_change(self) -> Self:
        _exactly_one(self, "level", "delta", "muted")
        return self


# What the player sends back over /ws/player.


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


class TracksReport(Tracks):
    type: Literal["tracks"]


Report = Annotated[
    Started | Paused | Resumed | PositionReport | Stopped | ErrorReport | VolumeReport | TracksReport,
    Field(discriminator="type"),
]
_reports: TypeAdapter[Report] = TypeAdapter(Report)


def _dump(model: BaseModel | None) -> dict | None:
    return model.model_dump() if model else None


class PlayerChannel:
    def __init__(
        self,
        publish: Publish = lambda *_, **__: None,
        artwork: Callable[[str | None], str | None] = lambda _: None,  # media_id -> Playback.artwork
    ) -> None:
        self.player: WebSocket | None = None  # the desktop app, once it registered
        self.playback: Playback | None = None  # what it plays, from its reports
        self.volume: Volume | None = None  # its last reported volume, kept when it leaves
        self._publish = publish
        self._artwork = artwork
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
                started = {**report.model_dump(exclude={"type"}), "artwork": self._artwork(report.media_id)}
                self.playback = Playback(**started, playing=True)
                self._publish("playback.started", **started)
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
            case TracksReport() if playback is not None:
                playback.tracks = Tracks(**report.model_dump(exclude={"type"}))
                self._publish("playback.tracks", **playback.tracks.model_dump())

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

    def _connected(self) -> WebSocket:
        if self.player is None:
            raise CommandRefused("no player is connected", "player_not_connected")
        return self.player

    def _playing(self) -> Playback:
        """What plays, for a command that needs a media; the missing player is reported first."""
        self._connected()
        if self.playback is None:
            raise CommandRefused("nothing is playing", "nothing_playing")
        return self.playback

    async def send(self, command: dict) -> dict:
        player = self._connected()
        try:
            await player.send_json(command)
        except (WebSocketDisconnect, RuntimeError) as exc:  # the player left and we did not notice yet
            raise CommandRefused("no player is connected", "player_not_connected") from exc
        return {"status": "sent"}

    async def seek(self, position_ms: int | None = None, delta_ms: int | None = None) -> dict:
        """Seek to `position_ms`, or by `delta_ms` from the last reported position, within the media."""
        playback = self._playing()
        target = position_ms if position_ms is not None else playback.position_ms + (delta_ms or 0)
        end = playback.duration_ms or MAX_SEEK_MS  # 0 while the duration is unknown
        return await self.send({"type": "seek", "position_ms": min(max(target, 0), end)})

    async def set_volume(self, level: int | None = None, delta: int | None = None, muted: bool | None = None) -> dict:
        """Send the whole volume: `muted` keeps the level; a `level` or a `delta` unmutes, as a TV remote does."""
        self._connected()
        if self.volume is None:  # the desktop app reports it as soon as it connects
            raise CommandRefused("the player has not reported its volume yet", "volume_unknown")
        if muted is not None:
            volume = Volume(level=self.volume.level, muted=muted)
        else:
            target = level if level is not None else self.volume.level + (delta or 0)
            volume = Volume(level=min(max(target, 0), 100), muted=False)
        return await self.send({"type": "volume", **volume.model_dump()})

    async def select_audio_track(self, track_id: str) -> dict:
        self._playing()
        return await self.send({"type": "audio_track", "id": track_id})

    async def select_subtitles(self, track_id: str | None) -> dict:
        """`None` turns the subtitles off."""
        self._playing()
        return await self.send({"type": "subtitles", "id": track_id})

    def status(self) -> dict:
        """GET /player: the same state as the snapshot of /ws/events."""
        return {
            "connected": self.player is not None,
            "state": _dump(self.playback),
            "volume": _dump(self.volume),
            "queue": self.queue().model_dump(),
        }

    def snapshot(self) -> dict:
        """The player part of the snapshot of /ws/events."""
        status = self.status()
        return {
            "player_connected": status["connected"],
            "playback": status["state"],
            "volume": status["volume"],
            "queue": status["queue"],
        }
