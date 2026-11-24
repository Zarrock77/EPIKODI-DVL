"""The hard cases of file name recognition (#272).

A new rule starts here: add the name that fails, with what makes it hard, then the rule in
`mediad/library/recognize.py` (see docs/daemon/recognition.md). A name the rules cannot solve is
not deleted: it expects `unknown`, so that the file ends up "to review".
"""

import re
import tomllib
from pathlib import Path

import pytest

from mediad.library.recognize import RULES, Recognized, is_video, read_name, recognize

MANIFEST = Path(__file__).parents[1] / "scripts" / "demo_library.toml"


def movie(title, year=None):
    return Recognized("movie", title, year=year)


def episode(series, season, number, title=None, *, year=None, last=None):
    return Recognized(
        "episode", series, year=year, season=season, episode=number, last_episode=last, episode_title=title
    )


def unknown(title):
    return Recognized("unknown", title)


# (file name, expected recognition, what makes it hard)
CASES = [
    # Years
    ("2012.2009.mkv", movie("2012", 2009), "a year inside the title"),
    ("Blade.Runner.2049.2017.1080p.mkv", movie("Blade Runner 2049", 2017), "several years: the last one wins"),
    ("Blade Runner 2049.mkv", movie("Blade Runner 2049"), "a year far in the future is part of the title"),
    ("Show 1920x1080.mkv", movie("Show"), "a resolution that looks like a year, and like 1x02"),
    (
        "Rambo 5 Last Blood [2019] [Action] [x264 1920x804 AC3].mp4",
        movie("Rambo 5 Last Blood", 2019),
        "a number in the title, bracketed year, tags and a resolution",
    ),
    ("Inception2010.mkv", movie("Inception", 2010), "no separator before the year"),
    ("Films/X2000.mkv", movie("X2000"), "a short title that ends in a year-like number"),
    ("Film.2008.mkv", movie("Film", 2008), "a placeholder word with a year is a title"),
    ("Movies/Star.Wars.Episode.5.1980.mkv", movie("Star Wars Episode 5", 1980), "'Episode' in a movie title"),
    # Release tags
    ("tears_of_steel_2012_720p.webm", movie("tears of steel", 2012), "underscores and a resolution"),
    ("Movie.Name.720p.mkv", movie("Movie Name"), "tags without a year"),
    ("Movie.Name.FRENCH.720p.WEB.mkv", movie("Movie Name"), "words that are tags, written as tags"),
    ("Movies/Charlotte's Web.mkv", movie("Charlotte's Web"), "a tag word that belongs to the title"),
    ("Movies/The French Dispatch.mkv", movie("The French Dispatch"), "a tag word inside the title"),
    ("Movies/The 4K Movie.mkv", movie("The 4K Movie"), "a resolution word inside the title"),
    ("Amélie.2001.FRENCH.1080p.mkv", movie("Amélie", 2001), "an accent, then a language tag"),
    # Accents and non-Latin titles
    ("千と千尋の神隠し (2001).mkv", movie("千と千尋の神隠し", 2001), "a Japanese title"),
    ("Сериал.S01E01.mkv", episode("Сериал", 1, 1), "a Cyrillic series name"),
    ("Café 1x03.mkv", episode("Café", 1, 3), "an accent before the 1x02 marker"),
    # Episode markers
    ("some.show.S01E02.mp4", episode("some show", 1, 2), "lower case, dots"),
    ("Some Show - s10e11 - Title.mkv", episode("Some Show", 10, 11, "Title"), "a two-digit season, an episode title"),
    ("Show Name 1x02.mkv", episode("Show Name", 1, 2), "the 1x02 form"),
    ("Show.S01E02.720p.WEB-DL.x264-GRP.mkv", episode("Show", 1, 2), "release tags and a group after the marker"),
    ("Show.S01E01.The.Web.720p.mkv", episode("Show", 1, 1, "The Web"), "a tag word in the episode title"),
    ("Doctor.Who.2005.S01E01.mkv", episode("Doctor Who", 1, 1, year=2005), "a year in the series name"),
    ("Show.Name.(2024).S01E01.mkv", episode("Show Name", 1, 1, year=2024), "a bracketed year in the series name"),
    # Double episodes and specials
    ("Show.S01E01E02.mkv", episode("Show", 1, 1, last=2), "a double episode"),
    ("Show S01E01-E02 Pilot.mkv", episode("Show", 1, 1, "Pilot", last=2), "a double episode with a dash"),
    ("The.Office.S01E01-E02-E03.mkv", episode("The Office", 1, 1, last=3), "three episodes in one file"),
    ("Show - 1x01x02.mkv", episode("Show", 1, 1, last=2), "a double episode in the 1x02 form"),
    ("Show.S00E03.mkv", episode("Show", 0, 3), "a special (season 0)"),
    # Season folders
    ("Series/Show/Season 1/03 - Title.mkv", episode("Show", 1, 3, "Title"), "only the number in a season folder"),
    ("Series/Show/S02/E05.mkv", episode("Show", 2, 5), "an S02 folder and an E05 name"),
    ("Show/Season 1/Show.E05.mkv", episode("Show", 1, 5), "an E05 marker without a season"),
    ("Show/Season 1/01-02.mkv", episode("Show", 1, 1, last=2), "a double episode as a number range"),
    ("Series/Show (2005)/Season 1/S01E02.mkv", episode("Show", 1, 2), "the series only in a folder, with its year"),
    (
        "Show/Season 1/Show - Episode 1 - Pilot (2019).mkv",
        episode("Show", 1, 1, "Pilot"),
        "the episode word, a year after the episode title",
    ),
    ("C:\\Series\\Show\\Season 3\\04.mkv", episode("Show", 3, 4), "Windows separators"),
    # Absolute episode numbers
    (
        "[SubsPlease] Frieren - 05 (1080p) [ABCD1234].mkv",
        episode("Frieren", None, 5),
        "an absolute number between a group tag and release tags",
    ),
    ("Series/Bluey/Bluey - 05.mkv", episode("Bluey", None, 5), "an absolute number in a series folder"),
    ("Films/Rocky - 02.mkv", movie("Rocky - 02"), "a number after ' - ' outside a series: a title"),
    ("Films/Fahrenheit - 451.mkv", movie("Fahrenheit - 451"), "a three-digit number in a movie title"),
    ("[Group] Movie - 720.mkv", movie("Movie - 720"), "a resolution is not an episode number"),
    ("Show/Saison 1/Show - 05 - Title.mkv", episode("Show", 1, 5, "Title"), "series - number - title"),
    # No hint at all: to review
    ("01.mkv", unknown("01"), "a number outside a season folder"),
    ("VID_20230101_120000.mp4", unknown("VID 20230101 120000"), "a camera name"),
    ("WhatsApp Video 2023-05-06 at 12.00.00.mp4", unknown("WhatsApp Video 2023-05-06 at 12 00 00"), "a phone name"),
    ("Clip-2023-05-06.mkv", unknown("Clip-2023-05-06"), "a placeholder word with a date"),
    ("Series/Season 1/S01E02.mkv", unknown("S01E02"), "an episode with no series name anywhere"),
    # Names of the demo library (docs/demo-library/hard-names.md)
    ("Films/Big.Buck.Bunny.2008.360p.x264.AAC-DEMO.mp4", movie("Big Buck Bunny", 2008), "tags after the year"),
    ("Films/Elephants Dream (2006).mov", movie("Elephants Dream", 2006), "clean, a .mov file"),
    ("Films/test5.mkv", unknown("test5"), "no title and no year"),
    ("Films/Sintel (2010)/Sintel.2010.1080p.mkv", movie("Sintel", 2010), "a movie folder"),
    ("Films/Tears of Steel (2012)/Tears of Steel (2012).mov", movie("Tears of Steel", 2012), "clean"),
    (
        "Films/Cosmos Laundromat - First Cycle (2015).mp4",
        movie("Cosmos Laundromat - First Cycle", 2015),
        "a subtitle written ' - '",
    ),
    ("Films/glass.half.webm", movie("glass half"), "no year, lower case, dots"),
    ("Films/HERO_2018_2K.mp4", movie("HERO", 2018), "upper case, underscores, a resolution tag"),
    ("Films/[Blender] Spring (2019) [2048x858].mkv", movie("Spring", 2019), "a group tag, a bracketed resolution"),
    ("Films/Coffee Run.mp4", movie("Coffee Run"), "no year"),
    ("Films/Charge (2022) 4K.mp4", movie("Charge", 2022), "a 4K tag after the year"),
    ("Films/charge.2022.720p.mp4", movie("charge", 2022), "the same film under another spelling"),
    ("Films/Wing It! (2023).mp4", movie("Wing It!", 2023), "punctuation in the title"),
    (
        "Series/Caminandes/Saison 1/Caminandes - Épisode 1 - Llama Drama.mp4",
        episode("Caminandes", 1, 1, "Llama Drama"),
        "French words and an accent, no SxxEyy",
    ),
    (
        "Series/Caminandes/Saison 1/Caminandes 1x02 Gran Dillama.mp4",
        episode("Caminandes", 1, 2, "Gran Dillama"),
        "the 1x02 form",
    ),
    (
        "Series/Caminandes/Saison 1/03 - Llamigos.webm",
        episode("Caminandes", 1, 3, "Llamigos"),
        "only the number: series and season from the folders",
    ),
]


