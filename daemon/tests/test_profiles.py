import sqlite3
from contextlib import closing

import pytest
from authed import LOCAL, authed, bearer
from fastapi.testclient import TestClient

from mediad.api.app import create_app
from mediad.profiles import AVATAR_FOLDER, AVATARS


@pytest.fixture
def client():
    return authed(create_app(LOCAL))


def names(client) -> list[str]:
    return [profile["name"] for profile in client.get("/profiles").json()["items"]]


def active(client) -> str | None:
    """The name of the active profile, or None when the daemon answers that none is active."""
    response = client.get("/profiles/active")
    if response.status_code == 409:
        assert response.json()["code"] == "no_active_profile"
        return None
    return response.json()["name"]


def phone(client) -> TestClient:
    """A client of the same app with the token of a phone paired through the whole flow."""
    code = client.post("/pairing").json()["code"]
    token = client.post("/pair", json={"code": code, "device_name": "Phone"}).json()["token"]
    return TestClient(client.app, headers=bearer(token))


def test_a_fresh_install_has_one_profile_shown_with_its_initial(client):
    (profile,) = client.get("/profiles").json()["items"]
    assert (profile["name"], profile["avatar"], profile["avatar_url"]) == ("Profile 1", None, None)
    assert profile["created_at"].endswith("+00:00")


def test_the_first_profile_is_created_once_and_the_profiles_survive_a_restart(tmp_path):
    path = tmp_path / "mediad.db"
    authed(create_app(LOCAL, db_path=path)).post("/profiles", json={"name": "Guest"})
    assert names(authed(create_app(LOCAL, db_path=path))) == ["Profile 1", "Guest"]


def test_create_rename_and_change_the_avatar(client):
    created = client.post("/profiles", json={"name": "  Camille  ", "avatar": "fox"})
    assert created.status_code == 201
    body = created.json()
    assert (body["name"], body["avatar"], body["avatar_url"]) == ("Camille", "fox", "/avatars/fox")

    # A change sends what the profile should be: its name and its avatar.
    profile = f"/profiles/{body['id']}"
    renamed = client.patch(profile, json={"name": "Cam", "avatar": "fox"}).json()
    assert (renamed["name"], renamed["avatar"]) == ("Cam", "fox")
    logo = client.patch(profile, json={"name": "Cam", "avatar": "dvl"}).json()
    assert (logo["name"], logo["avatar_url"]) == ("Cam", "/avatars/dvl")
    initial = client.patch(profile, json={"name": "Cam", "avatar": None}).json()
    assert (initial["avatar"], initial["avatar_url"]) == (None, None)
    assert names(client) == ["Profile 1", "Cam"]


def test_a_change_without_an_avatar_goes_back_to_the_initial(client):
    fox = client.post("/profiles", json={"name": "Camille", "avatar": "fox"}).json()["id"]
    assert client.patch(f"/profiles/{fox}", json={"name": "Camille"}).json()["avatar"] is None


@pytest.mark.parametrize("name", ["", "   ", "x" * 31, None])
def test_an_empty_too_long_or_missing_name_is_refused(client, name):
    created = client.post("/profiles", json={"name": name})
    assert (created.status_code, created.json()["code"]) == (422, "invalid_body")
    assert client.patch("/profiles/1", json={"name": name}).status_code == 422
    assert names(client) == ["Profile 1"]


def test_a_name_of_30_characters_is_accepted(client):
    assert client.post("/profiles", json={"name": "x" * 30}).status_code == 201


def test_a_name_taken_whatever_the_case_is_a_409(client):
    camille = client.post("/profiles", json={"name": "Camille"}).json()["id"]
    for response in (
        client.post("/profiles", json={"name": "camille"}),
        client.patch("/profiles/1", json={"name": " CAMILLE "}),
    ):
        assert (response.status_code, response.json()["code"]) == (409, "name_taken")
    # A profile may change the case of its own name.
    assert client.patch(f"/profiles/{camille}", json={"name": "CAMILLE"}).json()["name"] == "CAMILLE"


