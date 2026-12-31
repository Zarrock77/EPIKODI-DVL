import time

import httpx
import pytest
from authed import LOCAL, authed, webdav
from dav_mock import flat_share
from fastapi.testclient import TestClient

from mediad.api.app import create_app

FILES = (
    "Films/The.Matrix.1999.mkv",
    "Films/Alien (1979).mkv",
    "Films/Big Buck Bunny 2008.mp4",
    "Films/test5.mkv",
    "Series/Show/Season 1/Show.S01E02.mkv",
    "Series/Show/Season 1/Show.S01E01.Pilot.mkv",
    "Series/Show/Season 2/Show.S02E01.mkv",
    "Series/Other + Co/Season 1/01.mkv",
)


@pytest.fixture
def client():
    client = authed(create_app(LOCAL, webdav_transport=flat_share(*FILES)))
    source = client.post("/sources", json=webdav("http://nas/m")).json()["id"]
    client.post(f"/sources/{source}/index")
    return client


def test_movies_sorted_by_title_without_articles(client):
    body = client.get("/movies").json()
    assert [m["title"] for m in body["items"]] == ["Alien", "Big Buck Bunny", "The Matrix"]
    assert (body["total"], body["limit"], body["offset"]) == (3, 50, 0)
    movie = body["items"][0]
    assert movie["year"] == 1979
    assert movie["stream_url"].endswith("/stream?path=/Films/Alien%20%281979%29.mkv")


def test_movies_sort_order_and_pagination(client):
    by_year = client.get("/movies", params={"sort": "year", "order": "desc", "limit": 2}).json()
    assert [m["year"] for m in by_year["items"]] == [2008, 1999]
    assert by_year["total"] == 3
    rest = client.get("/movies", params={"sort": "year", "order": "desc", "limit": 2, "offset": 2}).json()
    assert [m["year"] for m in rest["items"]] == [1979]
    assert client.get("/movies", params={"offset": 10}).json()["items"] == []


@pytest.mark.parametrize("params", [{"limit": 0}, {"limit": 201}, {"offset": -1}, {"sort": "id"}, {"order": "up"}])
def test_list_bounds_are_checked(client, params):
    response = client.get("/movies", params=params)
    assert response.status_code == 422
    assert response.json()["code"] == "invalid_body"


def test_one_movie_and_an_unknown_one(client):
    first = client.get("/movies").json()["items"][0]
    # not enriched (no TMDB token here): the metadata fields are there, with null values
    assert client.get(f"/movies/{first['id']}").json() == {
        **first,
        "runtime_ms": None,
        "overview": None,
        "age_rating": None,
        "rating": None,
        "genres": [],
        "cast": [],
        "match": None,
        "attribution": None,
        "poster_large": None,
        "backdrop": None,
        "license": None,  # only a video of an extension has them
        "author": None,
        "extension": None,
    }
    assert first["poster"] is None
    response = client.get("/movies/999")
    assert response.status_code == 404
    assert response.json() == {"detail": "no such movie", "code": "not_found"}


def test_series_with_seasons_and_episodes(client):
    series = client.get("/series").json()
    assert [(s["title"], s["season_count"], s["episode_count"]) for s in series["items"]] == [
        ("Other + Co", 1, 1),
        ("Show", 2, 3),
    ]
    show = client.get(f"/series/{series['items'][1]['id']}").json()
    assert [(n["number"], n["episode_count"]) for n in show["seasons"]] == [(1, 2), (2, 1)]
    episodes = client.get(f"/seasons/{show['seasons'][0]['id']}/episodes").json()
    assert [(e["number"], e["title"]) for e in episodes["items"]] == [(1, "Pilot"), (2, None)]
    assert episodes["items"][0]["stream_url"].endswith("path=/Series/Show/Season%201/Show.S01E01.Pilot.mkv")
    other = client.get(f"/series/{series['items'][0]['id']}").json()
    episode = client.get(f"/seasons/{other['seasons'][0]['id']}/episodes").json()["items"][0]
    assert "path=/Series/Other%20%2B%20Co/" in episode["stream_url"]  # a bare "+" would read as a space
    assert client.get("/series/999").json()["code"] == "not_found"
    assert client.get("/seasons/999/episodes").status_code == 404


