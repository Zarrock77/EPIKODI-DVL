"""TMDB lookup. Attribution is required by the TMDB terms: show ATTRIBUTION in the UI."""

import httpx

from .recognize import Recognized

API = "https://api.themoviedb.org/3"
IMAGE = "https://image.tmdb.org/t/p/w342"
ATTRIBUTION = "This product uses the TMDB API but is not endorsed or certified by TMDB."


class TmdbUnavailable(Exception):
    """TMDB cannot answer (offline, down, token rejected): callers should stop asking."""


def lookup(client: httpx.Client, token: str, item: Recognized) -> dict | None:
    """Return the best TMDB match, None when nothing matches, raise TmdbUnavailable on failure.

    shortcut: episodes resolve to their series only, not to the episode itself; add the
    /tv/{id}/season/{n}/episode/{m} call with the enrichment issue (S2-01).
    """
    if item.kind == "episode":
        endpoint, params = "/search/tv", {"query": item.title}
    else:
        endpoint, params = "/search/movie", {"query": item.title}
        if item.year:
            params["year"] = item.year
    try:
        response = client.get(
            API + endpoint, params=params, headers={"Authorization": f"Bearer {token}"}
        )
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