@pytest.mark.parametrize("avatar", ["unicorn", "../migrations/0001_init", ""])
def test_an_unknown_avatar_is_a_400(client, avatar):
    created = client.post("/profiles", json={"name": "Guest", "avatar": avatar})
    assert (created.status_code, created.json()["code"]) == (400, "unknown_avatar")
    changed = client.patch("/profiles/1", json={"name": "Profile 1", "avatar": avatar})
    assert changed.json()["code"] == "unknown_avatar"


def test_an_unknown_profile_is_a_404(client):
    assert client.patch("/profiles/99", json={"name": "Guest"}).status_code == 404
    assert client.delete("/profiles/99").json()["code"] == "not_found"


def test_deleting_a_profile_deletes_its_data(tmp_path):
    path = tmp_path / "mediad.db"
    client = authed(create_app(LOCAL, db_path=path))
    guest = client.post("/profiles", json={"name": "Guest"}).json()["id"]
    with closing(sqlite3.connect(path)) as db:
        db.execute("INSERT INTO profile_setting VALUES (?, 'theme', 'veillee'), (1, 'theme', 'repere')", (guest,))
        db.commit()

    assert client.delete(f"/profiles/{guest}").status_code == 204

    assert names(client) == ["Profile 1"]
    with closing(sqlite3.connect(path)) as db:
        assert db.execute("SELECT profile_id, value FROM profile_setting").fetchall() == [(1, "repere")]


def test_the_last_profile_cannot_be_deleted(client):
    guest = client.post("/profiles", json={"name": "Guest"}).json()["id"]
    assert client.delete("/profiles/1").status_code == 204

    refused = client.delete(f"/profiles/{guest}")
    assert (refused.status_code, refused.json()["code"]) == (409, "last_profile")
    assert names(client) == ["Guest"]


def test_the_avatars_are_listed_with_a_label_and_served(client):
    avatars = client.get("/avatars").json()["items"]
    assert avatars[0] == {"name": "dvl", "label": "DVL logo", "url": "/avatars/dvl"}
    assert [avatar["name"] for avatar in avatars] == list(AVATARS)
    for avatar in avatars:
        image = client.get(avatar["url"])
        assert image.status_code == 200, avatar["name"]
        assert image.headers["content-type"] == "image/svg+xml"
        assert image.content.startswith(b"<svg")
    assert client.get("/avatars/unicorn").status_code == 404


def test_every_avatar_file_is_listed_and_every_listed_avatar_has_a_file():
    assert {path.stem for path in AVATAR_FOLDER.glob("*.svg")} == set(AVATARS)


def test_no_profile_is_active_until_the_tv_chooses_one(client):
    assert active(client) is None
    chosen = client.post("/profiles/1/activate")
    assert (chosen.status_code, chosen.json()["name"]) == (200, "Profile 1")
    assert active(client) == "Profile 1"


def test_a_phone_is_answered_for_the_profile_the_tv_chose(client):
    guest = client.post("/profiles", json={"name": "Guest"}).json()["id"]
    client.post(f"/profiles/{guest}/activate")

    assert active(phone(client)) == "Guest"
    assert phone(client).post("/profiles/1/activate").status_code == 403


def test_activating_an_unknown_profile_is_a_404_and_keeps_the_active_one(client):
    client.post("/profiles/1/activate")
    assert client.post("/profiles/99/activate").status_code == 404
    assert active(client) == "Profile 1"


def test_the_active_profile_survives_a_restart(tmp_path):
    path = tmp_path / "mediad.db"
    first = authed(create_app(LOCAL, db_path=path))
    guest = first.post("/profiles", json={"name": "Guest"}).json()["id"]
    first.post(f"/profiles/{guest}/activate")

    assert active(authed(create_app(LOCAL, db_path=path))) == "Guest"


def test_deleting_the_active_profile_makes_the_oldest_remaining_one_active(client):
    for name in ("Anna", "Ben"):
        client.post("/profiles", json={"name": name})
    ben = client.get("/profiles").json()["items"][2]["id"]
    client.post(f"/profiles/{ben}/activate")
    client.delete("/profiles/1")  # not the active one: nothing changes
    assert active(client) == "Ben"

    client.delete(f"/profiles/{ben}")
    assert active(client) == "Anna"


