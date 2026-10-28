"""File name recognition.

shortcut: a few regexes cover the common patterns only; replace by `guessit` (or a
rule table) when the recognition issue (S1-02) starts, with the hard-case test set.
"""

import re
from dataclasses import dataclass
from datetime import date
from pathlib import PurePosixPath

VIDEO_EXTENSIONS = {".mkv", ".mp4", ".webm", ".avi", ".m4v"}

# "Show.Name.S01E02", "Show Name 1x02"
_EPISODE = re.compile(
    r"^(?P<title>.+?)[ ._-]+(?:[sS](?P<season>\d{1,2})[eE](?P<episode>\d{1,3})"
    r"|(?P<season_x>\d{1,2})x(?P<episode_x>\d{2,3}))(?!\d)"
)
# "Movie Name 2008", "Movie Name (2008)", "movie_name_2008_720p". The title is greedy so the
# LAST year wins: "Blade Runner 2049 2017" is the 2017 film, not the year 2049. "1920x804" is a
# resolution, not a year. A year later than next year is a title ("Blade Runner 2049"), see recognize().
_YEAR = re.compile(r"^(?P<title>.+)[ ._(\[-]+(?P<year>(?:19|20)\d{2})(?!\d|x\d)")


@dataclass(frozen=True)
class Recognized:
    kind: str  # "movie" or "episode"
    title: str
    year: int | None = None
    season: int | None = None
    episode: int | None = None


def is_video(path: str) -> bool:
    return PurePosixPath(path).suffix.lower() in VIDEO_EXTENSIONS


def _clean(title: str) -> str:
    return re.sub(r"\s+", " ", re.sub(r"[._]+", " ", title)).strip(" -([")


def recognize(path: str) -> Recognized:
    stem = PurePosixPath(path).stem
    if m := _EPISODE.match(stem):
        return Recognized(
            kind="episode",
            title=_clean(m["title"]),
            season=int(m["season"] or m["season_x"]),
            episode=int(m["episode"] or m["episode_x"]),
        )
    if (m := _YEAR.match(stem)) and int(m["year"]) <= date.today().year + 1:
        return Recognized(kind="movie", title=_clean(m["title"]), year=int(m["year"]))
    return Recognized(kind="movie", title=_clean(stem))
