import httpx
from authed import LOCAL, authed, webdav
from dav_mock import flat_share, share_with_forbidden_folder

from mediad.api.app import create_app


def _tmdb_ok(request):
    return httpx.Response(
        200, json={"results": [{"id": 1, "title": "Found", "release_date": "2008-01-01", "vote_average": 7.0}]}
    )


def _counting_tmdb(status_code=200):
    """A TMDB stand-in that counts the requests it receives."""
    calls = []

    def handler(request):
        calls.append(request.url.params["query"])
        return _tmdb_ok(request) if status_code == 200 else httpx.Response(status_code)

    return httpx.MockTransport(handler), calls


def _add_source(client, url):
    return client.post("/sources", json=webdav(url, username="u", password="secret")).json()["id"]


def test_health():
    assert authed(create_app(LOCAL)).get("/health").json() == {"status": "ok"}


def test_scan_lists_only_videos_with_recognition_and_metadata(webdav_url):
    client = authed(create_app(LOCAL, tmdb_token="T", tmdb_transport=httpx.MockTransport(_tmdb_ok)))
    source = _add_source(client, webdav_url)

    body = client.post(f"/sources/{source}/scan").json()

    by_path = {i["path"]: i for i in body["items"]}
    assert sorted(by_path) == [
        "/Café 1x03.mkv",
        "/Films/Big.Buck.Bunny.2008.1080p.mkv",
        "/Series/Some Show/some.show.S01E02.mp4",
    ]
    movie = by_path["/Films/Big.Buck.Bunny.2008.1080p.mkv"]
    assert (movie["kind"], movie["title"], movie["year"]) == ("movie", "Big Buck Bunny", 2008)
    assert movie["metadata"]["title"] == "Found"
    assert by_path["/Series/Some Show/some.show.S01E02.mp4"]["episode"] == 2
    assert body["errors"] == []
    assert body["tmdb"] == "ok"
    assert "TMDB" in body["attribution"]


def test_scan_still_works_when_tmdb_is_down(webdav_url):
    transport, _ = _counting_tmdb(503)
    client = authed(create_app(LOCAL, tmdb_token="T", tmdb_transport=transport))
    source = _add_source(client, webdav_url)

    body = client.post(f"/sources/{source}/scan").json()

    assert len(body["items"]) == 3
    assert all(i["metadata"] is None for i in body["items"])
    assert body["tmdb"] == "unavailable"


def test_scan_stops_asking_tmdb_after_the_first_failure():
    transport, calls = _counting_tmdb(503)
    client = authed(
        create_app(
            LOCAL,
            tmdb_token="T",
            tmdb_transport=transport,
            webdav_transport=flat_share("a.2001.mkv", "b.2002.mkv", "c.2003.mkv"),
        )
    )
    source = _add_source(client, "http://nas/m")
    calls.clear()  # adding the source indexed it, and the enrichment asked TMDB too (#99)

    body = client.post(f"/sources/{source}/scan").json()

    assert len(body["items"]) == 3
    assert len(calls) == 1  # without the stop, every file would wait for its own timeout


def test_scan_looks_up_each_distinct_title_once():
    transport, calls = _counting_tmdb()
    names = ("show.S01E01.mkv", "show.S01E02.mkv", "show.S01E03.mkv", "Film.2008.mkv")
    client = authed(create_app(LOCAL, tmdb_token="T", tmdb_transport=transport, webdav_transport=flat_share(*names)))
    source = _add_source(client, "http://nas/m")
    calls.clear()  # adding the source indexed it, and the enrichment asked TMDB too (#99)

    body = client.post(f"/sources/{source}/scan").json()

    assert sorted(calls) == ["Film", "show"]  # 3 episodes, one search
    assert all(i["metadata"]["title"] == "Found" for i in body["items"])


def test_scan_without_a_tmdb_token_skips_metadata(webdav_url):
    client = authed(create_app(LOCAL))
    source = _add_source(client, webdav_url)
    body = client.post(f"/sources/{source}/scan").json()
    assert len(body["items"]) == 3
    assert all(i["metadata"] is None for i in body["items"])
    assert body["tmdb"] == "no_token"


def test_one_forbidden_folder_does_not_hide_the_rest_of_the_library():
    client = authed(create_app(LOCAL, webdav_transport=share_with_forbidden_folder()))
    source = _add_source(client, "http://nas/m")

    body = client.post(f"/sources/{source}/scan").json()

    assert [i["path"] for i in body["items"]] == ["/a.2008.mkv"]
    assert len(body["errors"]) == 1
    assert "403" in body["errors"][0]


def test_unreachable_source_gives_a_502_with_a_message():
    client = authed(create_app(LOCAL))
    source = _add_source(client, "http://127.0.0.1:9/media")
    response = client.post(f"/sources/{source}/scan")
    assert response.status_code == 502
    assert "cannot reach" in response.json()["detail"]


def test_unknown_source_is_a_404():
    assert authed(create_app(LOCAL)).post("/sources/nope/scan").status_code == 404


def test_passwords_are_never_returned(webdav_url):
    client = authed(create_app(LOCAL))
    _add_source(client, webdav_url)
    assert "secret" not in client.get("/sources").text


def test_a_login_inside_the_url_is_refused_and_never_stored():
    client = authed(create_app(LOCAL))
    response = client.post("/sources", json=webdav("http://me:secret@nas/webdav"))
    assert response.status_code == 422
    assert client.get("/sources").json() == []


def test_only_http_urls_are_accepted():
    client = authed(create_app(LOCAL))
    for url in ("ftp://nas/media", "file:///etc/passwd", "nas/media"):
        assert client.post("/sources", json=webdav(url)).status_code == 422
