"""Parental control through the API (#457): no route gives a child what it may not see, and there is no way out
of a child profile without its code.

`CONTENT` holds every GET route that gives content, with what it reaches. A new GET route belongs there, or in
`NO_CONTENT`: `test_every_get_route_is_in_one_of_the_tables` fails until it is listed.
"""

from collections.abc import Callable
from dataclasses import dataclass
from urllib.parse import quote

import pytest
from authed import LOCAL, LOCAL_HEADERS, authed, bearer
from fastapi.testclient import TestClient
from rated_library import (
    NOTES,
    PIN,
    RATINGS,
    SONG,
    UNKNOWN,
    VIDEOS,
    add_child,
    allowed_titles,
    build,
    change,
    ids,
    movie_path,
    subtitle_path,
    watch_as_child,
)

from mediad.api.app import create_app

MAXIMUM = 12  # of the child profile of these tests


@dataclass
class Library:
    """The id of everything in the library, read from the database: a child cannot list what it looks for."""

    movies: dict[str, int]
    series: dict[str, int]
    seasons: dict[str, int]
    media: dict[str, int]
    images: dict[str, int]


def listed(route: str, name: str) -> Callable[[TestClient, Library], set[str]]:
    """What a list holds, by its field `name`; its `total` must count the same items."""

    def reach(client: TestClient, library: Library) -> set[str]:
        body = client.get(route, params={"limit": 200}).json()
        assert body["total"] == len(body["items"])
        return {item[name] for item in body["items"]}

    return reach


def by_id(route: str, kind: str) -> Callable[[TestClient, Library], set[str]]:
    """What can be read one by one, with every id of the library; the others must answer 404."""

    def reach(client: TestClient, library: Library) -> set[str]:
        answers = {name: client.get(route.format(id=i)) for name, i in getattr(library, kind).items()}
        assert {answer.status_code for answer in answers.values()} <= {200, 404}
        return {name for name, answer in answers.items() if answer.status_code == 200}

    return reach


def streamed(client: TestClient, library: Library) -> set[str]:
    """Every file by its path: the videos, their subtitle files and the track."""
    files = [*VIDEOS, *map(subtitle_path, VIDEOS), SONG]
    answers = {path: client.get("/sources/1/stream", params={"path": path}) for path in files}
    assert {answer.status_code for answer in answers.values()} <= {200, 404}
    return {path for path, answer in answers.items() if answer.status_code == 200}


# What each route reaches, as names that hold the title ("Storm", "Storm Tales", a path, an image).
CONTENT = {
    "/movies": listed("/movies", "title"),
    "/movies/{movie_id}": by_id("/movies/{id}", "movies"),
    "/series": listed("/series", "title"),
    "/series/{series_id}": by_id("/series/{id}", "series"),
    "/seasons/{season_id}/episodes": by_id("/seasons/{id}/episodes", "seasons"),
    "/continue-watching": listed("/continue-watching", "title"),
    "/media": listed("/media", "path"),
    "/media/{media_id}/subtitles": by_id("/media/{id}/subtitles", "media"),
    "/images/{image_id}": by_id("/images/{id}?size=thumb", "images"),
    "/sources/{source_id}/stream": streamed,
}
# The GET routes that give nothing of the library to filter.
NO_CONTENT = {
    "/health",
    "/openapi.json",
    "/devices",
    "/sources",  # the name and the address of each source
    "/sources/{source_id}/index",  # counts of files
    "/folders",  # the folders of the computer, for the TV only: never a file
    "/player",  # what plays now
    "/profiles",
    "/profiles/active",
    "/profiles/{profile_id}/settings",
    "/avatars",
    "/avatars/{name}",
    "/extensions",
    "/extensions/{extension_id}/settings",  # what an extension asks for and the values chosen (#461)
    "/widgets",  # the home-screen cards of the extensions, never an item of the library (#466)
    "/extensions/{extension_id}/assets/{name:path}",  # an image of a widget
}