@pytest.mark.parametrize(("name", "expected", "hard"), CASES, ids=[c[0] for c in CASES])
def test_recognize(name, expected, hard):
    assert recognize(name) == expected, hard


def test_at_least_30_hard_cases():
    assert len(CASES) >= 30


@pytest.mark.parametrize("rule", RULES, ids=lambda r: r.name)
def test_each_rule_recognises_its_example(rule):
    found = rule.apply(read_name(rule.example))
    assert found is not None
    assert recognize(rule.example) == found  # no earlier rule takes it


def _same_title(a: str, b: str) -> bool:
    """Titles compared without case and punctuation (docs/demo-library/hard-names.md)."""

    def key(text):
        return re.sub(r"[\W_]+", " ", text).casefold().strip()

    return key(a) == key(b)


@pytest.mark.skipif(not MANIFEST.exists(), reason="the demo library manifest comes with #176")
def test_every_demo_library_name_is_recognised_as_its_manifest_says():
    videos = tomllib.loads(MANIFEST.read_text(encoding="utf-8"))["video"]
    names = {name for name, _, _ in CASES}
    for video in videos:
        found, expect = recognize(video["install"]), video["expect"]
        assert video["install"] in names, f"{video['install']} is missing from CASES"
        if expect["kind"] == "review":
            assert found.kind == "unknown", video["install"]
            continue
        assert found.kind == expect["kind"], video["install"]
        if found.kind == "movie":
            assert _same_title(found.title, expect["title"]), video["install"]
            assert found.year == expect.get("year"), video["install"]  # "no year" must not invent one
        else:
            assert _same_title(found.title, expect["series"]), video["install"]
            assert (found.season, found.episode) == (expect["season"], expect["episode"]), video["install"]


def test_is_video():
    assert is_video("/a/b.MKV")
    assert is_video("/a/b.mov")
    assert not is_video("/a/notes.txt")
