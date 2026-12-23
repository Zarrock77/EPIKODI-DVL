"""The library offline and with failing providers (#281): browsing answers from the database and the cache."""

import logging

import httpx
import pytest
from authed import LOCAL, authed, webdav
from dav_mock import flat_share
from tmdb_mock import FakeTmdb, image_bytes

from mediad.api.app import create_app

FILES = ("Films/Alien (1979).mkv", "Series/Show/Season 1/Show.S01E01.mkv")
NEW = "Films/Big Buck Bunny 2008.mp4"  # added once the provider fails


def _raise(error):
    def fail(request):
        raise error(f"{error.__name__} in the test", request=request)

    return fail


def _api_only(answer):
    return lambda request: None if request.url.host == "image.tmdb.org" else answer(request)


FAILURES = {  # a failure answers a request, or None to let the fake TMDB answer it
    "no connection": _raise(httpx.ConnectError),  # both hosts
    "timeout": _raise(httpx.ReadTimeout),
    "HTTP 500": _api_only(lambda request: httpx.Response(500)),
    "token rejected": _api_only(lambda request: httpx.Response(401, json={"status_message": "Invalid API key"})),
    "malformed JSON": _api_only(lambda request: httpx.Response(200, content=b'{"results": [')),
    "JSON of another shape": _api_only(lambda request: httpx.Response(200, json={"results": [{"name": "no id"}]})),
    "image host down": lambda r: _raise(httpx.ConnectError)(r) if r.url.host == "image.tmdb.org" else None,
}  # fmt: skip


class Provider:
    """The fake TMDB behind a switchable failure; `failed` lists the requests the failure answered."""

    def __init__(self) -> None:
        self.fake, self.failure, self.failed = FakeTmdb(), None, []
        self.transport = httpx.MockTransport(self._handle)

    def _handle(self, request: httpx.Request) -> httpx.Response:
        if self.failure:
            self.failed.append(request.url.path)
            answer = self.failure(request)
            if answer is not None:
                return answer
            self.failed.pop()
        return self.fake.transport.handle_request(request)


def _browse(client) -> dict:
    """Every catalogue route a client uses, with the images it shows; all must answer 200."""
    movies = client.get("/movies").json()["items"]
    series = client.get("/series").json()["items"][0]
    show = client.get(f"/series/{series['id']}").json()
    pages = {
        "movies": {m["title"]: client.get(f"/movies/{m['id']}").json() for m in movies},
        "show": show,
        "episodes": client.get(f"/seasons/{show['seasons'][0]['id']}/episodes").json(),
        "media": client.get("/media").json(),
    }
    images = {m["title"]: client.get(m["poster"]).status_code if m["poster"] else None for m in movies}
    return {**pages, "posters": images, "show_poster": client.get(series["poster"])}


@pytest.mark.parametrize("failure", FAILURES)
def test_a_failing_provider_never_empties_nor_blocks_the_library(tmp_path, caplog, failure):
    provider = Provider()
    share = {"files": FILES}
    dav = httpx.MockTransport(lambda request: flat_share(*share["files"]).handle_request(request))
    client = authed(create_app(LOCAL, tmdb_token="t", webdav_transport=dav, tmdb_transport=provider.transport,
                               db_path=tmp_path / "mediad.db"))  # fmt: skip
    # Adding the source indexes it online: Alien and Show are enriched, their images cached.
    source = client.post("/sources", json=webdav("http://nas/m")).json()["id"]

    provider.failure = FAILURES[failure]
    share["files"] = (*FILES, NEW)
    with caplog.at_level(logging.INFO):
        client.post(f"/sources/{source}/index")  # during an enrichment
    progress = client.get(f"/sources/{source}/index").json()
    expected = "token_refused" if failure == "token rejected" else "unavailable"  # told apart (#519)
    assert progress["state"] == "done" and progress["enrichment"]["state"] == expected
    warnings = [r for r in caplog.records if r.levelno >= logging.WARNING and r.name.startswith("mediad")]
    assert len(warnings) == 1, [r.getMessage() for r in warnings]
    assert all(r.exc_info is None for r in caplog.records), "no traceback"
    assert len(provider.failed) == 1  # it stopped at the first failure: nothing waits for a second timeout

    asked = (list(provider.fake.calls), list(provider.fake.images), list(provider.failed))
    page = _browse(client)  # while browsing: everything comes from the database and the cache
    assert (provider.fake.calls, provider.fake.images, provider.failed) == asked  # no provider was asked

    alien = page["movies"]["Alien"]
    assert alien["overview"].startswith("In space") and alien["match"] == "auto"
    assert client.get(alien["poster_large"]).content == image_bytes("/t/p/w780/alien.jpg")
    assert page["posters"]["Alien"] == 200 and page["show_poster"].content == image_bytes("/t/p/w185/show.jpg")
    assert page["show"]["overview"] == "A show." and page["episodes"]["items"][0]["title"] == "Pilot"
    assert page["media"]["total"] == 3

    bunny = page["movies"]["Big Buck Bunny"]  # listed with what its file name says
    assert bunny["year"] == 2008 and bunny["stream_url"]
    if failure == "image host down":  # the metadata came, the poster did not: the UI shows its placeholder
        assert bunny["match"] == "auto" and page["posters"]["Big Buck Bunny"] == 404
    else:
        assert (bunny["match"], bunny["overview"], bunny["poster"]) == (None, None, None)

    provider.failure = None  # back online: the next run takes the rest
    client.post(f"/sources/{source}/index")
    assert client.get(f"/sources/{source}/index").json()["enrichment"]["state"] == "done"
    bunny = next(m for m in client.get("/movies").json()["items"] if m["title"] == "Big Buck Bunny")
    assert client.get(bunny["poster"]).content == image_bytes("/t/p/w185/bunny.jpg")
