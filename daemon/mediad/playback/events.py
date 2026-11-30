"""Real-time events: every authenticated client listens on /ws/events (ADR 0003, section 6).

Catalogue and examples in docs/daemon/events.md.

shortcut: in memory and no replay: a client that sees a gap in `seq` reconnects and gets a new snapshot.
"""

import asyncio
import contextlib
import logging
from collections.abc import Callable

from fastapi import WebSocket, WebSocketDisconnect

log = logging.getLogger("mediad.events")

QUEUE_SIZE = 256  # events waiting for one client; a client this far behind is dropped
SEND_TIMEOUT = 5.0  # seconds: a client that takes longer to accept one message (asleep, no FIN) is dropped
TRY_AGAIN_LATER = 1013  # close code for a dropped client: it reconnects and gets a fresh snapshot
POLICY_VIOLATION = 1008  # close code for the sockets of a revoked device
_GONE = object()  # end marker for a client that left; the other end markers are close codes (int)


class EventHub:
    """Numbers each event and hands it to every connected client, without waiting for any of them."""

    def __init__(
        self, snapshot: Callable[[], dict], queue_size: int = QUEUE_SIZE, send_timeout: float = SEND_TIMEOUT
    ) -> None:
        self.seq = 0  # seq of the last event published
        self._snapshot = snapshot
        self._queue_size = queue_size
        self._send_timeout = send_timeout
        self._queues: dict[asyncio.Queue, str | None] = {}  # queue -> id of its device, None for the local token

    def publish(self, type_: str, **fields) -> None:
        self.seq += 1
        event = {"type": type_, "seq": self.seq, **fields}
        for queue in list(self._queues):
            try:
                queue.put_nowait(event)
            except asyncio.QueueFull:
                self._end(queue, TRY_AGAIN_LATER)
                log.warning("events: a client that does not read was dropped")

    def subscribe(self, device_id: str | None = None) -> asyncio.Queue:
        """A new listener. Its first message is the snapshot of the state at the current `seq`."""
        queue: asyncio.Queue = asyncio.Queue(self._queue_size)
        queue.put_nowait({"type": "snapshot", "seq": self.seq, **self._snapshot()})
        self._queues[queue] = device_id
        return queue

    def close_device(self, device_id: str) -> None:
        """Close every socket of a revoked device with POLICY_VIOLATION; the other clients stay."""
        for queue, owner in list(self._queues.items()):
            if owner == device_id:
                self._end(queue, POLICY_VIOLATION)

    @property
    def clients(self) -> int:
        return len(self._queues)

    def _end(self, queue: asyncio.Queue, marker: object) -> None:
        """Stop feeding `queue` and leave `marker` as its only item (it always fits)."""
        self._queues.pop(queue, None)
        while not queue.empty():
            queue.get_nowait()
        queue.put_nowait(marker)

    async def serve(self, ws: WebSocket, device_id: str | None = None) -> None:
        """Send the snapshot then every event to `ws` until it leaves, falls too far behind or is revoked."""
        queue = self.subscribe(device_id)  # before the first await: a revocation during accept() reaches it
        try:
            await ws.accept()
        except BaseException:
            self._queues.pop(queue, None)
            raise
        log.info("events: client connected (%d listening)", self.clients)

        async def listen() -> None:  # what a client sends is ignored: this only notices that it left
            with contextlib.suppress(Exception):
                while (await ws.receive())["type"] != "websocket.disconnect":
                    pass
            self._end(queue, _GONE)

        listener = asyncio.create_task(listen())
        try:
            while (event := await queue.get()) is not _GONE:
                if isinstance(event, int):
                    await ws.close(event)
                    break
                # A send stuck on a full TCP buffer would never come back to the queue to see its close code.
                await asyncio.wait_for(ws.send_json(event), self._send_timeout)
        except TimeoutError:
            log.warning("events: a client that accepts nothing was dropped")
            with contextlib.suppress(Exception):
                await asyncio.wait_for(ws.close(TRY_AGAIN_LATER), self._send_timeout)
        except (WebSocketDisconnect, RuntimeError):  # it left while we were sending
            pass
        finally:
            self._queues.pop(queue, None)
            listener.cancel()
            log.info("events: client disconnected (%d listening)", self.clients)
