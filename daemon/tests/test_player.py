import pytest
from authed import LOCAL, LOCAL_HEADERS, authed
from starlette.websockets import WebSocketDisconnect

from mediad.api.app import create_app

PLAY = {"url": "http://nas/Films/Spring.mp4", "title": "Spring"}
REPORT = {"type": "position", "position_ms": 12000, "duration_ms": 90000, "playing": True}


def test_play_without_a_player_is_a_409():
    client = authed(create_app(LOCAL))
    response = client.post("/player/play", json=PLAY)
    assert (response.status_code, response.json()["code"]) == (409, "player_not_connected")
    assert client.get("/player").json() == {
        "connected": False,
        "state": None,
        "volume": None,
        "queue": {"items": [], "index": None},
    }


def test_play_is_forwarded_to_the_registered_player():
    client = authed(create_app(LOCAL))
    with client.websocket_connect("/ws/player", headers=LOCAL_HEADERS) as ws:
        assert client.post("/player/play", json=PLAY).status_code == 200
        assert ws.receive_json() == {"type": "play", **PLAY}


@pytest.mark.parametrize("action", ["pause", "resume"])
def test_pause_and_resume_are_forwarded_to_the_player(action):
    client = authed(create_app(LOCAL))
    assert client.post(f"/player/{action}").status_code == 409  # no player yet
    with client.websocket_connect("/ws/player", headers=LOCAL_HEADERS) as ws:
        assert client.post(f"/player/{action}").json() == {"status": "sent"}
        assert ws.receive_json() == {"type": action}


def test_play_needs_a_url_and_a_title():
    client = authed(create_app(LOCAL))
    with client.websocket_connect("/ws/player", headers=LOCAL_HEADERS):
        assert client.post("/player/play", json={"url": "", "title": "x"}).status_code == 422
        assert client.post("/player/play", json={"url": "http://x"}).status_code == 422


def test_position_reports_are_kept_and_garbage_is_ignored():
    client = authed(create_app(LOCAL))
    with client.websocket_connect("/ws/player", headers=LOCAL_HEADERS) as ws:
        ws.send_text("not json")
        ws.send_json({"type": "position", "position_ms": -1, "duration_ms": 1, "playing": True})
        ws.send_json({"type": "volume"})  # no level
        ws.send_json(REPORT)
        ws.send_json({**REPORT, "position_ms": 13000})
        # Reports are handled in order, so once the last one is visible the garbage was skipped.
        for _ in range(100):
            state = client.get("/player").json()["state"]
            if state and state["position_ms"] == 13000:
                break
        unknown_media = {"media_id": None, "title": None, "kind": None}
        assert client.get("/player").json() == {
            "connected": True,
            "state": {
                **unknown_media,
                "position_ms": 13000,
                "duration_ms": 90000,
                "playing": True,
                "tracks": None,
                "artwork": None,
            },
            "volume": None,
            "queue": {"items": [{"media_id": None, "title": None}], "index": 0},
        }


def test_the_player_is_forgotten_when_it_disconnects():
    client = authed(create_app(LOCAL))
    with client.websocket_connect("/ws/player", headers=LOCAL_HEADERS) as ws:
        ws.send_json(REPORT)
    assert client.get("/player").json()["connected"] is False
    assert client.get("/player").json()["state"] is None
    assert client.post("/player/play", json=PLAY).status_code == 409


def test_a_newer_player_replaces_the_previous_one():
    client = authed(create_app(LOCAL))
    with client.websocket_connect("/ws/player", headers=LOCAL_HEADERS) as old:
        with client.websocket_connect("/ws/player", headers=LOCAL_HEADERS) as new:
            with pytest.raises(WebSocketDisconnect) as closed:
                old.receive_json()  # the daemon closes the replaced socket
            assert closed.value.code == 1000
            client.post("/player/play", json=PLAY)
            assert new.receive_json()["type"] == "play"
        # The newer player left: the old one is not the registered player anymore.
        assert client.post("/player/play", json=PLAY).status_code == 409
        assert client.get("/player").json()["state"] is None