def may_see(name: str, maximum: int) -> bool:
    if name == SONG or name.startswith("embedded:"):  # the track and its cover
        return True
    rating = next((age for title, age in RATINGS.items() if title in name), None)  # None: UNKNOWN too
    return rating is not None and rating <= maximum


@pytest.fixture
def client(tmp_path):
    return build(tmp_path)


@pytest.fixture
def library(client, tmp_path):
    def named(sql: str) -> dict[str, int]:
        return ids(tmp_path, sql)

    return Library(
        movies=named("SELECT title, id FROM movie"),
        series=named("SELECT title, id FROM series"),
        seasons=named("SELECT s.title, n.id FROM season n JOIN series s ON s.id = n.series_id"),
        media=named("SELECT path, id FROM media"),
        images=named("SELECT url, id FROM image"),
    )


def with_token(client: TestClient, who: str) -> TestClient:
    """The TV (local token), or a phone paired through the whole flow."""
    if who == "tv":
        return client
    code = client.post("/pairing").json()["code"]
    token = client.post("/pair", json={"code": code, "device_name": "Phone"}).json()["token"]
    return TestClient(client.app, headers=bearer(token))


def started_everything(tmp_path, profile_id: int) -> None:
    """A resume point in every file, as if the profile had started each of them before."""
    change(
        tmp_path,
        "INSERT INTO progress (profile_id, media_id, position_ms, duration_ms, updated_at) "
        "SELECT ?, id, 60000, 600000, '2026-12-14T00:00:00Z' FROM media",
        profile_id,
    )


@pytest.mark.parametrize("who", ["tv", "phone"])
@pytest.mark.parametrize("route", CONTENT)
def test_no_route_gives_a_child_what_it_may_not_see(client, library, tmp_path, route, who):
    reach, caller = CONTENT[route], with_token(client, who)
    started_everything(tmp_path, 1)
    everything = reach(caller, library)  # as an adult
    assert all(any(title in name for name in everything) for title in RATINGS), everything

    child = watch_as_child(client, MAXIMUM)
    started_everything(tmp_path, child)
    assert reach(caller, library) == {name for name in everything if may_see(name, MAXIMUM)}

    client.post("/profiles/1/activate", headers={"X-Profile-Pin": PIN})
    assert reach(caller, library) == everything


def test_the_files_without_a_rating_are_part_of_the_table(client, library):
    """So the test above cannot pass because the library lost its special cases."""
    media = CONTENT["/media"](client, library)
    assert {UNKNOWN, SONG} <= media and {UNKNOWN, SONG} <= CONTENT["/sources/{source_id}/stream"](client, library)
    assert any(name.startswith("embedded:") for name in CONTENT["/images/{image_id}"](client, library))
    assert not may_see(UNKNOWN, 16) and may_see(SONG, 0)


def test_every_get_route_is_in_one_of_the_tables(client):
    routes = {route.path for route in client.app.routes if "GET" in (getattr(route, "methods", None) or ())}
    assert routes == CONTENT.keys() | NO_CONTENT, "list a new route in CONTENT or in NO_CONTENT"
    assert not CONTENT.keys() & NO_CONTENT


SHARE = "http://nas/media"


@pytest.fixture(params=["local folder", "share"])
def location(request, client, tmp_path) -> Callable[[str], str]:
    """Where the file at a path of the index really is, as a play command names it."""
    if request.param == "local folder":
        return lambda path: str(tmp_path / "library" / path[1:])
    change(tmp_path, "UPDATE source SET kind = 'webdav', url = ?", SHARE)  # the same index, on a share
    return lambda path: SHARE + quote(path)