def test_deleting_a_profile_while_none_is_active_keeps_none_active(client):
    guest = client.post("/profiles", json={"name": "Guest"}).json()["id"]
    client.delete(f"/profiles/{guest}")
    assert active(client) is None


DEFAULT_SETTINGS = {
    "theme": "veillee",
    "subtitle_size": 100,
    "subtitle_color": "#FFFFFF",
    "subtitle_background": "#000000C7",
    "subtitle_delay_ms": 0,
}


def test_a_profile_starts_with_the_default_settings_and_a_phone_reads_them(client):
    assert client.get("/profiles/1/settings").json() == DEFAULT_SETTINGS
    assert phone(client).get("/profiles/1/settings").json() == DEFAULT_SETTINGS
    assert client.get("/profiles/99/settings").status_code == 404


def test_a_change_sets_only_the_keys_sent_and_null_resets_a_key(client):
    changed = client.patch("/profiles/1/settings", json={"theme": "repere", "subtitle_delay_ms": -250})
    assert changed.json() == {**DEFAULT_SETTINGS, "theme": "repere", "subtitle_delay_ms": -250}

    reset = client.patch("/profiles/1/settings", json={"theme": None, "subtitle_size": 150})
    assert reset.json() == {**DEFAULT_SETTINGS, "subtitle_size": 150, "subtitle_delay_ms": -250}
    assert client.get("/profiles/1/settings").json() == reset.json()


@pytest.mark.parametrize(
    "body",
    [
        {"font": "Comic"},  # unknown key
        {"theme": "neon"},  # unknown theme
        {"subtitle_color": "white"},
        {"subtitle_background": "#000"},
        {"subtitle_size": 10},
        {"subtitle_delay_ms": 3_600_000},
    ],
)
def test_an_unknown_key_or_a_wrong_value_is_a_422_and_changes_nothing(client, body):
    # The valid key sent with the wrong one is not saved either.
    assert client.patch("/profiles/1/settings", json={"subtitle_delay_ms": 100, **body}).status_code == 422
    assert client.get("/profiles/1/settings").json() == DEFAULT_SETTINGS


def test_the_settings_belong_to_their_profile_and_go_with_it(client):
    guest = client.post("/profiles", json={"name": "Guest"}).json()["id"]
    client.patch(f"/profiles/{guest}/settings", json={"theme": "repere"})
    assert client.get("/profiles/1/settings").json()["theme"] == "veillee"

    client.delete(f"/profiles/{guest}")
    again = client.post("/profiles", json={"name": "Guest"}).json()["id"]
    assert client.get(f"/profiles/{again}/settings").json() == DEFAULT_SETTINGS


def test_a_stored_value_no_longer_valid_gives_the_default_of_its_key(tmp_path):
    path = tmp_path / "mediad.db"
    client = authed(create_app(LOCAL, db_path=path))
    client.patch("/profiles/1/settings", json={"subtitle_delay_ms": 500})
    with closing(sqlite3.connect(path)) as db:  # a theme removed since, and a value that is not JSON
        db.execute("""INSERT INTO profile_setting VALUES (1, 'theme', '"neon"'), (1, 'subtitle_color', 'white')""")
        db.commit()

    expected = {**DEFAULT_SETTINGS, "subtitle_delay_ms": 500}
    assert client.get("/profiles/1/settings").json() == expected
    changed = client.patch("/profiles/1/settings", json={"subtitle_size": 150})
    assert changed.status_code == 200
    assert changed.json() == {**expected, "subtitle_size": 150}


def test_a_change_is_published_on_the_events_channel():
    # Entered: every WebSocket session runs on one event loop, as under uvicorn (see test_events.py).
    with authed(create_app(LOCAL)) as client, client.websocket_connect("/ws/events", headers=client.headers) as ws:
        seq = ws.receive_json()["seq"]  # the snapshot
        client.patch("/profiles/1/settings", json={})  # nothing changes: no event
        client.patch("/profiles/1/settings", json={"subtitle_size": 120})
        assert ws.receive_json() == {"type": "profile.settings_changed", "seq": seq + 1, "profile_id": 1}
