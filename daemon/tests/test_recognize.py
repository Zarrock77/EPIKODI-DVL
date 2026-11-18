import pytest

from mediad.library.recognize import RULES, Recognized, is_video, read_name, recognize

CASES = [
    ("/Films/Big.Buck.Bunny.2008.1080p.mkv", Recognized("movie", "Big Buck Bunny", year=2008)),
    ("Sintel (2010).mkv", Recognized("movie", "Sintel", year=2010)),
    ("tears_of_steel_2012_720p.webm", Recognized("movie", "tears of steel", year=2012)),
    ("2012.2009.mkv", Recognized("movie", "2012", year=2009)),  # a year inside the title
    ("Blade.Runner.2049.2017.1080p.mkv", Recognized("movie", "Blade Runner 2049", year=2017)),  # last year wins
    (
        "Rambo 5 Last Blood [2019] [Action] [x264 1920x804 AC3].mp4",  # tags and a resolution
        Recognized("movie", "Rambo 5 Last Blood", year=2019),
    ),
    ("Blade Runner 2049.mkv", Recognized("movie", "Blade Runner 2049")),  # a year far in the future is a title
    ("Spring.mp4", Recognized("movie", "Spring")),  # no year at all
    ("Film.2008.mkv", Recognized("movie", "Film", year=2008)),  # a placeholder word with a year is a title
    ("some.show.S01E02.mp4", Recognized("episode", "some show", season=1, episode=2)),
    (
        "Some Show - s10e11 - Title.mkv",
        Recognized("episode", "Some Show", season=10, episode=11, episode_title="Title"),
    ),
    ("Show Name 1x02.mkv", Recognized("episode", "Show Name", season=1, episode=2)),
    ("Café 1x03.mkv", Recognized("episode", "Café", season=1, episode=3)),
    # The four formats of the story, with folders
    ("Series/Show/Season 1/03 - Title.mkv", Recognized("episode", "Show", season=1, episode=3, episode_title="Title")),
    ("Series/Show/S02/E05.mkv", Recognized("episode", "Show", season=2, episode=5)),  # "E05" reads as episode 5
    ("Series/Show (2005)/Season 1/S01E02.mkv", Recognized("episode", "Show", season=1, episode=2)),
    # Release tags, double episodes, other separators
    ("Show.S01E02.720p.WEB-DL.x264-GRP.mkv", Recognized("episode", "Show", season=1, episode=2)),
    ("Show.S01E01E02.mkv", Recognized("episode", "Show", season=1, episode=1, last_episode=2)),
    (
        "Show S01E01-E02 Pilot.mkv",
        Recognized("episode", "Show", season=1, episode=1, last_episode=2, episode_title="Pilot"),
    ),
    ("Movie.Name.720p.mkv", Recognized("movie", "Movie Name")),  # tags without a year
    # Names of the demo library (docs/demo-library/hard-names.md)
    ("Films/Big.Buck.Bunny.2008.360p.x264.AAC-DEMO.mp4", Recognized("movie", "Big Buck Bunny", year=2008)),
    ("Films/Elephants Dream (2006).mov", Recognized("movie", "Elephants Dream", year=2006)),
    ("Films/test5.mkv", Recognized("unknown", "test5")),
    ("Films/Sintel (2010)/Sintel.2010.1080p.mkv", Recognized("movie", "Sintel", year=2010)),
    (
        "Films/Cosmos Laundromat - First Cycle (2015).mp4",
        Recognized("movie", "Cosmos Laundromat - First Cycle", year=2015),
    ),
    ("Films/glass.half.webm", Recognized("movie", "glass half")),
    ("Films/HERO_2018_2K.mp4", Recognized("movie", "HERO", year=2018)),
    ("Films/[Blender] Spring (2019) [2048x858].mkv", Recognized("movie", "Spring", year=2019)),
    ("Films/Charge (2022) 4K.mp4", Recognized("movie", "Charge", year=2022)),
    ("Films/Wing It! (2023).mp4", Recognized("movie", "Wing It!", year=2023)),
    (
        "Series/Caminandes/Saison 1/Caminandes - Épisode 1 - Llama Drama.mp4",
        Recognized("episode", "Caminandes", season=1, episode=1, episode_title="Llama Drama"),
    ),
    (
        "Series/Caminandes/Saison 1/Caminandes 1x02 Gran Dillama.mp4",
        Recognized("episode", "Caminandes", season=1, episode=2, episode_title="Gran Dillama"),
    ),
    (
        "Series/Caminandes/Saison 1/03 - Llamigos.webm",
        Recognized("episode", "Caminandes", season=1, episode=3, episode_title="Llamigos"),
    ),
    # Words that are also release tags stay in the title unless written as a tag
    ("Movies/Charlotte's Web.mkv", Recognized("movie", "Charlotte's Web")),
    ("Movies/The French Dispatch.mkv", Recognized("movie", "The French Dispatch")),
    ("Movies/The 4K Movie.mkv", Recognized("movie", "The 4K Movie")),
    ("Movie.Name.FRENCH.720p.WEB.mkv", Recognized("movie", "Movie Name")),
    ("Show.S01E01.The.Web.720p.mkv", Recognized("episode", "Show", season=1, episode=1, episode_title="The Web")),
    # A year in the series name, a movie with "Episode" in its title
    ("Doctor.Who.2005.S01E01.mkv", Recognized("episode", "Doctor Who", year=2005, season=1, episode=1)),
    ("Show.Name.(2024).S01E01.mkv", Recognized("episode", "Show Name", year=2024, season=1, episode=1)),
    ("Movies/Star.Wars.Episode.5.1980.mkv", Recognized("movie", "Star Wars Episode 5", year=1980)),
    (
        "Show/Season 1/Show - Episode 1 - Pilot (2019).mkv",
        Recognized("episode", "Show", season=1, episode=1, episode_title="Pilot"),
    ),
    # More episode forms
    ("Show/Season 1/Show.E05.mkv", Recognized("episode", "Show", season=1, episode=5)),
    ("The.Office.S01E01-E02-E03.mkv", Recognized("episode", "The Office", season=1, episode=1, last_episode=3)),
    ("Show - 1x01x02.mkv", Recognized("episode", "Show", season=1, episode=1, last_episode=2)),
    ("Show/Season 1/01-02.mkv", Recognized("episode", "Show", season=1, episode=1, last_episode=2)),
    # Not recognised: flagged to review rather than guessed
    ("VID_20230101_120000.mp4", Recognized("unknown", "VID 20230101 120000")),
    ("01.mkv", Recognized("unknown", "01")),  # a number outside a season folder
    ("WhatsApp Video 2023-05-06 at 12.00.00.mp4", Recognized("unknown", "WhatsApp Video 2023-05-06 at 12 00 00")),
    ("Clip-2023-05-06.mkv", Recognized("unknown", "Clip-2023-05-06")),
    ("Series/Season 1/S01E02.mkv", Recognized("unknown", "S01E02")),  # no series name anywhere
    # Windows separators
    ("C:\\Series\\Show\\Season 3\\04.mkv", Recognized("episode", "Show", season=3, episode=4)),
]


@pytest.mark.parametrize(("name", "expected"), CASES)
def test_recognize(name, expected):
    assert recognize(name) == expected


@pytest.mark.parametrize("rule", RULES, ids=lambda r: r.name)
def test_each_rule_recognises_its_example(rule):
    found = rule.apply(read_name(rule.example))
    assert found is not None
    assert recognize(rule.example) == found  # no earlier rule takes it


def test_is_video():
    assert is_video("/a/b.MKV")
    assert is_video("/a/b.mov")
    assert not is_video("/a/notes.txt")
