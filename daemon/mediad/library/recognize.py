"""File name recognition: an ordered table of rules, one rule and one example each.

`recognize(path)` reads the file name and its folders, then tries `RULES` in order: the first rule
that answers wins. A file that no rule recognises comes back with `kind="unknown"`: the catalogue
flags it "to review" instead of guessing.

To add a rule, first add the file name that fails to `CASES` in `tests/test_recognize.py`, then add
a `Rule` here at the right place in the order, with that name as its example.
"""

import re
from collections.abc import Callable
from dataclasses import dataclass
from datetime import date
from pathlib import PurePosixPath

VIDEO_EXTENSIONS = {".mkv", ".mp4", ".webm", ".avi", ".m4v", ".mov"}


@dataclass(frozen=True)
class Recognized:
    kind: str  # "movie", "episode" or "unknown" (to review)
    title: str  # the movie title, or the series title for an episode
    year: int | None = None
    season: int | None = None
    episode: int | None = None
    last_episode: int | None = None  # a double episode: S01E01E02 is episodes 1 to 2
    episode_title: str | None = None


@dataclass(frozen=True)
class Name:
    """The file name without its extension, and its folders from the nearest one up."""

    stem: str
    folders: tuple[str, ...]


@dataclass(frozen=True)
class Rule:
    name: str
    example: str  # a path this rule recognises; tests check that the rule answers it
    apply: Callable[[Name], Recognized | None]


def is_video(path: str) -> bool:
    return PurePosixPath(path).suffix.lower() in VIDEO_EXTENSIONS


# --- Reading the name -------------------------------------------------------------------------

# Release tags: what comes after the title in a downloaded file name. A strong tag (resolution,
# codec, source) always ends the title. A weak tag is also an ordinary word ("Charlotte's Web",
# "The French Dispatch"): it only counts in capitals, at the end of the title.
_SEP_BEFORE, _SEP_AFTER = r"(?<![^ ._\[\(-])", r"(?![^ ._\]\)-])"
_STRONG_TAG = re.compile(
    _SEP_BEFORE + r"(?:\d{3,4}[pi]|x26[45]|h\.?26[45]|hevc|avc|xvid|divx|aac(?:\d\.\d)?|e?ac3|dts|ddp?\d?\.?\d?"
    r"|flac|web-?dl|web-?rip|blu-?ray|br-?rip|bd-?rip|dvd-?rip|hdtv|hd-?rip|remux|\d{3,4}x\d{3,4})" + _SEP_AFTER,
    re.IGNORECASE,
)
_WEAK_TAG = re.compile(
    _SEP_BEFORE + r"(?:WEB|[248][Kk]|UHD|HDR\d*|10[Bb][Ii][Tt]|PROPER|REPACK|MULTI|VOSTFR|VFF?|TRUEFRENCH|FRENCH"
    r"|SUBBED|DUBBED)" + _SEP_AFTER
)
# A year after a separator: never a resolution ("1920x804") nor the start of a longer number.
_YEAR = re.compile(r"[ ._(\[-]+(?P<year>(?:19|20)\d{2})(?!\d|x\d)")
_TRAILING_YEAR = re.compile(r"[ ._(\[-]+(?P<year>(?:19|20)\d{2})[)\]]?[ ._-]*$")
_SEASON_FOLDER = re.compile(r"^(?:(?:season|saison|staffel|temporada)[ ._-]*|s)(?P<season>\d{1,2})$", re.IGNORECASE)
# Folders that group files without naming a series: never taken as a title.
_GENERIC_FOLDERS = {"series", "séries", "tv", "tv shows", "shows", "films", "movies", "videos", "vidéos", "media"}
# Names a camera, a phone or a test gives to a file: they say nothing of what it is. A date or a time
# may follow ("WhatsApp Video 2023-05-06 at 12.00.00"), but a lone year makes a title ("Film.2008").
_PLACEHOLDER = re.compile(
    r"^(?:test|sample|video|vidéo|movie|film|clip|untitled|new|vid|img|dsc|mvi|gopr|pxl|mov|whatsapp video"
    r"|screen recording)(?![ ._-]*(?:19|20)\d{2}$)[\d ._-]*(?:at[\d ._-]*)?$",
    re.IGNORECASE,
)


def _clean(text: str) -> str:
    """Dots and underscores become spaces; separators and brackets around the text go."""
    text = re.sub(r"^(?:\s*\[[^\]]*\])+", "", text)  # a leading "[Group]" tag
    return re.sub(r"\s+", " ", re.sub(r"[._]+", " ", text)).strip(" -([)]")


