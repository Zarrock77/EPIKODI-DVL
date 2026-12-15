import getpass
import logging
import sqlite3
from contextlib import closing

import pytest
from authed import LOCAL, authed, bearer
from fastapi.testclient import TestClient

from mediad.__main__ import main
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


# Child profiles (#453). The whole table of routes against a child profile is in test_parental_control.py (#457).

PIN = "2580"
TOM = {"name": "Tom", "is_child": True, "max_age_rating": 10, "pin": PIN}


def code(pin: str) -> dict:
    return {"X-Profile-Pin": pin}


def add_child(client, **fields) -> int:
    created = client.post("/profiles", json={**TOM, **fields})
    assert created.status_code == 201, created.text
    return created.json()["id"]


def refusal(response) -> tuple[int, str]:
    return response.status_code, response.json()["code"]


def test_a_child_profile_shows_its_rating_and_never_its_code(client):
    created = client.post("/profiles", json=TOM)
    assert (created.json()["is_child"], created.json()["max_age_rating"]) == (True, 10)
    adult, child = client.get("/profiles").json()["items"]
    assert (adult["is_child"], adult["max_age_rating"]) == (False, None)
    assert child == created.json()
    assert set(child) == {"id", "name", "avatar", "avatar_url", "created_at", "is_child", "max_age_rating"}


@pytest.mark.parametrize(
    "fields",
    [
        {"pin": None},  # a new child profile needs a code
        {"pin": "258"},
        {"pin": "25800"},
        {"pin": "25a0"},
        {"pin": "²580"},  # a digit for str.isdigit, not a key of a remote
        {"max_age_rating": None},
        {"max_age_rating": 18},
        {"max_age_rating": 11},
        {"is_child": False},  # an adult with a rating and a code
    ],
)
def test_a_child_profile_needs_a_known_rating_and_a_code_of_4_digits(client, fields):
    refused = client.post("/profiles", json={**TOM, **fields})
    assert refusal(refused) == (422, "invalid_body")
    if fields.get("pin"):
        assert fields["pin"] not in refused.text
    assert names(client) == ["Profile 1"]


def test_leaving_a_child_profile_needs_its_code(client):
    tom = add_child(client)
    assert client.post(f"/profiles/{tom}/activate").status_code == 200  # entering it needs none

    assert refusal(client.post("/profiles/1/activate")) == (403, "pin_required")
    assert refusal(client.post("/profiles/1/activate", headers=code("0000"))) == (403, "wrong_pin")
    assert client.post(f"/profiles/{tom}/activate").status_code == 200  # the same profile again: nothing is left
    assert active(client) == "Tom"

    assert client.post("/profiles/1/activate", headers=code(PIN)).status_code == 200
    assert active(client) == "Profile 1"


def test_one_child_profile_cannot_be_left_for_another_one_without_the_code(client):
    tom, lea = add_child(client), add_child(client, name="Lea", max_age_rating=16, pin="1111")
    client.post(f"/profiles/{tom}/activate")
    assert refusal(client.post(f"/profiles/{lea}/activate")) == (403, "pin_required")
    # The code of the profile to leave, not the one of the profile to enter.
    assert refusal(client.post(f"/profiles/{lea}/activate", headers=code("1111"))) == (403, "wrong_pin")
    assert client.post(f"/profiles/{lea}/activate", headers=code(PIN)).status_code == 200


def test_the_code_is_still_needed_after_a_restart(tmp_path):
    path = tmp_path / "mediad.db"
    first = authed(create_app(LOCAL, db_path=path))
    first.post(f"/profiles/{add_child(first)}/activate")

    again = authed(create_app(LOCAL, db_path=path))
    assert refusal(again.post("/profiles/1/activate")) == (403, "pin_required")
    assert again.post("/profiles/1/activate", headers=code(PIN)).status_code == 200


def test_no_profile_is_created_changed_or_deleted_while_a_child_profile_is_active(client):
    tom = add_child(client)
    client.post(f"/profiles/{tom}/activate")
    for response in (
        client.post("/profiles", json={"name": "Guest"}),
        client.patch("/profiles/1", json={"name": "Renamed"}, headers=code(PIN)),
        client.patch(f"/profiles/{tom}", json={**TOM, "max_age_rating": 16}, headers=code(PIN)),
        client.delete("/profiles/1", headers=code(PIN)),
        client.delete(f"/profiles/{tom}", headers=code(PIN)),
    ):
        assert refusal(response) == (403, "child_profile_active")
    assert names(client) == ["Profile 1", "Tom"]


