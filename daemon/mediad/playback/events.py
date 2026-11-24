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
TRY_AGAIN_LATER = 1013  # close code for a dropped client: it reconnects and gets a fresh snapshot
_GONE, _DROPPED = object(), object()  # end markers put in a client's queue


class EventHub:
    """Numbers each event and hands it to every connected client, without waiting for any of them."""

    def __init__(self, snapshot: Callable[[], dict], queue_size: int = QUEUE_SIZE) -> None:
        self.seq = 0  # seq of the last event published
        self._snapshot = snapshot
        self._queue_size = queue_size
        self._queues: set[asyncio.Queue] = set()

    def publish(self, type_: str, **fields) -> None:
        self.seq += 1
        event = {"type": type_, "seq": self.seq, **fields}
        for queue in list(self._queues):
            try:
                queue.put_nowait(event)
            except asyncio.QueueFull:
                self._end(queue, _DROPPED)
                log.warning("events: a client that does not read was dropped")

    def subscribe(self) -> asyncio.Queue:
        """A new listener. Its first message is the snapshot of the state at the current `seq`."""
        queue: asyncio.Queue = asyncio.Queue(self._queue_size)
        queue.put_nowait({"type": "snapshot", "seq": self.seq, **self._snapshot()})
        self._queues.add(queue)
        return queue

    @property
    def clients(self) -> int:
        return len(self._queues)

    def _end(self, queue: asyncio.Queue, marker: object) -> None:
        """Stop feeding `queue` and leave `marker` as its only item (it always fits)."""
        self._queues.discard(queue)
        while not queue.empty():
            queue.get_nowait()
        queue.put_nowait(marker)

    async def serve(self, ws: WebSocket) -> None:
        """Send the snapshot then every event to `ws` until it leaves or falls too far behind."""
        await ws.accept()
        queue = self.subscribe()
        log.info("events: client connected (%d listening)", self.clients)

        async def listen() -> None:  # what a client sends is ignored: this only notices that it left
            with contextlib.suppress(Exception):
                while (await ws.receive())["type"] != "websocket.disconnect":
                    pass
            self._end(queue, _GONE)

        listener = asyncio.create_task(listen())
        try:
            while (event := await queue.get()) is not _GONE:
                if event is _DROPPED:
                    await ws.close(TRY_AGAIN_LATER)
                    break
                await ws.send_json(event)
        except (WebSocketDisconnect, RuntimeError):  # it left while we were sending
            pass
        finally:
            self._queues.discard(queue)
            listener.cancel()
            log.info("events: client disconnected (%d listening)", self.clients)
