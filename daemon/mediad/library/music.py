"""Music recognition: the tags of an audio file, completed by its folder tree (#98, docs/daemon/music.md).

`read_local` and `read_remote` read the tags and the embedded front cover with tinytag (MIT, pure
Python: ID3, Vorbis comments of FLAC, Ogg and Opus, MP4, WAV). A WebDAV file is read through
`RangeFile`: bounded `Range` requests, never the whole file. Tags that cannot be read are never an
error: the file is indexed with what `from_folders` finds in its path, and nothing is invented.
"""

import io
import logging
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
    """Reading the tags of a remote file would cost more than its budget."""


def is_audio(path: str) -> bool:
    return PurePosixPath(path).suffix.lower() in AUDIO_EXTENSIONS


def _text(value) -> str | None:
    value = value.strip() if isinstance(value, str) else None
    return value or None


def _year(value) -> int | None:
    match = re.match(r"\s*(\d{4})", value) if isinstance(value, str) else None
    return int(match.group(1)) if match and 1000 < int(match.group(1)) < 3000 else None


def _positive(value) -> int | None:
    return value if isinstance(value, int) and value > 0 else None


def _info(tag: TinyTag) -> TrackInfo:
    """The fields of `tag`; several artists keep the first one (tinytag puts the others in `other`)."""
    return TrackInfo(
        title=_text(tag.title),
        artist=_text(tag.artist),
        album_artist=_text(tag.albumartist),
        album=_text(tag.album),
        disc=_positive(tag.disc),
        number=_positive(tag.track),  # "3/12" is read as track 3 of 12 by tinytag
        year=_year(tag.year),
        genre=_text(tag.genre),
        duration_ms=round(tag.duration * 1000) if tag.duration else None,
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


def _read(file, name: str, image: bool) -> TinyTag | None:
    try:
        return TinyTag.get(filename=name, file_obj=file, image=image)
    except (TinyTagException, OSError, ValueError) as exc:  # a broken tag block, or the budget spent
        log.info("tags not read (%s): %s", PurePosixPath(name).suffix, type(exc).__name__)
        return None


def read_local(file: Path) -> tuple[TrackInfo | None, Cover | None]:
    """The tags and cover of a file of this machine; (None, None) when they cannot be read."""
    try:
        with file.open("rb") as handle:
            tag = _read(handle, file.name, image=True)
    except OSError as exc:
        log.info("tags not read: %s", type(exc).__name__)
        return None, None
    return (None, None) if tag is None else (_info(tag), _cover(tag))


def read_remote(client: httpx.Client, base_url: str, path: str, size: int) -> tuple[TrackInfo | None, Cover | None]:
    """The tags and cover of a WebDAV file, read with Range requests within TAGS_BUDGET, then COVER_BUDGET."""
    remote = RangeFile(client, base_url.rstrip("/") + quote(path), size, TAGS_BUDGET)
    tag = _read(remote, path, image=False)
    if tag is None:
        return None, None
    remote.budget = COVER_BUDGET  # the blocks already read are not fetched again
    with_image = _read(remote, path, image=True)
    return _info(tag), _cover(with_image) if with_image else None


class RangeFile(io.RawIOBase):
    """A read-only, seekable view of a remote file, fetched by blocks of 64 KB with `Range` requests.

    The blocks are kept, so reading again costs nothing; fetching more than `budget` bytes in all
    raises BudgetSpent. A server that does not answer 206 with the exact block raises OSError.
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
            try:
                response = self._client.get(
                    self._url, headers={"Range": f"bytes={start}-{end}", "Accept-Encoding": "identity"}
                )
            except httpx.HTTPError as exc:
                raise OSError(type(exc).__name__) from None
            if response.status_code != 206 or len(response.content) != end - start + 1:
                raise OSError(f"the share answered {response.status_code} to a range")
            self._blocks[index] = response.content
        return self._blocks[index]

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
