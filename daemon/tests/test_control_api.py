"""The commands of the control API (ADR 0003, sections 7 and 8), relayed to a fake player on /ws/player."""

from contextlib import contextmanager

import pytest
from authed import LOCAL, LOCAL_HEADERS, authed, bearer
from fastapi.testclient import TestClient
from starlette.websockets import WebSocketDisconnect

from mediad.api.app import create_app

STARTED = {"type": "started", "media_id": "42", "title": "Spring", "kind": "movie", "duration_ms": 90000}
POSITION = {"type": "position", "position_ms": 12000, "duration_ms": 90000, "playing": True}
VOLUME = {"type": "volume", "level": 70, "muted": False}
TRACKS = {
    "audio": [{"id": "1", "language": "eng", "title": None}, {"id": "2", "language": "fra", "title": "Stereo"}],
    "subtitles": [{"id": "3", "language": "fra", "title": None}],
    "audio_id": "1",
    "subtitle_id": None,
}

PLAY = {"url": "http://nas/Films/Spring.mp4", "title": "Spring"}

# Route, body, and the message the player receives.
COMMANDS = [
    ("/player/play", PLAY, {"type": "play", **PLAY}),
    ("/player/pause", None, {"type": "pause"}),
    ("/player/resume", None, {"type": "resume"}),
    ("/player/stop", None, {"type": "stop"}),
    ("/player/seek", {"position_ms": 60000}, {"type": "seek", "position_ms": 60000}),
    ("/player/volume", {"level": 40}, {"type": "volume", "level": 40, "muted": False}),
    ("/player/audio-track", {"id": "2"}, {"type": "audio_track", "id": "2"}),
    ("/player/subtitles", {"id": "3"}, {"type": "subtitles", "id": "3"}),
    ("/player/subtitles", {"id": None}, {"type": "subtitles", "id": None}),
    ("/remote/key", {"key": "ok"}, {"type": "key", "key": "ok"}),
]
KEYS = ["up", "down", "left", "right", "ok", "back", "home", "play_pause"]


@pytest.fixture
def client():
    # Entered: every WebSocket session runs on one event loop, as under uvicorn (see test_events.py).
    with authed(create_app(LOCAL)) as client:
        yield client


@contextmanager
def player(client, *reports):
    """A fake player on /ws/player, yielded once the daemon has applied `reports`."""
    with (
        client.websocket_connect("/ws/events", headers=LOCAL_HEADERS) as events,
        client.websocket_connect("/ws/player", headers=LOCAL_HEADERS) as ws,
    ):
        for report in reports:
            ws.send_json(report)
        # Reports are applied in order: once this one comes back as an event, the others are applied.
        ws.send_json({"type": "error", "code": "barrier", "detail": ""})
        while events.receive_json().get("code") != "barrier":
            pass
        yield ws


def _post(client, route, body, headers=None):
    return client.post(route, json=body, headers=headers) if body is not None else client.post(route, headers=headers)


def _paired_phone(client):
    """Pairs a phone through the whole flow; returns its device id and Authorization headers."""
    code = client.post("/pairing").json()["code"]
    body = client.post("/pair", json={"code": code, "device_name": "Phone"}).json()
    return body["device_id"], bearer(body["token"])


@pytest.mark.parametrize(("route", "body", "_"), COMMANDS)
def test_without_a_player_every_command_is_a_409_player_not_connected(client, route, body, _):
    response = _post(client, route, body)
    assert response.status_code == 409
    assert response.json() == {"detail": "no player is connected", "code": "player_not_connected"}


@pytest.mark.parametrize(("route", "body", "message"), COMMANDS)
def test_each_command_sends_its_message_to_the_player(client, route, body, message):
    with player(client, STARTED, POSITION, VOLUME) as ws:
        response = _post(client, route, body)
        assert response.status_code == 200, response.json()
        assert response.json() == {"status": "sent"}
        assert ws.receive_json() == message


@pytest.mark.parametrize(
    ("body", "position_ms"),
    [
        ({"delta_ms": 10000}, 22000),
        ({"delta_ms": -10000}, 2000),
        ({"delta_ms": -60000}, 0),  # not before the start
        ({"delta_ms": 600000}, 90000),  # not after the end
        ({"position_ms": 600000}, 90000),
    ],
)
def test_a_seek_is_sent_as_a_position_within_the_media(client, body, position_ms):
    with player(client, STARTED, POSITION) as ws:
        assert client.post("/player/seek", json=body).status_code == 200
        assert ws.receive_json() == {"type": "seek", "position_ms": position_ms}


def test_a_seek_has_only_the_player_s_end_while_the_duration_is_unknown(client):
    with player(client, {**POSITION, "duration_ms": 0}) as ws:
        client.post("/player/seek", json={"delta_ms": 600000})
        assert ws.receive_json() == {"type": "seek", "position_ms": 612000}
        client.post("/player/seek", json={"position_ms": 2**63 - 1})
        # No further than the desktop app goes: it ignores a seek past what a Dart Duration holds.
        assert ws.receive_json() == {"type": "seek", "position_ms": 9223372036854775}


@pytest.mark.parametrize(
    ("body", "volume"),
    [
        ({"delta": -5}, {"level": 65, "muted": False}),
        ({"delta": 50}, {"level": 100, "muted": False}),  # at most 100
        ({"muted": True}, {"level": 70, "muted": True}),  # muting keeps the level
    ],
)
def test_the_volume_is_sent_whole(client, body, volume):
    with player(client, VOLUME) as ws:
        assert client.post("/player/volume", json=body).status_code == 200
        assert ws.receive_json() == {"type": "volume", **volume}