def test_series_added_at_is_the_one_of_its_newest_episode():
    files = ["Series/Show/Season 1/Show.S01E01.mkv", "Series/Other/Season 1/Other.S01E01.mkv"]
    # read on every request: a file added to the list is found by the next index
    share = httpx.MockTransport(lambda request: flat_share(*files).handle_request(request))
    client = authed(create_app(LOCAL, webdav_transport=share))
    source = client.post("/sources", json=webdav("http://nas/m")).json()["id"]
    client.post(f"/sources/{source}/index")
    time.sleep(0.02)  # a later timestamp, even with a coarse clock
    files.append("Series/Show/Season 1/Show.S01E02.mkv")
    client.post(f"/sources/{source}/index")
    newest = client.get("/series", params={"sort": "added_at", "order": "desc"}).json()["items"]
    # by title, Other comes first; on a tie, the higher id (Other) would too
    assert [s["title"] for s in newest] == ["Show", "Other"]
    assert newest[0]["added_at"] > newest[1]["added_at"]


def test_files_to_review(client):
    body = client.get("/media", params={"to_review": True}).json()
    assert [(m["path"], m["to_review"]) for m in body["items"]] == [("/Films/test5.mkv", True)]
    assert client.get("/media").json()["total"] == len(FILES)


def test_empty_library():
    client = authed(create_app(LOCAL))
    empty = {"items": [], "total": 0, "limit": 50, "offset": 0}
    assert client.get("/media").json() == empty
    for route in ("/movies", "/series"):
        assert client.get(route).json() == {**empty, "attribution": None}


def test_a_device_token_may_read_and_no_token_is_refused():
    app = create_app(LOCAL)
    local = authed(app)
    code = local.post("/pairing").json()["code"]
    device = local.post("/pair", json={"code": code, "device_name": "phone"}).json()["token"]
    anonymous = TestClient(app)
    assert anonymous.get("/movies", headers={"Authorization": f"Bearer {device}"}).status_code == 200
    response = anonymous.get("/movies")
    assert response.status_code == 401
    assert response.json()["code"] == "unauthorized"


def test_one_page_of_1000_movies_is_fast():
    app = create_app(LOCAL, webdav_transport=flat_share(*(f"Movie {i:04d} ({1950 + i % 70}).mkv" for i in range(1000))))
    client = authed(app)
    source = client.post("/sources", json=webdav("http://nas/m")).json()["id"]
    client.post(f"/sources/{source}/index")
    start = time.perf_counter()
    body = client.get("/movies", params={"sort": "year", "offset": 500}).json()
    elapsed = time.perf_counter() - start
    assert body["total"] == 1000 and len(body["items"]) == 50
    assert elapsed < 0.5, elapsed


def test_every_error_has_a_code(client):
    response = client.delete("/movies")
    assert response.status_code == 405
    assert response.json()["code"] == "method_not_allowed"


def test_a_season_whose_files_are_gone_is_not_found():
    names = ["Series/Show/Season 1/Show.S01E01.mkv"]
    share = httpx.MockTransport(lambda request: flat_share(*names).handler(request))
    client = authed(create_app(LOCAL, webdav_transport=share))
    source = client.post("/sources", json=webdav("http://nas/m")).json()["id"]
    client.post(f"/sources/{source}/index")
    show = client.get("/series").json()["items"][0]["id"]
    season = client.get(f"/series/{show}").json()["seasons"][0]["id"]
    names.clear()  # the file disappears: the next index marks it missing
    client.post(f"/sources/{source}/index")
    assert client.get(f"/series/{show}").status_code == 404
    assert client.get(f"/seasons/{season}/episodes").json()["code"] == "not_found"
