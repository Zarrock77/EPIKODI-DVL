"""TMDB client. Attribution is required by the TMDB terms: show ATTRIBUTION in the UI.

`Tmdb` reads the details the enrichment stores (docs/daemon/enrichment.md). `lookup` is the lighter
search of the POC scan route (`POST /sources/{id}/scan`), kept until the desktop grids (#286) read
the catalogue instead.
"""

import re
import time
from dataclasses import dataclass, field

import httpx

from .recognize import Recognized

API = "https://api.themoviedb.org/3"
IMAGE = "https://image.tmdb.org/t/p/w342"  # the single size of the POC scan route
IMAGES = "https://image.tmdb.org/t/p/"
IMAGE_SIZES = {"thumb": "w185", "large": "w780"}  # sizes TMDB offers: the daemon never resizes (ADR 0005)
_FILE_PATH = re.compile(r"/[A-Za-z0-9_-]+\.[a-z0-9]{1,5}")  # what TMDB gives, e.g. "/abc.jpg"
ATTRIBUTION = "This product uses the TMDB API but is not endorsed or certified by TMDB."
LANGUAGE = "en-US"  # default of MEDIAD_TMDB_LANGUAGE
CAST_SIZE = 10  # main cast members kept per movie or series
RETRY_AFTER_MAX = 10  # seconds: a 429 asking to wait longer stops the run instead
AGES = (0, 10, 12, 16, 18)  # the age ratings of the data model
# Certifications that are not an age (United States, and the "U" of France and the United Kingdom).
_NAMED_AGES = {
    "G": 0, "U": 0, "TV-Y": 0, "TV-G": 0,
    "PG": 10, "TV-Y7": 10, "TV-PG": 10,
    "PG-13": 12,
    "R": 16, "TV-14": 16,
    "NC-17": 18, "TV-MA": 18,
}  # fmt: skip


class TmdbUnavailable(Exception):
    """TMDB cannot answer (offline, down, token rejected): callers should stop asking."""


def lookup(client: httpx.Client, token: str, item: Recognized) -> dict | None:
    """Return the best TMDB match, None when nothing matches, raise TmdbUnavailable on failure.

    Episodes resolve to their series here; the enrichment (`Tmdb.season`) reads the episodes.
    """
    if item.kind == "episode":
        endpoint, params = "/search/tv", {"query": item.title}
    else:
        endpoint, params = "/search/movie", {"query": item.title}
        if item.year:
            params["year"] = item.year
    try:
        response = client.get(API + endpoint, params=params, headers={"Authorization": f"Bearer {token}"})
        response.raise_for_status()
        results = response.json().get("results") or []
    except (httpx.HTTPError, ValueError) as exc:
        raise TmdbUnavailable(str(exc)) from exc
    if not results:
        return None
    best = results[0]
    date = best.get("release_date") or best.get("first_air_date") or ""
    poster = best.get("poster_path")
    return {
        "tmdb_id": best["id"],
        "title": best.get("title") or best.get("name"),
        "year": int(date[:4]) if date[:4].isdigit() else None,
        "overview": best.get("overview", ""),
        "rating": best.get("vote_average"),
        "poster_url": IMAGE + poster if poster else None,
    }


def image_url(file_path: str | None) -> str | None:
    """The URL of a TMDB image file path at its original size (the `image.url` key); None for anything else."""
    return IMAGES + "original" + file_path if file_path and _FILE_PATH.fullmatch(file_path) else None


def image_sizes(url: str) -> dict[str, str]:
    """The URL of each cached size of an image URL made by `image_url`."""
    return {size: url.replace("/original/", f"/{name}/", 1) for size, name in IMAGE_SIZES.items()}


@dataclass
class Details:
    """What the enrichment stores for a movie or a series."""

    tmdb_id: int
    overview: str | None = None
    runtime_ms: int | None = None  # movies only
    age_rating: int | None = None
    rating: float | None = None
    poster_path: str | None = None  # provider file path, e.g. "/abc.jpg": see image_url
    backdrop_path: str | None = None
    genres: list[str] = field(default_factory=list)
    cast: list[tuple[str, str | None]] = field(default_factory=list)  # (name, character), billing order


@dataclass
class EpisodeInfo:
    tmdb_id: int
    title: str | None
    overview: str | None
    air_date: str | None  # YYYY-MM-DD


@dataclass
class SeasonInfo:
    title: str | None
    overview: str | None
    poster_path: str | None
    episodes: dict[int, EpisodeInfo]  # by episode number


def age_rating(certification: str) -> int | None:
    """An age of AGES from a certification: "PG-13" is 12, "6" (an age) rounds up to 10, "" is None."""
    cert = certification.strip().upper()
    if cert in _NAMED_AGES:
        return _NAMED_AGES[cert]
    if cert.isdigit():
        return next((age for age in AGES if age >= int(cert)), AGES[-1])
    return None