@pytest.mark.parametrize("body", [{"delta": 5}, {"level": 30}])
def test_a_volume_change_unmutes(client, body):
    with player(client, {**VOLUME, "muted": True}) as ws:
        client.post("/player/volume", json=body)
        assert ws.receive_json()["muted"] is False


def test_the_volume_needs_a_reported_volume(client):
    with player(client):
        response = client.post("/player/volume", json={"delta": 5})
    assert response.status_code == 409
    assert response.json()["code"] == "volume_unknown"


@pytest.mark.parametrize(
    ("route", "body"),
    [
        ("/player/seek", {"position_ms": 0}),
        ("/player/seek", {"delta_ms": 1000}),
        ("/player/audio-track", {"id": "2"}),
        ("/player/subtitles", {"id": None}),
    ],
)
def test_a_command_on_the_media_needs_one_that_plays(client, route, body):
    with player(client, VOLUME):
        response = client.post(route, json=body)
    assert response.status_code == 409
    assert response.json() == {"detail": "nothing is playing", "code": "nothing_playing"}


@pytest.mark.parametrize(
    ("route", "body"),
    [
        ("/player/seek", {}),
        ("/player/seek", {"position_ms": 1000, "delta_ms": 1000}),
        ("/player/seek", {"position_ms": -1}),
        ("/player/volume", {}),
        ("/player/volume", {"level": 40, "muted": True}),
        ("/player/volume", {"level": 101}),
        ("/player/volume", {"delta": -101}),
        ("/player/audio-track", {}),
        ("/player/audio-track", {"id": ""}),
        ("/player/audio-track", {"id": None}),
        ("/player/subtitles", {}),  # `id` is required, null to turn them off
    ],
)
def test_an_invalid_body_is_a_422(client, route, body):
    with player(client, STARTED, VOLUME):
        response = client.post(route, json=body)
    assert response.status_code == 422
    assert response.json()["code"] == "invalid_body"


def test_the_tracks_are_kept_and_published(client):
    with client.websocket_connect("/ws/events", headers=LOCAL_HEADERS) as events:
        events.receive_json()  # snapshot
        with player(client, STARTED, {"type": "tracks", **TRACKS}):
            assert client.get("/player").json()["state"]["tracks"] == TRACKS
            received = [events.receive_json() for _ in range(4)]
            assert [m["type"] for m in received] == ["player.connected", "playback.started", "queue", "playback.tracks"]
            assert {k: v for k, v in received[3].items() if k != "seq"} == {"type": "playback.tracks", **TRACKS}
        with player(client, STARTED):  # a new media has no tracks until the player reports them
            assert client.get("/player").json()["state"]["tracks"] is None


def test_tracks_are_ignored_while_nothing_plays(client):
    with player(client, {"type": "tracks", **TRACKS}):
        assert client.get("/player").json()["state"] is None


def test_malformed_tracks_are_ignored(client):
    bad = {"type": "tracks", **TRACKS, "audio": [{"id": ""}]}
    with player(client, STARTED, bad):
        assert client.get("/player").json()["state"]["tracks"] is None


@pytest.mark.parametrize("key", KEYS)
def test_each_key_of_the_remote_is_relayed_even_while_nothing_plays(client, key):
    with player(client) as ws:
        assert client.post("/remote/key", json={"key": key}).json() == {"status": "sent"}
        assert ws.receive_json() == {"type": "key", "key": key}


def test_a_key_pressed_without_a_player_is_never_delivered_later(client):
    assert client.post("/remote/key", json={"key": "down"}).json()["code"] == "player_not_connected"
    with player(client) as ws:
        client.post("/remote/key", json={"key": "up"})
        assert ws.receive_json() == {"type": "key", "key": "up"}  # the first message: `down` was dropped


@pytest.mark.parametrize("body", [{}, {"key": "enter"}, {"key": "UP"}, {"key": None}, {"key": ["up"]}])
def test_an_unknown_key_is_a_422(client, body):
    with player(client):
        response = client.post("/remote/key", json=body)
    assert response.status_code == 422
    assert response.json()["code"] == "invalid_body"


@pytest.mark.parametrize(("route", "body", "message"), COMMANDS)
def test_a_paired_phone_sends_every_command(client, route, body, message):
    _, phone = _paired_phone(client)
    with player(client, STARTED, POSITION, VOLUME) as ws:
        assert _post(client, route, body, headers=phone).status_code == 200
        assert ws.receive_json() == message


@pytest.mark.parametrize(("route", "body", "_"), COMMANDS)
def test_without_a_token_or_from_a_revoked_phone_a_command_is_a_401_and_never_sent(client, route, body, _):
    device_id, revoked = _paired_phone(client)
    assert client.delete(f"/devices/{device_id}").status_code == 204
    anonymous = TestClient(client.app)
    with player(client) as ws:
        for refused in (_post(anonymous, route, body), _post(client, route, body, headers=revoked)):
            assert refused.status_code == 401
            assert refused.json()["code"] == "unauthorized"
        client.post("/player/pause")
        assert ws.receive_json() == {"type": "pause"}  # the first message: the refused ones never went


def test_a_phone_cannot_register_as_the_player(client):
    _, phone = _paired_phone(client)
    with pytest.raises(WebSocketDisconnect), client.websocket_connect("/ws/player", headers=phone) as ws:
        ws.receive_json()
    assert client.get("/player").json()["connected"] is False
