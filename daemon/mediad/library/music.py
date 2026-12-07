"""Music recognition: the tags of an audio file, completed by its folder tree (#98, docs/daemon/music.md).

`read_local` and `read_remote` read the tags and the embedded front cover with tinytag (MIT, pure
Python: ID3, Vorbis comments of FLAC, Ogg and Opus, MP4, WAV). A WebDAV file is read through
`RangeFile`: bounded `Range` requests, never the whole file. Tags that cannot be read are never an
error: the file is indexed with what `from_folders` finds in its path, and nothing is invented. A file
that cannot be read now (locked, a share hiccup) raises `ReadFailed`, so that what is known of it is
kept and it is read again at the next run.
"""

import io
import logging
import math
import os
import re
from dataclasses import dataclass, fields, replace
from pathlib import Path, PurePosixPath
from urllib.parse import quote

import httpx
from tinytag import TinyTag, TinyTagException

from .images import MAX_IMAGE_BYTES

log = logging.getLogger("mediad.music")  # never a file path: it can hold a user's name

AUDIO_EXTENSIONS = {".mp3", ".flac", ".ogg", ".opus", ".m4a", ".wav"}  # ADR 0003, section 9
BLOCK = 64 * 1024  # one Range request
TAGS_BUDGET = 1024 * 1024  # bytes a WebDAV file may cost for its tags...
COVER_BUDGET = 4 * 1024 * 1024  # ...and for its cover too, reusing what the tags read
MAX_READ = 64 * 1024 * 1024  # one read of a local file: a block size written in a tag is not trusted
MAX_DISC, MAX_NUMBER = 999, 9999
MAX_DURATION_MS = 7 * 24 * 3600 * 1000  # a week: a longer duration is a broken header, not a track
_COVER_TYPES = {"image/jpeg": ".jpg", "image/png": ".png"}
_SIGNATURES = {".jpg": b"\xff\xd8\xff", ".png": b"\x89PNG\r\n\x1a\n"}


@dataclass(frozen=True)
class TrackInfo:
    """What is known of a track; None is unknown, never a guess."""

    title: str | None = None
    artist: str | None = None
    album_artist: str | None = None
    album: str | None = None
    disc: int | None = None
    number: int | None = None
    year: int | None = None
    genre: str | None = None
    duration_ms: int | None = None

    def completed_by(self, other: "TrackInfo") -> "TrackInfo":
        """These fields, with the missing ones taken from `other`."""
        return replace(self, **{f.name: getattr(other, f.name) for f in fields(self) if getattr(self, f.name) is None})


@dataclass(frozen=True)
class Cover:
    data: bytes
    suffix: str  # ".jpg" or ".png"


class BudgetSpent(OSError):
    """Reading the tags would cost more than the budget of a remote file, or one read more than MAX_READ."""


class NoRanges(OSError):
    """The share answers a `Range` request with the whole file: the file is never downloaded for its tags."""


class ReadFailed(OSError):
    """The file cannot be read now (I/O or network error); a parse error or a spent budget is not one."""


def is_audio(path: str) -> bool:
    return PurePosixPath(path).suffix.lower() in AUDIO_EXTENSIONS


def _text(value) -> str | None:
    value = value.strip() if isinstance(value, str) else None
    return value or None


def _year(value) -> int | None:
    match = re.match(r"\s*(\d{4})", value) if isinstance(value, str) else None
    return int(match.group(1)) if match and 1000 < int(match.group(1)) < 3000 else None


def _bounded(value, top: int) -> int | None:
    """A whole number from 1 to `top`, else None: past it the tag is garbage (and SQLite holds 64 bits)."""
    return value if isinstance(value, int) and not isinstance(value, bool) and 0 < value <= top else None


def _duration_ms(tag: TinyTag | None) -> int | None:
    seconds = tag.duration if tag else None
    if not isinstance(seconds, int | float) or not math.isfinite(seconds):
        return None
    return _bounded(round(seconds * 1000), MAX_DURATION_MS)


def _info(tag: TinyTag, timed: TinyTag | None) -> TrackInfo:
    """The fields of `tag`, the duration of `timed`; several artists keep the first one (tinytag puts
    the others in `other`)."""
    return TrackInfo(
        title=_text(tag.title),
        artist=_text(tag.artist),
        album_artist=_text(tag.albumartist),
        album=_text(tag.album),
        disc=_bounded(tag.disc, MAX_DISC),
        number=_bounded(tag.track, MAX_NUMBER),  # "3/12" is read as track 3 of 12 by tinytag
        year=_year(tag.year),
        genre=_text(tag.genre),
        duration_ms=_duration_ms(timed),
    )