def test_an_adult_profile_needs_the_code_to_change_or_delete_a_child_profile(client):
    tom = f"/profiles/{add_child(client)}"
    client.post("/profiles/1/activate")
    change = {"name": "Thomas", "avatar": "fox", "is_child": True, "max_age_rating": 12}

    for headers, expected in (({}, "pin_required"), (code("0000"), "wrong_pin")):
        assert refusal(client.patch(tom, json=change, headers=headers)) == (403, expected)
        assert refusal(client.delete(tom, headers=headers)) == (403, expected)
    assert names(client) == ["Profile 1", "Tom"]

    changed = client.patch(tom, json=change, headers=code(PIN)).json()
    assert {key: changed[key] for key in change} == change
    assert client.delete(tom, headers=code(PIN)).status_code == 204
    assert names(client) == ["Profile 1"]


def test_a_change_without_a_new_code_keeps_the_old_one(client):
    tom = f"/profiles/{add_child(client)}"
    client.patch(tom, json={**TOM, "pin": None}, headers=code(PIN))
    assert client.patch(tom, json={**TOM, "pin": "1234"}, headers=code(PIN)).status_code == 200
    assert refusal(client.delete(tom, headers=code(PIN))) == (403, "wrong_pin")
    assert client.delete(tom, headers=code("1234")).status_code == 204


def test_a_child_profile_can_become_an_adult_one_and_back(client):
    tom = f"/profiles/{add_child(client)}"
    grown = client.patch(tom, json={"name": "Tom"}, headers=code(PIN)).json()
    assert (grown["is_child"], grown["max_age_rating"]) == (False, None)
    assert client.patch(tom, json={"name": "Thomas"}).status_code == 200  # no code any more
    assert refusal(client.patch(tom, json={**TOM, "pin": None})) == (422, "invalid_body")  # the old code is gone
    assert client.patch(tom, json=TOM).json()["is_child"] is True


def test_the_theme_and_the_subtitles_of_a_child_profile_need_no_code(client):
    tom = add_child(client)
    client.post(f"/profiles/{tom}/activate")
    changed = client.patch(f"/profiles/{tom}/settings", json={"theme": "repere", "subtitle_size": 150})
    assert (changed.status_code, changed.json()["theme"], changed.json()["subtitle_size"]) == (200, "repere", 150)


def test_there_is_always_an_adult_profile(client):
    add_child(client)
    assert refusal(client.delete("/profiles/1")) == (409, "last_adult_profile")
    assert refusal(client.patch("/profiles/1", json={**TOM, "name": "Profile 1"})) == (409, "last_adult_profile")
    client.post("/profiles", json={"name": "Guest"})
    assert client.patch("/profiles/1", json={**TOM, "name": "Profile 1"}).status_code == 200


def test_five_wrong_codes_block_the_code_of_that_profile_for_five_minutes():
    now = 1000.0
    client = authed(create_app(LOCAL, clock=lambda: now))
    tom, lea = add_child(client), add_child(client, name="Lea")
    client.post(f"/profiles/{tom}/activate")
    for _ in range(5):
        assert refusal(client.post("/profiles/1/activate", headers=code("0000"))) == (403, "wrong_pin")

    blocked = client.post("/profiles/1/activate", headers=code(PIN))  # even the right code
    assert refusal(blocked) == (429, "too_many_attempts")
    assert blocked.headers["retry-after"] == "300"
    now += 300
    assert client.post("/profiles/1/activate", headers=code(PIN)).status_code == 200

    # The count is per profile and for every protected route, and the right code sets it back to 0.
    for _ in range(4):
        client.patch(f"/profiles/{tom}", json=TOM, headers=code("0000"))
    assert client.patch(f"/profiles/{tom}", json=TOM, headers=code(PIN)).status_code == 200
    for _ in range(5):
        client.delete(f"/profiles/{tom}", headers=code("0000"))
    assert client.delete(f"/profiles/{tom}", headers=code(PIN)).status_code == 429
    assert client.delete(f"/profiles/{lea}", headers=code(PIN)).status_code == 204
    now += 300
    assert client.delete(f"/profiles/{tom}", headers=code(PIN)).status_code == 204


def test_a_request_without_a_code_is_not_a_wrong_code(client):
    client.post(f"/profiles/{add_child(client)}/activate")
    for _ in range(6):
        assert refusal(client.post("/profiles/1/activate")) == (403, "pin_required")
    assert client.post("/profiles/1/activate", headers=code(PIN)).status_code == 200