def _before_tags(text: str) -> str:
    """The text before the release tags: "Show.FRENCH.720p.WEB" and "Show 4K" are "Show"."""
    if m := _STRONG_TAG.search(text):
        text = text[: m.start()]
    while (m := _final_weak_tag(text)) is not None:
        text = text[: m.start()]
    return text


def _final_weak_tag(text: str) -> re.Match | None:
    for m in _WEAK_TAG.finditer(text):
        if not text[m.end() :].strip(" ._-[]()"):
            return m
    return None


def _split_year(text: str) -> tuple[str, int | None]:
    """A year at the end: "Doctor.Who.2005" is "Doctor.Who" and 2005."""
    if m := _TRAILING_YEAR.search(text):
        return text[: m.start()], int(m["year"])
    return text, None


def _episode_title(text: str) -> str | None:
    return _clean(_split_year(_before_tags(text))[0]) or None


def _season_of(folder: str) -> int | None:
    m = _SEASON_FOLDER.match(folder.strip())
    return int(m["season"]) if m else None


def _in_season_folder(name: Name) -> bool:
    return bool(name.folders) and _season_of(name.folders[0]) is not None


def _series_from_folders(name: Name) -> str:
    """The nearest folder that is neither a season folder nor a generic one, without its year."""
    for folder in name.folders:
        if _season_of(folder) is None and folder.strip().lower() not in _GENERIC_FOLDERS:
            return _clean(_split_year(folder)[0])
    return ""


def _last_number(text: str) -> str | None:
    numbers = re.findall(r"\d+", text)
    return numbers[-1] if numbers else None


def _episode(name: Name, title: str, season: int | None, episode: str, last: str | None, rest: str) -> Recognized:
    if season is None and _in_season_folder(name):
        season = _season_of(name.folders[0])
    title, year = _split_year(title)
    return Recognized(
        kind="episode",
        title=_clean(title) or _series_from_folders(name),
        year=year,
        season=season,
        episode=int(episode),
        last_episode=int(last) if last else None,
        episode_title=_episode_title(rest),
    )


# --- The rules, in the order they are tried ---------------------------------------------------

_SXXEYY = re.compile(
    r"^(?P<title>.*?)\b[sS](?P<season>\d{1,2})[ ._-]?[eE](?P<episode>\d{1,3})"
    r"(?P<more>(?:[ ._-]?[eE-]\d{1,3})*)(?!\d)(?P<rest>.*)$"
)


def _sxxeyy(name: Name) -> Recognized | None:
    if m := _SXXEYY.match(name.stem):
        return _episode(name, m["title"], int(m["season"]), m["episode"], _last_number(m["more"]), m["rest"])
    return None


_NXNN = re.compile(
    r"^(?P<title>.*?)\b(?P<season>\d{1,2})x(?P<episode>\d{2,3})(?P<more>(?:x\d{2,3})*)(?!\d)(?P<rest>.*)$"
)


def _nxnn(name: Name) -> Recognized | None:
    if m := _NXNN.match(name.stem):
        return _episode(name, m["title"], int(m["season"]), m["episode"], _last_number(m["more"]), m["rest"])
    return None


_EPISODE_WORD = re.compile(
    r"^(?P<title>.*?)\b(?:episode|épisode|ep)[ ._-]*(?P<episode>\d{1,3})(?!\d)(?P<rest>.*)$", re.IGNORECASE
)


def _episode_word(name: Name) -> Recognized | None:
    m = _EPISODE_WORD.match(name.stem)
    if m is None:
        return None
    if not _in_season_folder(name) and _YEAR.search(m["rest"]):
        return None  # "Star.Wars.Episode.5.1980" is a movie: the year rule takes it
    return _episode(name, m["title"], None, m["episode"], None, m["rest"])


# "03 - Title" or "01-02" (a double episode), "Show - 05 - Title", and "E05" or "Show.E05"
_LEADING_NUMBER = re.compile(r"^(?P<episode>\d{1,3})(?P<more>(?:-\d{1,3})?)(?!\d)(?P<rest>(?:[ ._-].*)?)$")
_DASHED_NUMBER = re.compile(r"^(?P<title>.*?[^\W\d_].*?) - (?P<episode>\d{1,3}) - (?P<rest>.+)$")
_E_MARKER = re.compile(r"^(?P<title>.*?)\b[eE][pP]?(?P<episode>\d{1,3})(?!\d)(?P<rest>.*)$")