def _cover(tag: TinyTag) -> Cover | None:
    """The front cover, else the first image; only a JPEG or PNG whose bytes match its type."""
    image = tag.images.front_cover or tag.images.any
    if image is None or not image.data or len(image.data) > MAX_IMAGE_BYTES:
        return None
    suffix = _COVER_TYPES.get((image.mime_type or "").lower())
    if suffix is None:  # some taggers write no type: trust the bytes
        suffix = next((s for s, sig in _SIGNATURES.items() if image.data.startswith(sig)), None)
    if suffix is None or not image.data.startswith(_SIGNATURES[suffix]):
        return None
    return Cover(bytes(image.data), suffix)


def _read(file, name: str, duration: bool = False, image: bool = False) -> TinyTag | None:
    """What tinytag reads in `file`; None when it finds no tags it can read within the limits.

    ReadFailed goes up: the file could not be read now, which says nothing of its tags.
    """
    try:
        return TinyTag.get(filename=name, file_obj=file, duration=duration, image=image)
    except Exception as exc:  # any parse error; tinytag wraps what its parsers raise in ParseError
        cause = exc.__cause__ if isinstance(exc, TinyTagException) else exc
        if isinstance(cause, ReadFailed):
            raise cause from None
        log.info("tags not read (%s): %s", PurePosixPath(name).suffix, type(cause or exc).__name__)
        return None


def _read_all(file, name: str, cover_budget=None) -> tuple[TrackInfo | None, Cover | None]:
    """The tags first, then the duration and the cover apart: a failure of either never loses the tags.

    An Ogg duration needs the last page: past the budget of a remote file, it stays unknown.
    """
    tag = _read(file, name)
    if tag is None:
        return None, None
    timed = _read(file, name, duration=True)
    if cover_budget:
        cover_budget()
    with_image = _read(file, name, image=True)
    return _info(tag, timed), _cover(with_image) if with_image else None


def read_local(file: Path) -> tuple[TrackInfo | None, Cover | None]:
    """The tags and cover of a file of this machine; (None, None) when it holds none that can be read.

    Raises ReadFailed when the file cannot be opened or read now (another program locks it, for example).
    """
    try:
        handle = file.open("rb")
    except OSError as exc:
        raise ReadFailed(type(exc).__name__) from None
    with handle:
        return _read_all(_LocalFile(handle), file.name)


def read_remote(client: httpx.Client, base_url: str, path: str, size: int) -> tuple[TrackInfo | None, Cover | None]:
    """The tags and cover of a WebDAV file, read with Range requests within TAGS_BUDGET, then COVER_BUDGET.

    Raises ReadFailed when the share cannot answer now.
    """
    remote = RangeFile(client, base_url.rstrip("/") + quote(path), size, TAGS_BUDGET)

    def for_the_cover() -> None:
        remote.budget = COVER_BUDGET  # the blocks already read are not fetched again

    return _read_all(remote, path, for_the_cover)


def _clamped(size: int | None, left: int, budget: int) -> int:
    """The size of a read: never past the end of the file, never more than `budget` (BudgetSpent)."""
    wanted = left if size is None or size < 0 else min(size, left)
    if wanted > budget:
        raise BudgetSpent("one read is larger than the budget")
    return wanted


class _LocalFile:
    """A local file for tinytag (`read`, `seek`, `tell`), whose `read` allocates no more than the bytes left.

    A size written in the file is not trusted: a 54-byte file declaring a 512 MB block reads 46 bytes.
    Any OSError of the handle is ReadFailed: the file cannot be read now.
    """

    def __init__(self, handle) -> None:
        self._handle, self._size = handle, _now(os.fstat, handle.fileno()).st_size

    def read(self, size: int = -1) -> bytes:
        wanted = _clamped(size, max(0, self._size - self.tell()), MAX_READ)
        return _now(self._handle.read, wanted)

    def seek(self, offset: int, whence: int = io.SEEK_SET) -> int:
        # As in RangeFile, a position before the start is the start: a broken file, not a read error.
        base = {io.SEEK_SET: 0, io.SEEK_CUR: self.tell(), io.SEEK_END: self._size}[whence]
        return _now(self._handle.seek, max(0, base + offset))

    def tell(self) -> int:
        return _now(self._handle.tell)


def _now(call, *args):
    """`call(*args)` on a local file; an OSError there means the file cannot be read now (ReadFailed)."""
    try:
        return call(*args)
    except OSError as exc:
        raise ReadFailed(type(exc).__name__) from None