def test_the_code_is_in_no_answer_no_log_and_not_in_the_database(tmp_path, caplog):
    caplog.set_level(logging.DEBUG)
    client = authed(create_app(LOCAL, db_path=tmp_path / "mediad.db"))
    answers = [client.post("/profiles", json=TOM), client.get("/profiles")]
    tom = answers[0].json()["id"]
    answers += [
        client.post(f"/profiles/{tom}/activate"),
        client.post("/profiles/1/activate", headers=code("9753")),
        client.post("/profiles/1/activate", headers=code(PIN)),
        client.post("/profiles", json={**TOM, "name": "Lea", "max_age_rating": 99}),
    ]
    for answer in answers:
        assert PIN not in answer.text and "9753" not in answer.text
    assert "wrong code" in caplog.text
    assert PIN not in caplog.text and "9753" not in caplog.text

    with closing(sqlite3.connect(tmp_path / "mediad.db")) as db:
        ((stored,),) = db.execute("SELECT pin_hash FROM profile WHERE is_child = 1").fetchall()
        dump = "\n".join(db.iterdump())
    assert PIN.encode() not in stored and f"'{PIN}'" not in dump


def test_two_profiles_with_the_same_code_have_two_hashes(tmp_path):
    path = tmp_path / "mediad.db"
    client = authed(create_app(LOCAL, db_path=path))
    add_child(client), add_child(client, name="Lea")
    with closing(sqlite3.connect(path)) as db:
        assert db.execute("SELECT count(DISTINCT pin_hash) FROM profile WHERE is_child = 1").fetchone() == (2,)


def test_a_change_of_the_active_profile_is_published_and_in_the_snapshot():
    with authed(create_app(LOCAL)) as client, client.websocket_connect("/ws/events", headers=client.headers) as ws:
        snapshot = ws.receive_json()
        assert snapshot["profile_id"] is None
        seq = snapshot["seq"]
        tom = add_child(client)  # not the active one: no event

        def event(profile_id: int) -> dict:
            nonlocal seq
            seq += 1
            return {"type": "profile.changed", "seq": seq, "profile_id": profile_id}

        client.post(f"/profiles/{tom}/activate")
        assert ws.receive_json() == event(tom)
        client.post(f"/profiles/{tom}/activate")  # already active: nothing changed, so no event
        client.post("/profiles/1/activate")  # refused
        client.post("/profiles/1/activate", headers=code(PIN))
        assert ws.receive_json() == event(1)
        client.patch("/profiles/1", json={"name": "Anna"})
        assert ws.receive_json() == event(1)
        client.post("/profiles", json={"name": "Ben"})
        client.delete("/profiles/1")  # the oldest remaining one takes over
        assert ws.receive_json() == event(tom)

        with client.websocket_connect("/ws/events", headers=client.headers) as late:
            assert late.receive_json()["profile_id"] == tom


@pytest.fixture
def typed(monkeypatch):
    """What the parent types at the prompts of `mediad set-child-code`, in order."""
    answers: list[str] = []
    monkeypatch.setattr(getpass, "getpass", lambda prompt: answers.pop(0))
    return answers


def test_a_forgotten_code_is_replaced_on_the_computer_of_the_daemon(tmp_path, monkeypatch, capsys, typed):
    path = tmp_path / "mediad.db"
    client = authed(create_app(LOCAL, db_path=path))  # running meanwhile
    client.post(f"/profiles/{add_child(client)}/activate")

    typed += ["1234", "1234"]
    assert main(["set-child-code", "tom"]) == 0
    assert "1234" not in capsys.readouterr().out

    assert refusal(client.post("/profiles/1/activate", headers=code(PIN))) == (403, "wrong_pin")
    assert client.post("/profiles/1/activate", headers=code("1234")).status_code == 200


@pytest.mark.parametrize(
    ("name", "answers", "reason"),
    [
        ("Tom", ["12"], "4 digits"),
        ("Tom", ["1234", "1235"], "differ"),
        ("Profile 1", ["1234", "1234"], "no child profile"),  # an adult profile has no code
        ("Nobody", ["1234", "1234"], "no child profile"),
    ],
)
def test_a_code_not_replaced_says_why(tmp_path, capsys, typed, name, answers, reason):
    client = authed(create_app(LOCAL, db_path=tmp_path / "mediad.db"))
    client.post(f"/profiles/{add_child(client)}/activate")
    typed += answers
    assert main(["set-child-code", name]) == 1
    assert reason in capsys.readouterr().err
    assert client.post("/profiles/1/activate", headers=code(PIN)).status_code == 200


def test_replacing_a_code_creates_no_database(tmp_path, capsys):
    assert main(["set-child-code", "Tom"]) == 1
    assert "no database" in capsys.readouterr().err
    assert list(tmp_path.iterdir()) == []
