import httpx
import pytest

from mediad.library import tmdb
from mediad.library.recognize import Recognized


def _client(handler):
    return httpx.Client(transport=httpx.MockTransport(handler))


def test_movie_lookup_sends_title_year_and_bearer_token():
    seen = {}

    def handler(request):
        seen["url"] = request.url
        seen["auth"] = request.headers["authorization"]
        return httpx.Response(
            200,
            json={
                "results": [
                    {
                        "id": 10378,
                        "title": "Big Buck Bunny",
                        "release_date": "2008-04-10",
                        "overview": "A rabbit.",
                        "vote_average": 6.4,
                        "poster_path": "/p.jpg",
                    }
                ]
            },
        )

    info = tmdb.lookup(_client(handler), "TOKEN", Recognized("movie", "Big Buck Bunny", year=2008))
    assert seen["url"].path.endswith("/search/movie")
    assert seen["url"].params["year"] == "2008"
    assert "api_key" not in seen["url"].params  # the secret travels in a header, not in the URL
    assert seen["auth"] == "Bearer TOKEN"
    assert info == {
        "tmdb_id": 10378,
        "title": "Big Buck Bunny",
        "year": 2008,
        "overview": "A rabbit.",
        "rating": 6.4,
        "poster_url": "https://image.tmdb.org/t/p/w342/p.jpg",
    }


def test_episode_lookup_uses_the_tv_endpoint():
    seen = {}

    def handler(request):
        seen["path"] = request.url.path
        return httpx.Response(200, json={"results": [{"id": 1, "name": "Some Show", "first_air_date": "2020-01-01"}]})

    info = tmdb.lookup(_client(handler), "T", Recognized("episode", "Some Show", season=1, episode=2))
    assert seen["path"].endswith("/search/tv")
    assert info["title"] == "Some Show"
    assert info["year"] == 2020


def test_no_match_returns_none():
    client = _client(lambda r: httpx.Response(200, json={"results": []}))
    assert tmdb.lookup(client, "T", Recognized("movie", "Nothing")) is None


def test_tmdb_down_or_rejecting_the_token_raises_unavailable():
    def boom(request):
        raise httpx.ConnectError("offline")

    for handler in (lambda r: httpx.Response(503), lambda r: httpx.Response(401), boom):
        with pytest.raises(tmdb.TmdbUnavailable):
            tmdb.lookup(_client(handler), "T", Recognized("movie", "X"))
