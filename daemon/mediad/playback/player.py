"""The player channel: the desktop app registers on /ws/player, receives commands and reports its position.

Protocol in docs/daemon/player-channel.md.

shortcut: a single player, in memory; a newer registration replaces the previous one.
"""

import contextlib
import logging
from typing import Literal

from fastapi import HTTPException, WebSocket, WebSocketDisconnect
from pydantic import BaseModel, Field

log = logging.getLogger("mediad.playback")


class PositionState(BaseModel):
    position_ms: int = Field(ge=0)
    duration_ms: int = Field(ge=0)
    playing: bool


class PositionReport(PositionState):
    """What the player sends back over /ws/player."""

    type: Literal["position"]


class PlayerChannel:
    def __init__(self) -> None:
        self.player: WebSocket | None = None  # the desktop app, once it registered
        self.state: PositionReport | None = None  # its last report

    async def serve(self, ws: WebSocket) -> None:
        """Hold the registration of `ws` until it disconnects."""
        await ws.accept()
        previous, self.player, self.state = self.player, ws, None
        if previous is not None:  # a newer registration wins: tell the old one instead of leaving it open
            with contextlib.suppress(RuntimeError):  # it was already closed
                await previous.close(1000)
        log.info("player connected")
        try:
            while True:
                try:
                    report = PositionReport.model_validate(await ws.receive_json())
                except ValueError:  # not JSON, or not a report (pydantic's error is a ValueError too)
                    continue
                if self.player is ws:  # a replaced player no longer drives the state
                    self.state = report
        except WebSocketDisconnect:
            pass
        finally:
            if self.player is ws:
                self.player, self.state = None, None
                log.info("player disconnected")

    async def send(self, command: dict) -> dict:
        if self.player is None:
            raise HTTPException(409, "no player is connected")
        try:
            await self.player.send_json(command)
        except (WebSocketDisconnect, RuntimeError) as exc:  # the player left and we did not notice yet
            raise HTTPException(409, "no player is connected") from exc
        return {"status": "sent"}

    def status(self) -> dict:
        state = self.state.model_dump(exclude={"type"}) if self.state else None
        return {"connected": self.player is not None, "state": state}
