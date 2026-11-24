# Daemon: file name recognition

Part of the [daemon documentation](README.md). Code: `daemon/mediad/library/recognize.py`; tests:
`daemon/tests/test_recognize.py`; where the results are stored: [catalogue.md](catalogue.md).

`recognize(path)` tells from a path what a video file is: a movie (title, year), an episode (series,
season, episode, episode title) or `unknown`. It reads the file name and its folders, then tries the
rules of the table `RULES` in order: the first rule that answers wins. An `unknown` file is not
looked up on TMDB and is flagged "to review" in the catalogue (#104 lets the user correct it).

## The rules, in order

| Rule | Example | What it reads |
|---|---|---|
| SxxEyy marker | `Show.Name.S01E02.720p.mkv` | also `S01E01E02` and `S01E01-E02-E03` for several episodes, `S00` for the specials |
| NxNN marker | `Show Name 1x02 Title.mkv` | also `1x01x02` |
| Episode word | `Show/Saison 1/Show - Épisode 1 - Title.mp4` | `Episode`, `Épisode`, `Ep`; outside a season folder a year after the number makes a movie (`Star.Wars.Episode.5.1980.mkv`) |
| Number in a season folder | `Show/Season 1/03 - Title.mkv` | also `01-02`, `Show - 05 - Title`, `E05`, `Show.E05`; season folders are `Season`, `Saison`, `Staffel`, `Temporada` or `S01` |
| Absolute number | `[Group] Show - 05 (1080p).mkv` | a 2- or 3-digit number after ` - ` with only tags after it, when the name starts with a `[Group]` tag or sits under a series folder (`Series`, `TV`, `Shows`, `Anime`); no season. `Films/Rocky - 02.mkv` stays a movie |
| Placeholder name | `Films/test5.mkv` | camera, phone and test names (`VID_...`, `WhatsApp Video ...`, `Clip-2023-05-06`): `unknown`. A lone year after the word makes a title (`Film.2008.mkv`) |
| Year | `Big.Buck.Bunny.2008.1080p.mkv` | a 4-digit year (19xx, 20xx) after a separator, or glued at the end after three letters, the last in lower case (`Inception2010`, not `X2000`) |
| Title only | `Coffee Run.mp4` | the name without its tags, when it has a letter; otherwise `unknown` |

Common to all rules:

- The last year wins (`2012.2009.mkv` is the film `2012` of 2009), a year later than next year is
  part of the title (`Blade Runner 2049.mkv`), and a resolution (`1920x804`) is never a year.
- Release tags end the title. A strong tag (`720p`, `x264`, `WEB-DL`, `1920x1080`...) always does; a
  weak tag that is also a word (`WEB`, `FRENCH`, `4K`, `PROPER`...) only in capitals at the end, so
  `Charlotte's Web.mkv` keeps its title. A leading `[Group]` tag is dropped.
- For an episode, the text before the marker is the series, and a year at its end goes to `year`
  (`Doctor.Who.2005.S01E01`). When it is empty, the nearest folder that is neither a season folder
  nor a generic one (`Series`, `Films`, `Movies`...) is the series. The text after the marker, up to
  the tags, is the episode title. An episode with no series name anywhere is `unknown`.

## Adding a rule

1. Add the file name that fails to `CASES` in `daemon/tests/test_recognize.py`, with what makes it
   hard and the expected result, and see it fail (`uv run pytest tests/test_recognize.py`).
2. Write the rule in `recognize.py`: a function that takes a `Name` (`stem`, `folders` from the
   nearest up) and returns a `Recognized`, or `None` when it does not apply. Reuse the helpers
   (`_clean`, `_before_tags`, `_split_year`, `_episode`).
3. Add it to `RULES` with a name and one example, at the right place: before a rule that would take
   the name wrongly, after the rules that must keep their names. `test_each_rule_recognises_its_example`
   checks that each rule answers its example and that no earlier rule takes it.
4. Run the whole file: every existing case must still pass. A name no rule can solve stays in
   `CASES` with the result `unknown`, never deleted.

## Tests

`test_recognize.py` holds the hard cases (at least 30, checked by a test), each with what makes it
hard: years, tags, accents and non-Latin titles, double episodes, specials, season folders, absolute
numbers, names with no hint, and every name of the demo library. When the demo library manifest
(`daemon/scripts/demo_library.toml`, #176) is present, a test also checks each installed name
against the `expect` written in it.

## Known limits

- The content type of a source (#82) is not used yet: `Show - Episode 120.mkv` outside a season
  folder has no season, and an absolute number is stored in season 1.
- A name with no letter (`1917.mkv`, `300.mkv`) and a placeholder word followed by digits
  (`Movie 43.mkv`) are `unknown`; `101.mkv` in a season folder is episode 101, not season 1 episode 1.
