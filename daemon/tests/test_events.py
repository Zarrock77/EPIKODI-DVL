"""The /ws/events channel (ADR 0003, section 6) driven by a fake player on /ws/player."""

import asyncio

import pytest
from authed import LOCAL, LOCAL_HEADERS, authed, bearer
from fastapi.testclient import TestClient
from starlette.websockets import WebSocketDisconnect

from mediad.api.app import create_app
from mediad.api.auth import Auth
from mediad.playback.events import POLICY_VIOLATION, TRY_AGAIN_LATER, EventHub

STARTED = {"type": "started", "media_id": "42", "title": "Spring", "kind": "movie", "duration_ms": 464000}
NO_PLAYER = {
    "type": "snapshot",
    "player_connected": False,
    "playback": None,
    "volume": None,
    "queue": {"items": [], "index": None},
    "profile_id": None,
}
SPRING_QUEUE = {"items": [{"media_id": "42", "title": "Spring"}], "index": 0}


@pytest.fixture
def client():
    # Entered, the client runs every WebSocket session on one event loop, like uvicorn. Not entered, each
    # session gets its own loop and thread: an event the player session publishes into the queue of an
    # /ws/events session does not wake that other loop, and the test can wait forever (#341).
    with authed(create_app(LOCAL)) as client:
        yield client


def _device_headers(client):
    code = client.post("/pairing").json()["code"]
    token = client.post("/pair", json={"code": code, "device_name": "Phone"}).json()["token"]
    return bearer(token)


def _without_seq(message):
    return {k: v for k, v in message.items() if k != "seq"}


def _receive(ws, count):
    return [ws.receive_json() for _ in range(count)]


def test_the_handshake_needs_a_token_and_accepts_a_device(client):
    anon = TestClient(client.app)
    for bad in ({}, bearer("wrong"), {"Authorization": f"Basic {LOCAL}"}):
        with pytest.raises(WebSocketDisconnect), anon.websocket_connect("/ws/events", headers=bad) as ws:
            ws.receive_json()
    for good in (_device_headers(client), LOCAL_HEADERS):
        with anon.websocket_connect("/ws/events", headers=good) as ws:
            assert ws.receive_json() == {**NO_PLAYER, "seq": 0}


def test_the_snapshot_follows_each_state(client):
    def snapshot():
        with client.websocket_connect("/ws/events", headers=LOCAL_HEADERS) as ws:
            return _without_seq(ws.receive_json())

    assert snapshot() == NO_PLAYER
    with client.websocket_connect("/ws/events", headers=LOCAL_HEADERS) as events:
        events.receive_json()
        with client.websocket_connect("/ws/player", headers=LOCAL_HEADERS) as player:
            events.receive_json()  # player.connected
            assert snapshot() == {**NO_PLAYER, "player_connected": True}  # idle

            player.send_json(STARTED)
            _receive(events, 2)  # started, queue
            playing = {
                "media_id": "42",
                "title": "Spring",
                "kind": "movie",
                "position_ms": 0,
                "duration_ms": 464000,
                "playing": True,
                "tracks": None,
                "artwork": None,
            }
            assert snapshot() == {**NO_PLAYER, "player_connected": True, "playback": playing, "queue": SPRING_QUEUE}

            player.send_json({"type": "paused", "position_ms": 5000})
            events.receive_json()
            paused = {**playing, "position_ms": 5000, "playing": False}
            assert snapshot()["playback"] == paused
            assert client.get("/player").json() == {
                "connected": True,
                "state": paused,
                "volume": None,
                "queue": SPRING_QUEUE,
            }


