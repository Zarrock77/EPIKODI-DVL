"""A fake TMDB for the tests: a few movies and one series with two seasons, and a log of the calls."""

import httpx

MOVIES = {
    # search results for a title, in TMDB order: two "Alien" of different years
    "Alien": [
        {"id": 2001, "title": "Alien", "release_date": "2003-05-01"},
        {"id": 348, "title": "Alien", "release_date": "1979-05-25"},
    ],
    "Big Buck Bunny": [{"id": 10378, "title": "Big Buck Bunny", "release_date": "2008-04-10"}],
    "Heat": [{"id": 949, "title": "Heat", "release_date": "1995-12-15"}],
    "Broken": [{"title": "no id"}, "not an object", {"id": 666, "release_date": "2001-01-01"}],
}
MOVIE_DETAILS = {
    348: {
        "id": 348,
        "overview": "In space, no one can hear you scream.",
        "runtime": 117,
        "vote_average": 8.16,
        "vote_count": 15000,
        "poster_path": "/alien.jpg",
        "backdrop_path": "/alien-wide.jpg",
        "genres": [{"id": 27, "name": "Horror"}, {"id": 878, "name": "Science Fiction"}],
        "credits": {
            "cast": [
                {"name": "Tom Skerritt", "character": "Dallas", "order": 1},
                {"name": "Sigourney Weaver", "character": "Ripley", "order": 0},
            ]
        },
        "release_dates": {
            "results": [
                {"iso_3166_1": "FR", "release_dates": [{"certification": "12"}]},
                {"iso_3166_1": "US", "release_dates": [{"certification": ""}, {"certification": "R"}]},
            ]
        },
    },
    2001: {"id": 2001, "overview": "Another Alien.", "genres": []},
    949: {"id": 949, "overview": "A heist.", "genres": []},
    666: {"overview": "A details answer without its id."},
    10378: {"id": 10378, "overview": "A rabbit.", "runtime": 10, "vote_average": 0, "vote_count": 0, "genres": []},
}
SERIES = {"Show": [{"id": 77, "name": "Show", "first_air_date": "2020-01-10"}]}
SERIES_DETAILS = {
    77: {
        "id": 77,
        "overview": "A show.",
        "vote_average": 7.0,
        "vote_count": 10,
        "poster_path": "/show.jpg",
        "backdrop_path": None,
        "genres": [{"name": "Drama"}],
        "credits": {"cast": [{"name": "Ann Actor", "character": "Ann", "order": 0}]},
        "content_ratings": {"results": [{"iso_3166_1": "US", "rating": "TV-14"}]},
    }
}
SEASONS = {
    (77, 1): {
        "name": "Season 1",
        "overview": "The beginning.",
        "poster_path": "/s1.jpg",
        "episodes": [
            {"id": 7701, "episode_number": 1, "name": "Pilot", "overview": "It starts.", "air_date": "2020-01-10"},
            {"id": 7702, "episode_number": 2, "name": "Second", "overview": "", "air_date": "2020-01-17"},
        ],
    },
    (77, 2): {
        "name": "Season 2",
        "episodes": [{"id": 7711, "episode_number": 1, "name": "Back", "air_date": "2021-01-01"}],
    },
}


class FakeTmdb:
    """`transport` answers like TMDB; `calls` lists the paths asked; `down` makes every call a 503."""

    def __init__(self) -> None:
        self.calls: list[str] = []
        self.requests: list[httpx.Request] = []
        self.down = False
        self.transport = httpx.MockTransport(self._handle)

    def _handle(self, request: httpx.Request) -> httpx.Response:
        path = request.url.path.removeprefix("/3")
        self.calls.append(path)
        self.requests.append(request)
        if self.down:
            return httpx.Response(503)
        query = request.url.params.get("query", "")
        parts = path.strip("/").split("/")
        match parts:
            case ["search", "movie"]:
                return httpx.Response(200, json={"results": MOVIES.get(query, [])})
            case ["search", "tv"]:
                return httpx.Response(200, json={"results": SERIES.get(query, [])})
            case ["movie", movie_id] if int(movie_id) in MOVIE_DETAILS:
                return httpx.Response(200, json=MOVIE_DETAILS[int(movie_id)])
            case ["tv", series_id] if int(series_id) in SERIES_DETAILS:
                return httpx.Response(200, json=SERIES_DETAILS[int(series_id)])
            case ["tv", series_id, "season", number] if (int(series_id), int(number)) in SEASONS:
                return httpx.Response(200, json=SEASONS[int(series_id), int(number)])
        return httpx.Response(404, json={"status_message": "not found"})