def _number_in_season_folder(name: Name) -> Recognized | None:
    if not _in_season_folder(name):
        return None
    if m := _LEADING_NUMBER.match(name.stem):
        return _episode(name, "", None, m["episode"], _last_number(m["more"]), m["rest"])
    if m := _DASHED_NUMBER.match(name.stem):
        return _episode(name, m["title"], None, m["episode"], None, m["rest"])
    if m := _E_MARKER.match(name.stem):
        return _episode(name, m["title"], None, m["episode"], None, m["rest"])
    return None


# "[Group] Title - 05 (1080p)": an absolute episode number, after " - ", with nothing but tags after it.
# Only with a hint that the file is an episode: a leading "[Group]" tag (fansub names) or a series
# folder. Elsewhere "Rocky - 02.mkv" or "Fahrenheit - 451.mkv" stay movie titles.
_ABSOLUTE = re.compile(r"^(?P<title>.*?[^\W\d_].*?) - (?P<episode>\d{2,3})(?P<rest>(?:[ ._(\[].*)?)$")
_SERIES_FOLDERS = {"series", "séries", "tv", "tv shows", "shows", "anime"}
_RESOLUTIONS = {"480", "576", "720"}


def _absolute_number(name: Name) -> Recognized | None:
    m = _ABSOLUTE.match(name.stem)
    if m is None or _clean(_before_tags(m["rest"])) or m["episode"] in _RESOLUTIONS:
        return None  # a title after the number is not this rule
    in_series = any(folder.strip().lower() in _SERIES_FOLDERS for folder in name.folders)
    if not (name.stem.startswith("[") or in_series):
        return None
    return _episode(name, m["title"], None, m["episode"], None, "")


def _placeholder(name: Name) -> Recognized | None:
    if _PLACEHOLDER.match(name.stem):
        return Recognized(kind="unknown", title=_clean(name.stem))
    return None


def _year(name: Name) -> Recognized | None:
    # The last year wins: "2012.2009" is the film "2012" of 2009. A year later than next year is
    # part of the title ("Blade Runner 2049").
    for m in reversed(list(_YEAR.finditer(name.stem))):
        title = _clean(name.stem[: m.start()])
        if title and int(m["year"]) <= date.today().year + 1:
            return Recognized(kind="movie", title=title, year=int(m["year"]))
    # No separator: "Inception2010" is Inception of 2010.
    if (m := _GLUED_YEAR.search(name.stem)) and int(m["year"]) <= date.today().year + 1:
        return Recognized(kind="movie", title=_clean(name.stem[: m.start()]), year=int(m["year"]))
    return None


# At least three letters, the last one in lower case: "X2000" or "WINDOWS2000" are not split.
_GLUED_YEAR = re.compile(r"(?<=[^\W\d_]{2}[a-zà-ÿ])(?P<year>(?:19|20)\d{2})$")


def _title_only(name: Name) -> Recognized | None:
    title = _clean(_before_tags(name.stem))
    if re.search(r"[^\W\d_]", title):  # at least one letter
        return Recognized(kind="movie", title=title)
    return None


RULES = [
    Rule("SxxEyy marker", "Show.Name.S01E02.720p.mkv", _sxxeyy),
    Rule("NxNN marker", "Show Name 1x02 Title.mkv", _nxnn),
    Rule("Episode word", "Show/Saison 1/Show - Épisode 1 - Title.mp4", _episode_word),
    Rule("Number in a season folder", "Show/Season 1/03 - Title.mkv", _number_in_season_folder),
    Rule("Absolute number", "[Group] Show - 05 (1080p).mkv", _absolute_number),
    Rule("Placeholder name", "Films/test5.mkv", _placeholder),
    Rule("Year", "Big.Buck.Bunny.2008.1080p.mkv", _year),
    Rule("Title only", "Coffee Run.mp4", _title_only),
]


def read_name(path: str) -> Name:
    p = PurePosixPath(path.replace("\\", "/"))
    return Name(stem=p.stem, folders=tuple(reversed([part for part in p.parent.parts if part not in ("/", ".")])))


def recognize(path: str) -> Recognized:
    name = read_name(path)
    for rule in RULES:
        if (found := rule.apply(name)) is not None:
            # An episode marker with no series name anywhere is not a movie either: to review.
            return found if found.title else Recognized(kind="unknown", title=_clean(name.stem))
    return Recognized(kind="unknown", title=_clean(name.stem))