def test_a_whole_playback_gives_its_events_in_order_without_a_gap(client):
    with client.websocket_connect("/ws/events", headers=LOCAL_HEADERS) as events:
        first = events.receive_json()["seq"]
        with client.websocket_connect("/ws/player", headers=LOCAL_HEADERS) as player:
            player.send_json(STARTED)
            player.send_json({"type": "position", "position_ms": 1000, "duration_ms": 464000, "playing": True})
            player.send_json({"type": "paused", "position_ms": 1500})
            player.send_json({"type": "resumed", "position_ms": 1500})
            player.send_json({"type": "position", "position_ms": 90000, "duration_ms": 464000, "playing": True})  # seek
            player.send_json({"type": "volume", "level": 40, "muted": False})
            player.send_json({"type": "error", "code": "decode", "detail": "the audio track cannot be read"})
            player.send_json({"type": "stopped", "reason": "error", "position_ms": 90500})
            received = _receive(events, 11)
    assert [m["seq"] for m in received] == list(range(first + 1, first + 12))
    assert [_without_seq(m) for m in received] == [
        {"type": "player.connected"},
        {"type": "playback.started", **{k: v for k, v in STARTED.items() if k != "type"}, "artwork": None},
        {"type": "queue", **SPRING_QUEUE},
        {"type": "playback.position", "position_ms": 1000, "duration_ms": 464000},
        {"type": "playback.paused", "position_ms": 1500},
        {"type": "playback.resumed", "position_ms": 1500},
        {"type": "playback.position", "position_ms": 90000, "duration_ms": 464000},
        {"type": "volume", "level": 40, "muted": False},
        {"type": "playback.error", "code": "decode", "detail": "the audio track cannot be read"},
        {"type": "playback.stopped", "reason": "error", "position_ms": 90500},
        {"type": "queue", "items": [], "index": None},
    ]


def test_the_volume_is_kept_for_the_next_snapshot_even_after_the_player_left(client):
    with client.websocket_connect("/ws/events", headers=LOCAL_HEADERS) as events:
        events.receive_json()
        with client.websocket_connect("/ws/player", headers=LOCAL_HEADERS) as player:
            player.send_json({"type": "volume", "level": 70, "muted": True})
            assert _without_seq(_receive(events, 2)[1]) == {"type": "volume", "level": 70, "muted": True}
        events.receive_json()  # player.disconnected
    with client.websocket_connect("/ws/events", headers=LOCAL_HEADERS) as ws:
        assert ws.receive_json()["volume"] == {"level": 70, "muted": True}


def test_several_clients_get_the_same_events_and_a_reconnection_gets_the_state(client):
    with (
        client.websocket_connect("/ws/events", headers=LOCAL_HEADERS) as one,
        client.websocket_connect("/ws/events", headers=_device_headers(client)) as two,
    ):
        one.receive_json(), two.receive_json()
        with client.websocket_connect("/ws/player", headers=LOCAL_HEADERS) as player:
            player.send_json(STARTED)
            assert _receive(one, 3) == _receive(two, 3)  # player.connected, started, queue

            player.send_json({"type": "position", "position_ms": 30000, "duration_ms": 464000, "playing": True})
            one.receive_json(), two.receive_json()
            with client.websocket_connect("/ws/events", headers=LOCAL_HEADERS) as again:  # reconnects mid-playback
                snapshot = again.receive_json()
                assert snapshot["playback"]["position_ms"] == 30000 and snapshot["queue"] == SPRING_QUEUE
                player.send_json({"type": "paused", "position_ms": 31000})
                paused = again.receive_json()
                assert paused["seq"] == snapshot["seq"] + 1  # no gap after the snapshot
                assert paused == one.receive_json() == two.receive_json()


def test_a_new_media_stops_the_one_that_played(client):
    with client.websocket_connect("/ws/events", headers=LOCAL_HEADERS) as events:
        events.receive_json()
        with client.websocket_connect("/ws/player", headers=LOCAL_HEADERS) as player:
            player.send_json(STARTED)
            player.send_json({"type": "position", "position_ms": 3000, "duration_ms": 464000, "playing": True})
            _receive(events, 4)
            player.send_json({**STARTED, "media_id": "7", "title": "Sintel"})
            assert [_without_seq(m) for m in _receive(events, 3)] == [
                {"type": "playback.stopped", "reason": "stopped", "position_ms": 3000},
                {
                    "type": "playback.started",
                    "media_id": "7",
                    "title": "Sintel",
                    "kind": "movie",
                    "duration_ms": 464000,
                    "artwork": None,
                },
                {"type": "queue", "items": [{"media_id": "7", "title": "Sintel"}], "index": 0},
            ]