@pytest.mark.parametrize("who", ["tv", "phone"])
def test_a_play_command_only_plays_what_a_child_may_see(client, location, who):
    caller = with_token(client, who)
    files = [*VIDEOS, SONG]

    def played() -> set[str]:
        """The files the player was asked to play, each one being sent by its real location."""
        done = set()
        with client.websocket_connect("/ws/player", headers=LOCAL_HEADERS) as player:
            for path in files:
                answer = caller.post("/player/play", json={"url": location(path), "title": "Film"})
                assert answer.status_code in (200, 404), answer.text
                if answer.status_code == 200:
                    assert player.receive_json() == {"type": "play", "url": location(path), "title": "Film"}
                    done.add(path)
        return done

    assert played() == set(files)
    watch_as_child(client, MAXIMUM)
    assert played() == {path for path in files if may_see(path, MAXIMUM)}
    client.post("/profiles/1/activate", headers={"X-Profile-Pin": PIN})
    assert played() == set(files)


def test_a_child_plays_nothing_by_another_name(client, location):
    """Everything but the location of a file it may see has one answer, the one of an unknown file."""
    allowed, hidden = location(movie_path("Meadow")), location(movie_path("Abyss"))
    urls = [
        hidden,
        hidden.lower(),
        hidden.replace("Films", "Films/../Films"),
        hidden.replace("Films", "Films/%2E%2E/Films"),
        f"{allowed}/../Abyss (2001).mkv",
        f"{allowed}?other",
        f"{allowed}#other",
        f"file:///{hidden}",
        f"edl://{hidden}",
        location(NOTES),  # on the disk, not in the index
        location("/Films/Nothing.mkv"),
        "http://elsewhere/film.mkv",
        f"http://elsewhere/sources/1/stream?path={quote(movie_path('Meadow'))}",
        f"http://nas.elsewhere/media{quote(movie_path('Meadow'))}",
        f"{SHARE}%2FFilms/Meadow (2001).mkv",
        "/Films/Meadow (2001).mkv",
        " ",
    ]
    watch_as_child(client, MAXIMUM)
    with client.websocket_connect("/ws/player", headers=LOCAL_HEADERS) as player:
        for url in urls:
            answer = client.post("/player/play", json={"url": url, "title": "Film"})
            assert (answer.status_code, answer.json()["code"]) == (404, "not_found"), url
            assert answer.json()["detail"] == "the library has no such media", url
        assert client.post("/player/play", json={"url": allowed, "title": "Film"}).status_code == 200
        assert player.receive_json()["url"] == allowed  # the first message: none of the others was sent


def test_a_child_plays_the_video_of_an_extension_it_may_see_by_its_address_only(client, tmp_path):
    """A video of an extension (#463) has no source route: the player opens the https address the extension gave."""
    change(tmp_path, "INSERT INTO source (kind, url, name, content) VALUES ('extension', '', 'Films', 'movies')")
    for title, rating in (("Clip", 10), ("Late", 16)):
        change(
            tmp_path,
            "INSERT INTO media (source_id, path, size, status, added_at, recognized_path, url) "
            "SELECT max(id), ?, 0, 'ok', '2026-12-21T00:00:00Z', ?, ? FROM source",
            title,
            title,
            f"https://videos.example/{title}.mp4",
        )
        change(
            tmp_path,
            "INSERT INTO movie (media_id, title, sort_title, age_rating) SELECT max(id), ?, ?, ? FROM media",
            title,
            title.lower(),
            rating,
        )
    watch_as_child(client, MAXIMUM)
    shown = [movie["title"] for movie in client.get("/movies").json()["items"]]
    assert "Clip" in shown and "Late" not in shown
    with client.websocket_connect("/ws/player", headers=LOCAL_HEADERS) as player:
        for url in [
            "https://videos.example/Late.mp4",  # above the rating of the child
            "https://videos.example/clip.mp4",
            "https://videos.example/Clip.mp4?other",
            "https://videos.example/Other.mp4",
        ]:
            assert client.post("/player/play", json={"url": url, "title": "Clip"}).status_code == 404, url
        assert (
            client.post("/player/play", json={"url": "https://videos.example/Clip.mp4", "title": "Clip"}).status_code
            == 200
        )
        assert player.receive_json()["url"] == "https://videos.example/Clip.mp4"


