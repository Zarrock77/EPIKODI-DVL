# Hard file names

The install script gives each video the name below (#312), and the recognition tests import the same
list from the [manifest](manifest.md) (#272). The names are made hard on purpose, so that the
recognition is put to the test in front of the jury. Twelve of the sixteen are hard.

## Installed names and expected recognition

| Installed name | Must be recognised as | What makes it hard |
|---|---|---|
| `Films/Big.Buck.Bunny.2008.360p.x264.AAC-DEMO.mp4` | movie: Big Buck Bunny, 2008 | release tags after the year: resolution, codecs and a group name |
| `Films/Elephants Dream (2006).mov` | movie: Elephants Dream, 2006 | clean |
| `Films/test5.mkv` | to review | no title and no year in the name |
| `Films/Sintel (2010)/Sintel.2010.1080p.mkv` | movie: Sintel, 2010 | clean |
| `Films/Tears of Steel (2012)/Tears of Steel (2012).mov` | movie: Tears of Steel, 2012 | clean, with `.en.srt` and `.fr.srt` next to it |
| `Films/Cosmos Laundromat - First Cycle (2015).mp4` | movie: Cosmos Laundromat: First Cycle, 2015 | a subtitle in the title, its `:` written ` - ` because Windows forbids `:` in file names |
| `Films/glass.half.webm` | movie: Glass Half, no year | no year, lower case, dots instead of spaces |
| `Films/HERO_2018_2K.mp4` | movie: Hero, 2018 | upper case, underscores, a resolution tag, a title shared by many films |
| `Films/[Blender] Spring (2019) [2048x858].mkv` | movie: Spring, 2019 | a bracketed tag before the title, the resolution in brackets, a one-word title |
| `Films/Coffee Run.mp4` | movie: Coffee Run, no year | no year |
| `Films/Charge (2022) 4K.mp4` | movie: Charge, 2022 | clean |
| `Films/charge.2022.720p.mp4` | movie: Charge, 2022 | the same film under another spelling: one film with two versions |
| `Films/Wing It! (2023).mp4` | movie: Wing It!, 2023 | punctuation inside the title |
| `Series/Caminandes/Saison 1/Caminandes - Épisode 1 - Llama Drama.mp4` | episode: Caminandes S01E01, Llama Drama | French words and an accent, no SxxEyy |
| `Series/Caminandes/Saison 1/Caminandes 1x02 Gran Dillama.mp4` | episode: Caminandes S01E02, Gran Dillama | the `1x02` form |
| `Series/Caminandes/Saison 1/03 - Llamigos.webm` | episode: Caminandes S01E03, Llamigos | only the episode number: the series and the season come from the folders |

## Comparing a result with the expected one

- Titles are compared after removing case and punctuation differences: "Cosmos Laundromat First
  Cycle" matches "Cosmos Laundromat: First Cycle".
- "No year" means the recognition must not invent one; the year then comes from the metadata
  lookup (TMDB, #99) or stays empty.
- An episode title is a bonus: the series, the season and the episode number are what must match.

## Not covered by a real file

A year inside a title and a double episode (`S01E01E02`) have no free film or series to carry
them. They belong to the name-only cases of the recognition test set (#272), which has at least
30 names and includes the sixteen above.
