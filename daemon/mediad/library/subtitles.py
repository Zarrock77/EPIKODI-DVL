"""External subtitle files: the `.srt`, `.vtt` and `.ass` files next to a video (#375).

A subtitle file belongs to the video of its folder whose name it starts with, letter case aside:
`Tears of Steel (2012).en.srt` and `Tears of Steel (2012).forced.srt` both go with
`Tears of Steel (2012).mkv`. When several videos fit (`Show.mkv` and `Show.Extended.mkv`), the
longest name wins. The dot-separated parts between the two names describe the file: a part of 2 or 3
letters is its language, `forced`, `sdh` and `cc` are flags, any other part is ignored.

shortcut: a part of 2 or 3 letters is taken for a language code without checking it against ISO 639,
so `Movie.abc.srt` reads as the language "abc". Revisit with a list of codes if a real name trips on it.
"""

import posixpath
import sqlite3
from collections.abc import Iterable
from dataclasses import dataclass
from pathlib import PurePosixPath

from .recognize import is_video

SUBTITLE_EXTENSIONS = {".srt", ".vtt", ".ass"}
# The player reads a subtitle file whole into memory. A real one is well under 1 MB: above this, the file is
# misnamed or made to be large, and it is not offered.
MAX_SUBTITLE_BYTES = 5 * 1024 * 1024
_FORCED = "forced"
_HEARING_IMPAIRED = {"sdh", "cc"}  # not "hi": it is also the code of Hindi


def is_subtitle(path: str) -> bool:
    return PurePosixPath(path).suffix.lower() in SUBTITLE_EXTENSIONS


@dataclass(frozen=True)
class Description:
    """What the name of a subtitle file says about it."""

    language: str | None  # as written in the name, lower case: "en", "fre"; None when the name has none
    forced: bool  # only the lines spoken in another language than the audio
    hearing_impaired: bool  # with the sounds described too (SDH)
    format: str  # the extension without its dot: "srt", "vtt" or "ass"


def _tags(subtitle: str, video: str) -> list[str] | None:
    """The parts of the subtitle name after the video name; None when the file is not that video's."""
    name = PurePosixPath(subtitle).stem.casefold()  # without its extension
    stem = PurePosixPath(video).stem.casefold()
    if name == stem:
        return []
    if name.startswith(stem + "."):
        return name[len(stem) + 1 :].split(".")
    return None


def owner(subtitle: str, videos: Iterable[str]) -> str | None:
    """The video of `videos` that the subtitle file at `subtitle` belongs to; None when no video fits.

    Only the videos of the same folder count; the longest name wins.
    """
    folder = posixpath.dirname(subtitle)
    fits = [v for v in videos if posixpath.dirname(v) == folder and _tags(subtitle, v) is not None]
    return max(fits, key=lambda v: (len(PurePosixPath(v).stem), v), default=None)


def describe(subtitle: str, video: str) -> Description:
    """Read the language and the flags of `subtitle` from the parts of its name after `video`'s."""
    tags = _tags(subtitle, video) or []
    flags = {_FORCED, *_HEARING_IMPAIRED}
    language = next((t for t in tags if 2 <= len(t) <= 3 and t.isascii() and t.isalpha() and t not in flags), None)
    return Description(
        language=language,
        forced=_FORCED in tags,
        hearing_impaired=bool(_HEARING_IMPAIRED & set(tags)),
        format=PurePosixPath(subtitle).suffix.lower().removeprefix("."),
    )


def apply_subtitles(
    db: sqlite3.Connection, source_id: str, paths: Iterable[str], folders: set[str] | None = None
) -> int:
    """Link the subtitle files a walk saw (`paths`) to the present videos of `source_id`.

    Only the differences are written, so a link keeps its id from one index to the next. A link
    whose file or video is gone, or renamed apart, is removed. `folders` holds the folders the walk
    read when it skipped some: a link outside them is kept, its files were not seen. None: the walk
    read every folder. Returns the number of subtitle files linked by this walk.
    """
    by_folder: dict[str, list[str]] = {}
    media_ids: dict[str, int] = {}
    for media_id, path in db.execute("SELECT id, path FROM media WHERE source_id = ? AND status = 'ok'", (source_id,)):
        if not is_video(path):  # an audio file is a media row too, but never owns a subtitle file
            continue
        by_folder.setdefault(posixpath.dirname(path), []).append(path)
        media_ids[path] = media_id
    wanted = set()
    for path in paths:
        video = owner(path, by_folder.get(posixpath.dirname(path), []))
        if video is not None:
            wanted.add((media_ids[video], path))

    def seen(path: str) -> bool:
        return folders is None or posixpath.dirname(path) in folders

    existing = db.execute(
        "SELECT s.id, s.media_id, s.path, m.path FROM subtitle s JOIN media m ON m.id = s.media_id "
        "WHERE m.source_id = ?",
        (source_id,),
    ).fetchall()
    linked = {(media_id, path) for _, media_id, path, _ in existing}
    stale = [
        (row_id,)
        for row_id, media_id, path, video in existing
        if (media_id, path) not in wanted and (seen(path) or seen(video))
    ]
    db.execute("BEGIN")
    try:
        db.executemany("DELETE FROM subtitle WHERE id = ?", stale)
        db.executemany("INSERT INTO subtitle (media_id, path) VALUES (?, ?)", sorted(wanted - linked))
        db.execute("COMMIT")
    except BaseException:
        db.execute("ROLLBACK")
        raise
    return len(wanted)