def test_a_lowered_rating_applies_to_the_next_request(client):
    def shown() -> list[str]:
        return [movie["title"] for movie in client.get("/movies").json()["items"]]

    tom = watch_as_child(client, 16)
    assert shown() == allowed_titles(16)
    client.post("/profiles/1/activate", headers={"X-Profile-Pin": PIN})
    lowered = {"name": "Tom", "is_child": True, "max_age_rating": 0}
    assert client.patch(f"/profiles/{tom}", json=lowered, headers={"X-Profile-Pin": PIN}).status_code == 200
    client.post(f"/profiles/{tom}/activate")
    assert shown() == allowed_titles(0)


def test_an_active_profile_made_a_child_is_limited_at_once(client):
    guest = client.post("/profiles", json={"name": "Guest"}).json()["id"]
    client.post(f"/profiles/{guest}/activate")
    body = {"name": "Guest", "is_child": True, "max_age_rating": 10, "pin": PIN}
    assert client.patch(f"/profiles/{guest}", json=body).status_code == 200
    assert client.get("/movies").json()["total"] == len(allowed_titles(10))
    assert client.post("/profiles/1/activate").status_code == 403


# Every request that would end the limits of the active child profile `{child}`, or prepare a way around them.
WAYS_OUT = [
    ("POST", "/profiles/1/activate", None),
    ("POST", "/profiles/{other}/activate", None),  # another child profile, with a higher rating
    ("POST", "/profiles", {"name": "Grown up"}),
    ("PATCH", "/profiles/{child}", {"name": "Tom"}),  # an adult now
    ("PATCH", "/profiles/{child}", {"name": "Tom", "is_child": True, "max_age_rating": 16, "pin": "1111"}),
    ("PATCH", "/profiles/{other}", {"name": "Lea"}),
    ("DELETE", "/profiles/{child}", None),
    ("DELETE", "/profiles/{other}", None),
    ("DELETE", "/profiles/1", None),
]


@pytest.mark.parametrize(
    "case", ["no code", "wrong code", "too many wrong codes", "after a restart", "phone with the code"]
)
def test_there_is_no_way_out_of_a_child_profile(client, tmp_path, case):
    other = add_child(client, 16, "Lea")
    child = watch_as_child(client, MAXIMUM)
    before = client.get("/profiles").json()

    caller, headers = client, {}
    if case == "wrong code":
        headers = {"X-Profile-Pin": "0000"}
    elif case == "too many wrong codes":
        for _ in range(5):
            client.post("/profiles/1/activate", headers={"X-Profile-Pin": "0000"})
        headers = {"X-Profile-Pin": PIN}  # even the right one
    elif case == "after a restart":
        caller = authed(create_app(LOCAL, db_path=tmp_path / "data" / "mediad.db"))
    elif case == "phone with the code":  # a phone changes no profile, code or not
        caller, headers = with_token(client, "phone"), {"X-Profile-Pin": PIN}

    for method, path, body in WAYS_OUT:
        answer = caller.request(method, path.format(child=child, other=other), json=body, headers=headers)
        assert answer.status_code in (403, 429), (method, path, answer.text)
        assert PIN not in answer.text

    assert caller.get("/profiles").json() == before
    assert caller.get("/profiles/active").json()["id"] == child
    assert caller.get("/movies").json()["total"] == len(allowed_titles(MAXIMUM))


def test_a_child_changes_its_theme_and_its_subtitles_without_the_code(client):
    child = watch_as_child(client, MAXIMUM)
    change = {"theme": "repere", "subtitle_size": 150}
    answer = client.patch(f"/profiles/{child}/settings", json=change)
    assert answer.status_code == 200
    assert change.items() <= answer.json().items()
