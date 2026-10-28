import pytest

from mediad.library.recognize import Recognized, is_video, recognize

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
    ("some.show.S01E02.mp4", Recognized("episode", "some show", season=1, episode=2)),
    ("Some Show - s10e11 - Title.mkv", Recognized("episode", "Some Show", season=10, episode=11)),
    ("Show Name 1x02.mkv", Recognized("episode", "Show Name", season=1, episode=2)),
    ("Café 1x03.mkv", Recognized("episode", "Café", season=1, episode=3)),
]


@pytest.mark.parametrize(("name", "expected"), CASES)
def test_recognize(name, expected):
    assert recognize(name) == expected


def test_is_video():
    assert is_video("/a/b.MKV")
    assert not is_video("/a/notes.txt")