def test_a_player_that_leaves_while_playing_stops_the_playback(client):
    with client.websocket_connect("/ws/events", headers=LOCAL_HEADERS) as events:
        events.receive_json()
        with client.websocket_connect("/ws/player", headers=LOCAL_HEADERS) as player:
            player.send_json(STARTED)
            player.send_json({"type": "position", "position_ms": 8000, "duration_ms": 464000, "playing": True})
            _receive(events, 4)
        assert [_without_seq(m) for m in _receive(events, 3)] == [
            {"type": "playback.stopped", "reason": "error", "position_ms": 8000},
            {"type": "queue", "items": [], "index": None},
            {"type": "player.disconnected"},
        ]


def test_a_replaced_player_changes_nothing(client):
    with client.websocket_connect("/ws/events", headers=LOCAL_HEADERS) as events:
        events.receive_json()
        with client.websocket_connect("/ws/player", headers=LOCAL_HEADERS) as old:
            old.send_json(STARTED)
            _receive(events, 3)
            with client.websocket_connect("/ws/player", headers=LOCAL_HEADERS) as new:
                # The new player starts from nothing: the media of the old one is over.
                assert [m["type"] for m in _receive(events, 3)] == ["playback.stopped", "queue", "player.connected"]
                old.send_json({"type": "paused", "position_ms": 1})
                new.send_json({"type": "volume", "level": 10, "muted": False})
                assert events.receive_json()["type"] == "volume"  # the old report was dropped
        assert client.get("/player").json()["state"] is None


def test_messages_from_a_listener_are_ignored(client):
    with client.websocket_connect("/ws/events", headers=LOCAL_HEADERS) as events:
        events.receive_json()
        events.send_text("hello")
        events.send_bytes(b"\x00")
        events.send_json({"type": "playback.paused", "position_ms": 1})
        with client.websocket_connect("/ws/player", headers=LOCAL_HEADERS):
            assert events.receive_json()["type"] == "player.connected"


def test_garbage_from_the_player_publishes_nothing(client):
    with client.websocket_connect("/ws/events", headers=LOCAL_HEADERS) as events:
        events.receive_json()
        with client.websocket_connect("/ws/player", headers=LOCAL_HEADERS) as player:
            events.receive_json()
            for garbage in (
                {"type": "paused", "position_ms": 1},  # nothing plays yet
                {"type": "stopped", "reason": "stopped", "position_ms": 1},  # same
                {"type": "volume", "level": 101, "muted": False},
                {"type": "stopped", "reason": "tired", "position_ms": 1},
                {"type": "started", "title": "x", "kind": "", "duration_ms": 0},
                {"type": "seek"},
            ):
                player.send_json(garbage)
            player.send_json({"type": "volume", "level": 0, "muted": False})
            assert _without_seq(events.receive_json()) == {"type": "volume", "level": 0, "muted": False}


def test_a_client_that_does_not_read_is_dropped_without_blocking_the_others():
    async def scenario():
        hub = EventHub(dict, queue_size=3)
        slow, fast = hub.subscribe(), hub.subscribe()
        for _ in range(5):
            hub.publish("playback.position", position_ms=0, duration_ms=0)
            fast.get_nowait()  # this one keeps up
        assert hub.clients == 1
        return [slow.get_nowait() for _ in range(slow.qsize())]

    left = asyncio.run(scenario())
    assert len(left) == 1 and not isinstance(left[0], dict)  # only the end marker is left