class Tmdb:
    """Calls to TMDB, one after the other, with the read token in the Authorization header.

    Every failure (network, timeout, refused token, unexpected answer) raises TmdbUnavailable, with
    a message that holds neither the token nor the URL.
    """

    def __init__(self, http: httpx.Client, token: str, language: str = LANGUAGE, sleep=time.sleep) -> None:
        self._http, self._token, self.language, self._sleep = http, token, language, sleep
        # The country of the age ratings: the region of the language, else the United States.
        self._country = language.partition("-")[2].upper() or "US"

    def _get(self, path: str, **params) -> dict | None:
        """The JSON answer, or None for a 404 (TMDB has no such item).

        A 429 (rate limited) is retried once after its short Retry-After; otherwise the run stops.
        """
        response = self._send(path, params)
        wait = response.headers.get("retry-after", "")
        if response.status_code == 429 and wait.isdigit() and int(wait) <= RETRY_AFTER_MAX:
            self._sleep(int(wait))
            response = self._send(path, params)
        if response.status_code == 404:
            return None
        if response.status_code != 200:
            raise TmdbUnavailable(f"TMDB answered {response.status_code}")
        try:
            body = response.json()
        except ValueError:
            body = None
        if not isinstance(body, dict):
            raise TmdbUnavailable("TMDB answered something that is not a JSON object")
        return body

    def _send(self, path: str, params: dict) -> httpx.Response:
        try:
            return self._http.get(
                API + path,
                params={"language": self.language, **params},
                headers={"Authorization": f"Bearer {self._token}"},
            )
        except httpx.HTTPError as exc:
            raise TmdbUnavailable(f"TMDB cannot be reached ({type(exc).__name__})") from None

    def _search(self, kind: str, title: str, year: int | None) -> int | None:
        """The id of the best result, None when there is no good one.

        Without a year: the first result. With a year: the first result of that year, else of the year
        before or after (a release date that differs by country); never a result of another year, since
        a wrong match is stored as found and not asked again (a remake, a wrong year in the file name).
        """
        found = (self._get(f"/search/{kind}", query=title) or {}).get("results") or []
        results = (
            [r for r in found if isinstance(r, dict) and isinstance(r.get("id"), int)]
            if isinstance(found, list)
            else []
        )
        if found and not results:  # an answer we cannot read is not "not found", which is never asked again
            raise TmdbUnavailable("TMDB answered a search without any usable result")
        if year is None:
            return results[0]["id"] if results else None
        date = "release_date" if kind == "movie" else "first_air_date"
        for near in (year, year - 1, year + 1):
            for result in results:
                if str(result.get(date) or "")[:4] == str(near):
                    return result["id"]
        return None

    def movie(self, title: str, year: int | None) -> Details | None:
        """Search then details (two calls); None when TMDB has no such movie."""
        movie_id = self._search("movie", title, year)
        body = None if movie_id is None else self._get(f"/movie/{movie_id}", append_to_response="credits,release_dates")
        if body is None or not isinstance(body.get("id"), int):  # a details answer without its id: skip it
            return None
        certifications = {
            country.get("iso_3166_1"): next(
                (d.get("certification") for d in country.get("release_dates") or [] if d.get("certification")), ""
            )
            for country in (body.get("release_dates") or {}).get("results") or []
        }
        runtime = body.get("runtime")
        return self._details(body, runtime * 60_000 if runtime else None, certifications)

    def series(self, title: str, year: int | None) -> Details | None:
        """Search then details (two calls); None when TMDB has no such series."""
        series_id = self._search("tv", title, year)
        extra = "credits,content_ratings"
        body = None if series_id is None else self._get(f"/tv/{series_id}", append_to_response=extra)
        if body is None or not isinstance(body.get("id"), int):
            return None
        certifications = {
            country.get("iso_3166_1"): country.get("rating") or ""
            for country in (body.get("content_ratings") or {}).get("results") or []
        }
        return self._details(body, None, certifications)

    def season(self, series_tmdb_id: int, number: int) -> SeasonInfo | None:
        """One call for the season and all its episodes; None when TMDB has no such season."""
        body = self._get(f"/tv/{series_tmdb_id}/season/{number}")
        if body is None:
            return None
        episodes = {
            e["episode_number"]: EpisodeInfo(
                tmdb_id=e["id"],
                title=e.get("name") or None,
                overview=e.get("overview") or None,
                air_date=e.get("air_date") or None,
            )
            for e in body.get("episodes") or []
            if isinstance(e.get("episode_number"), int) and isinstance(e.get("id"), int)
        }
        return SeasonInfo(
            title=body.get("name") or None,
            overview=body.get("overview") or None,
            poster_path=body.get("poster_path"),
            episodes=episodes,
        )

    def _details(self, body: dict, runtime_ms: int | None, certifications: dict) -> Details:
        cast = sorted((body.get("credits") or {}).get("cast") or [], key=lambda c: c.get("order", 0))
        certification = certifications.get(self._country) or certifications.get("US") or ""
        votes, average = body.get("vote_count") or 0, body.get("vote_average")
        return Details(
            tmdb_id=body["id"],
            overview=body.get("overview") or None,
            runtime_ms=runtime_ms,
            age_rating=age_rating(certification),
            rating=round(average, 1) if votes and average is not None else None,  # no vote: no rating
            poster_path=body.get("poster_path"),
            backdrop_path=body.get("backdrop_path"),
            genres=[g["name"] for g in body.get("genres") or [] if g.get("name")],
            cast=[(c["name"], c.get("character") or None) for c in cast[:CAST_SIZE] if c.get("name")],
        )