class RangeFile(io.RawIOBase):
    """A read-only, seekable view of a remote file, fetched by blocks of 64 KB with `Range` requests.

    The blocks are kept, so reading again costs nothing; fetching more than `budget` bytes in all
    raises BudgetSpent, and so does one read larger than the budget, before anything is allocated. A
    server that answers 200 (it ignores `Range`) raises NoRanges without reading the body; a network
    error, or another answer than 206 with the exact block (by its `Content-Range` and its length), raises
    ReadFailed.
    """

    def __init__(self, client: httpx.Client, url: str, size: int, budget: int) -> None:
        super().__init__()
        self._client, self._url, self._size, self._pos = client, url, size, 0
        self._blocks: dict[int, bytes] = {}
        self.budget = budget

    def readable(self) -> bool:
        return True

    def seekable(self) -> bool:
        return True

    def tell(self) -> int:
        return self._pos

    def seek(self, offset: int, whence: int = io.SEEK_SET) -> int:
        base = {io.SEEK_SET: 0, io.SEEK_CUR: self._pos, io.SEEK_END: self._size}[whence]
        self._pos = max(0, base + offset)
        return self._pos

    def _block(self, index: int) -> bytes:
        if index not in self._blocks:
            start = index * BLOCK
            end = min(start + BLOCK, self._size) - 1
            if sum(map(len, self._blocks.values())) + end - start + 1 > self.budget:
                raise BudgetSpent("the tags are further than the budget allows")
            self._blocks[index] = self._fetch(start, end)
        return self._blocks[index]

    def _fetch(self, start: int, end: int) -> bytes:
        """Bytes `start` to `end`; the body is read only from a 206, and never past the block."""
        wanted, data = end - start + 1, bytearray()
        headers = {"Range": f"bytes={start}-{end}", "Accept-Encoding": "identity"}
        try:
            with self._client.stream("GET", self._url, headers=headers) as response:
                if response.status_code == 200:
                    raise NoRanges("the share ignores Range")
                if response.status_code != 206:
                    raise ReadFailed(f"the share answered {response.status_code} to a range")
                # Another range of the same length would be wrong bytes, read without an error.
                if not response.headers.get("content-range", "").strip().lower().startswith(f"bytes {start}-{end}/"):
                    raise ReadFailed("the share answered another range")
                for chunk in response.iter_bytes():
                    data += chunk
                    if len(data) > wanted:
                        break
        except httpx.HTTPError as exc:
            raise ReadFailed(type(exc).__name__) from None
        if len(data) != wanted:
            raise ReadFailed("the share answered another range")
        return bytes(data)

    def read(self, size: int | None = -1) -> bytes:
        return super().read(_clamped(size, max(0, self._size - self._pos), self.budget))

    def readinto(self, buffer) -> int:
        count = min(len(buffer), max(0, self._size - self._pos))
        done = 0
        while done < count:
            index, offset = divmod(self._pos + done, BLOCK)
            chunk = self._block(index)[offset : offset + count - done]
            buffer[done : done + len(chunk)] = chunk
            done += len(chunk)
        self._pos += done
        return done


# --- The folder tree (#373) -------------------------------------------------------------------

_NUMBERED = re.compile(r"(?:(?P<disc>\d)-)?(?P<number>\d{1,3})\s*(?:[-.)]\s*|\s+)(?P<title>\S.*)")
_ARTIST_TITLE = re.compile(r"(?P<artist>\S.*?)\s+-\s+(?P<title>\S.*)")
_ARTIST_ALBUM = re.compile(r"(?P<artist>\S.*?)\s+-\s+(?P<album>\S.*?)(?:\s+\((?P<year>\d{4})\))?")
_ALBUM_YEAR = re.compile(r"(?P<album>\S.*?)\s+\((?P<year>\d{4})\)")
_DISC = re.compile(r"(?:cd|disc|disk)\s*(?P<disc>\d{1,2})", re.IGNORECASE)


def from_folders(path: str) -> TrackInfo:
    """What the path of a file says, by the rules of docs/daemon/music.md; `path` is relative to the source."""
    parts = PurePosixPath(path).parts[1:] if path.startswith("/") else PurePosixPath(path).parts
    stem, folders = PurePosixPath(parts[-1]).stem.strip(), list(parts[:-1])
    found: dict = {}
    if match := _NUMBERED.fullmatch(stem):
        found |= {"number": int(match["number"]) or None, "title": match["title"].strip()}
        found |= {"disc": int(match["disc"])} if match["disc"] else {}
    elif not folders and (match := _ARTIST_TITLE.fullmatch(stem)):
        found |= {"artist": match["artist"], "title": match["title"]}
    else:
        found["title"] = stem or None
    if folders and (match := _DISC.fullmatch(folders[-1].strip())):
        found.setdefault("disc", int(match["disc"]) or None)
        folders.pop()
    if folders:
        album = folders[-1].strip()
        if match := _ARTIST_ALBUM.fullmatch(album):
            found |= {"artist": match["artist"], "album": match["album"]}
            found |= {"year": int(match["year"])} if match["year"] else {}
        else:
            match = _ALBUM_YEAR.fullmatch(album)
            found |= {"album": match["album"], "year": int(match["year"])} if match else {"album": album}
            if len(folders) > 1:
                found.setdefault("artist", folders[-2].strip() or None)
    return TrackInfo(**found)