def test_a_dropped_client_is_closed_so_that_it_reconnects():
    class FakeSocket:
        def __init__(self):
            self.sent, self.closed = [], None
            self.left = asyncio.Event()

        async def accept(self):
            pass

        async def receive(self):
            await self.left.wait()
            return {"type": "websocket.disconnect"}

        async def send_json(self, message):
            self.sent.append(message)
            await asyncio.sleep(0)  # let the publisher run while this client sends
            hub.publish("volume", level=1, muted=False)  # faster than this client sends
            hub.publish("volume", level=2, muted=False)

        async def close(self, code):
            self.closed = code

    hub = EventHub(dict, queue_size=2)
    ws = FakeSocket()
    asyncio.run(asyncio.wait_for(hub.serve(ws), 5))
    assert ws.sent[0]["type"] == "snapshot"
    assert ws.closed == TRY_AGAIN_LATER and hub.clients == 0


def test_a_client_whose_send_never_completes_is_dropped():
    class StuckSocket:
        closed = None

        async def accept(self):
            pass

        async def receive(self):
            await asyncio.Event().wait()  # never says it left

        async def send_json(self, message):
            if message["type"] != "snapshot":
                await asyncio.Event().wait()  # a full TCP buffer: never comes back

        async def close(self, code):
            self.closed = code

    async def scenario():
        hub = EventHub(dict, send_timeout=0.01)
        ws = StuckSocket()
        serving = asyncio.create_task(hub.serve(ws))
        await asyncio.sleep(0)
        hub.publish("volume", level=1, muted=False)
        await asyncio.wait_for(serving, 5)
        return ws.closed, hub.clients

    assert asyncio.run(scenario()) == (TRY_AGAIN_LATER, 0)


def test_a_late_position_does_not_bring_a_stopped_playback_back(client):
    with client.websocket_connect("/ws/events", headers=LOCAL_HEADERS) as events:
        events.receive_json()
        with client.websocket_connect("/ws/player", headers=LOCAL_HEADERS) as player:
            player.send_json(STARTED)
            player.send_json({"type": "stopped", "reason": "stopped", "position_ms": 2000})
            player.send_json({"type": "position", "position_ms": 1900, "duration_ms": 464000, "playing": True})
            player.send_json({"type": "volume", "level": 5, "muted": False})
            types = [m["type"] for m in _receive(events, 6)]
        assert types == ["player.connected", "playback.started", "queue", "playback.stopped", "queue", "volume"]
        assert client.get("/player").json()["state"] is None


def test_revoking_a_device_closes_its_sockets_only(client):
    def pair(name):
        code = client.post("/pairing").json()["code"]
        return client.post("/pair", json={"code": code, "device_name": name}).json()

    revoked, kept = pair("Old phone"), pair("Phone")
    with (
        client.websocket_connect("/ws/events", headers=bearer(revoked["token"])) as gone,
        client.websocket_connect("/ws/events", headers=bearer(kept["token"])) as other,
        client.websocket_connect("/ws/events", headers=LOCAL_HEADERS) as local,
    ):
        for ws in (gone, other, local):
            ws.receive_json()  # snapshot
        assert client.delete(f"/devices/{revoked['device_id']}").status_code == 204

        with pytest.raises(WebSocketDisconnect) as closed:
            gone.receive_json()
        assert closed.value.code == POLICY_VIOLATION
        with client.websocket_connect("/ws/player", headers=LOCAL_HEADERS):
            for ws in (other, local):  # still listening
                assert ws.receive_json()["type"] == "player.connected"

    with (
        pytest.raises(WebSocketDisconnect),
        client.websocket_connect("/ws/events", headers=bearer(revoked["token"])) as ws,
    ):
        ws.receive_json()


def test_a_device_revoked_during_the_handshake_is_not_served_as_the_local_client(client, monkeypatch):
    code = client.post("/pairing").json()["code"]
    token = client.post("/pair", json={"code": code, "device_name": "Phone"}).json()["token"]
    real = Auth.identify
    calls = []

    def revoked_after_the_first_check(self, conn):
        calls.append(1)
        return real(self, conn) if len(calls) == 1 else (None, None)

    monkeypatch.setattr(Auth, "identify", revoked_after_the_first_check)
    with pytest.raises(WebSocketDisconnect), client.websocket_connect("/ws/events", headers=bearer(token)) as ws:
        ws.receive_json()
    assert len(calls) == 2  # any_token, then the endpoint
