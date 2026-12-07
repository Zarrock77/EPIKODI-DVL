"""Reading audio tags and covers, locally and over WebDAV, and the folder tree fallback (#372, #373).

Every sample file is written by `audio_samples` in the test: no media file is committed.
"""

import io
import tracemalloc

import httpx
import pytest
from audio_samples import (
    JPEG,
    MP3_FRAME,
    PNG,
    broken_mp3,
    flac,
    m4a,
    mp3,
    opus,
    opus_audio_page,
    wav_with_a_lying_list_chunk,
)

from mediad.library import music
from mediad.library.music import Cover, TrackInfo, from_folders, read_local, read_remote


def _read(tmp_path, name, data):
    path = tmp_path / name
    path.write_bytes(data)
    return read_local(path)


def test_id3v2_3_with_utf16_text_a_track_of_a_total_and_a_jpeg_cover(tmp_path):
    tags = {"TIT2": "Jóga", "TPE1": "Björk", "TALB": "Homogenic", "TRCK": "3/12", "TYER": "1997", "TCON": "Electronic"}
    info, cover = _read(tmp_path, "a.mp3", mp3(tags, version=3, cover=JPEG))
    assert info == TrackInfo("Jóga", "Björk", None, "Homogenic", None, 3, 1997, "Electronic", info.duration_ms)
    assert 1000 <= info.duration_ms <= 1100  # 40 frames of 1152 samples at 44.1 kHz
    assert cover == Cover(JPEG, ".jpg")


def test_id3v2_4_with_utf8_text_a_full_date_and_a_png_cover(tmp_path):
    tags = {"TIT2": "Song", "TPE1": "Artist", "TPE2": "Various", "TALB": "Album", "TRCK": "1", "TDRC": "2001-05-03"}
    info, cover = _read(tmp_path, "a.mp3", mp3(tags, version=4, cover=PNG))
    assert (info.title, info.artist, info.album_artist, info.number, info.year) == (
        "Song",
        "Artist",
        "Various",
        1,
        2001,
    )
    assert cover == Cover(PNG, ".png")


def test_flac_vorbis_comments_and_a_picture_block(tmp_path):
    tags = {"TITLE": "T", "ARTIST": "A", "ALBUMARTIST": "AA", "ALBUM": "Al", "TRACKNUMBER": "2", "DISCNUMBER": "1",
            "DATE": "2010", "GENRE": "Jazz"}  # fmt: skip
    info, cover = _read(tmp_path, "a.flac", flac(tags, cover=PNG))
    assert info == TrackInfo("T", "A", "AA", "Al", 1, 2, 2010, "Jazz", 2000)
    assert cover == Cover(PNG, ".png")


def test_ogg_opus_comments(tmp_path):
    info, cover = _read(tmp_path, "a.opus", opus({"TITLE": "O", "ARTIST": "Op", "ALBUM": "Ob", "TRACKNUMBER": "4"}))
    assert info == TrackInfo("O", "Op", None, "Ob", None, 4, None, None, 3000)
    assert cover is None


def test_mp4_ilst_with_a_track_number_and_a_cover(tmp_path):
    tags = {b"\xa9nam": "M", b"\xa9ART": "MA", b"aART": "MAA", b"\xa9alb": "MB", b"\xa9day": "2015", b"\xa9gen": "Pop"}
    info, cover = _read(tmp_path, "a.m4a", m4a(tags, track=(5, 9), cover=JPEG))
    assert info == TrackInfo("M", "MA", "MAA", "MB", None, 5, 2015, "Pop", 2000)
    assert cover == Cover(JPEG, ".jpg")


def test_several_artists_keep_the_first_one(tmp_path):
    data = flac({"TITLE": "Duet", "ARTIST": "Björk"} | {"ARTIST ": "ignored"})  # a second key spelled apart
    assert _read(tmp_path, "a.flac", data)[0].artist == "Björk"
    two = mp3({"TPE1": "Björk\x00Thom Yorke"}, version=4)  # ID3v2.4 separates several values with a null
    assert _read(tmp_path, "b.mp3", two)[0].artist == "Björk"


def test_no_tags_at_all_gives_empty_fields(tmp_path):
    info, cover = _read(tmp_path, "a.mp3", mp3())
    assert (info.title, info.artist, info.album, cover) == (None, None, None, None)


def test_a_broken_tag_block_is_read_without_an_error(tmp_path, caplog):
    info, cover = _read(tmp_path, "Secret Name.mp3", broken_mp3())
    assert (info.title, info.artist, cover) == (None, None, None)
    assert "Secret Name" not in caplog.text


def test_a_file_that_is_no_audio_gives_no_field_and_logs_no_path(tmp_path, caplog):
    assert _read(tmp_path, "Private.mp3", b"not audio at all") == (TrackInfo(), None)
    assert _read(tmp_path, "Private.flac", b"not audio at all") == (None, None)  # FLAC is checked by its magic
    assert "Private" not in caplog.text


def test_a_cover_whose_bytes_are_not_an_image_is_dropped(tmp_path):
    assert _read(tmp_path, "a.mp3", mp3({"TIT2": "x"}, cover=b"GIF89a....."))[1] is None


@pytest.mark.parametrize(
    ("path", "expected"),
    [
        ("/Artist/Album/03 - Title.mp3", TrackInfo("Title", "Artist", None, "Album", None, 3)),
        ("/Björk - Homogenic (1997)/04. Jóga.flac", TrackInfo("Jóga", "Björk", None, "Homogenic", None, 4, 1997)),
        ("/Artist/Album (2001)/CD2/07 Song.ogg", TrackInfo("Song", "Artist", None, "Album", 2, 7, 2001)),
        ("/Artist/Album/Disc 1/1-02 Song.m4a", TrackInfo("Song", "Artist", None, "Album", 1, 2)),
        ("/Misc/07 Song.mp3", TrackInfo("Song", None, None, "Misc", None, 7)),
        ("/Artist - Title.mp3", TrackInfo("Title", "Artist")),
        ("/Title.mp3", TrackInfo("Title")),
        ("/Album/Track.opus", TrackInfo("Track", None, None, "Album")),
    ],
)
def test_the_folder_tree_rules(path, expected):
    assert from_folders(path) == expected


def test_tags_are_completed_by_the_folders_and_never_overwritten():
    tags = TrackInfo(title="Tagged", artist="Tagged Artist")
    merged = tags.completed_by(from_folders("/Folder Artist/Folder Album/05 - File Title.mp3"))
    assert merged == TrackInfo("Tagged", "Tagged Artist", None, "Folder Album", None, 5)


class _Share:
    """A WebDAV file of `size` bytes: `head`, then `fill` repeated, then `tail`; it answers ranges only."""

    def __init__(self, head: bytes, size: int, tail=b"", fill=b"\x00", ranges=True) -> None:
        self.head, self.size, self.tail, self.fill, self.ranges, self.served = head, size, tail, fill, ranges, 0

    def byte(self, start: int, end: int) -> bytes:
        out = bytearray(end - start + 1)
        for i in range(start, end + 1):
            out[i - start] = self.head[i] if i < len(self.head) else self.fill[(i - len(self.head)) % len(self.fill)]
        tail_start = self.size - len(self.tail)
        for i in range(max(start, tail_start), end + 1):
            out[i - start] = self.tail[i - tail_start]
        return bytes(out)

    def handle(self, request: httpx.Request) -> httpx.Response:
        wanted = request.headers.get("range", "")
        if not self.ranges or not wanted:
            return httpx.Response(200, content=self._whole())  # streamed: only what is read is counted
        start, end = (int(x) for x in wanted.removeprefix("bytes=").split("-"))
        body = self.byte(start, min(end, self.size - 1))
        self.served += len(body)
        return httpx.Response(206, content=body, headers={"Content-Range": _content_range(start, len(body), self.size)})

    def _whole(self):
        for start in range(0, self.size, music.BLOCK):
            chunk = self.byte(start, min(start + music.BLOCK, self.size) - 1)
            self.served += len(chunk)
            yield chunk


def _content_range(start: int, length: int, size: int) -> str:
    return f"bytes {start}-{start + length - 1}/{size}"


def _remote(share: _Share, name: str = "/Music/a.mp3"):
    with httpx.Client(transport=httpx.MockTransport(share.handle)) as client:
        return read_remote(client, "http://nas/m", name, share.size)


def test_a_big_remote_file_is_read_by_a_few_ranges(tmp_path):
    head = mp3({"TIT2": "Remote", "TPE1": "Artist"}, version=4, cover=JPEG, frames=3)
    share = _Share(head, 50 * 1024 * 1024, fill=MP3_FRAME)  # 50 MB of audio frames after the tag
    info, cover = _remote(share)
    assert (info.title, info.artist, cover) == ("Remote", "Artist", Cover(JPEG, ".jpg"))
    assert share.served <= music.TAGS_BUDGET + music.COVER_BUDGET
    assert share.served < share.size // 10


def test_an_mp4_with_its_moov_at_the_end_is_read_without_its_media_data(tmp_path):
    data = m4a({b"\xa9nam": "Late moov"})
    ftyp_end = data.index(b"moov") - 4
    moov = data[ftyp_end : data.index(b"mdat") - 4]
    size = 40 * 1024 * 1024
    mdat = (size - ftyp_end - len(moov)).to_bytes(4, "big") + b"mdat"
    share = _Share(data[:ftyp_end] + mdat, size, tail=moov)
    info, _ = _remote(share, "/a.m4a")
    assert info.title == "Late moov"
    assert share.served <= music.TAGS_BUDGET + music.COVER_BUDGET


def test_tags_beyond_the_budget_fall_back_on_the_folders(monkeypatch):
    monkeypatch.setattr(music, "TAGS_BUDGET", music.BLOCK)  # one block only: the tag needs two
    head = mp3({"TIT2": "x" * (100 * 1024)}, version=4)
    assert _remote(_Share(head, 10 * 1024 * 1024)) == (None, None)


def test_a_share_without_ranges_gives_no_tags():
    share = _Share(mp3({"TIT2": "x"}), 10 * 1024 * 1024, ranges=False)
    assert _remote(share) == (None, None)
    assert share.served == 0


def test_values_past_their_range_are_unknown_so_sqlite_never_sees_them(tmp_path):
    tags = {"TITLE": "Big", "TRACKNUMBER": "99999999999999999999", "DISCNUMBER": "1000"}
    info, _ = _read(tmp_path, "a.flac", flac(tags))
    assert (info.title, info.number, info.disc) == ("Big", None, None)
    longest = (2**63 - 1 - 312) // 48000  # the last granule position near 2**63 - 1
    info, _ = _read(tmp_path, "a.opus", opus({"TITLE": "Long"}, seconds=longest))
    assert (info.title, info.duration_ms) == ("Long", None)


def test_a_block_size_written_in_the_file_is_never_allocated(tmp_path):
    data = wav_with_a_lying_list_chunk(512 * 1024 * 1024)  # 54 bytes declaring a 512 MB chunk
    tracemalloc.start()
    try:
        _read(tmp_path, "a.wav", data)
        _remote(_Share(data, len(data)), "/a.wav")
        peak = tracemalloc.get_traced_memory()[1]
    finally:
        tracemalloc.stop()
    assert peak < 16 * 1024 * 1024


def test_the_tags_of_an_ogg_file_past_the_budget_are_read_without_its_duration():
    tagged = opus({"TITLE": "Big Opus", "ARTIST": "Artist"})
    head = tagged[: tagged.index(b"OggS", tagged.index(b"OpusTags"))]  # OpusHead and OpusTags pages
    share = _Share(head, 3 * 1024 * 1024, fill=opus_audio_page(2, 48000))
    info, _ = _remote(share, "/a.opus")
    assert (info.title, info.artist) == ("Big Opus", "Artist")
    assert share.served <= music.TAGS_BUDGET + music.COVER_BUDGET


def test_a_file_that_cannot_be_read_now_is_a_read_failure_not_a_file_without_tags(tmp_path):
    with pytest.raises(music.ReadFailed):
        read_local(tmp_path / "gone.mp3")  # also a file another program holds without sharing

    def down(request: httpx.Request) -> httpx.Response:
        raise httpx.ConnectError("the share is down")

    for handler in (down, lambda request: httpx.Response(503)):
        with httpx.Client(transport=httpx.MockTransport(handler)) as client, pytest.raises(music.ReadFailed):
            read_remote(client, "http://nas/m", "/a.mp3", 100_000)


def _io_error(*_):
    raise OSError(5, "Input/output error")


class _Disk:
    """A local file whose handle fails after it was opened, as a disk or a network drive can."""

    def __init__(self, path, **failing) -> None:
        self.name, self._path, self._failing = path.name, path, failing

    def open(self, mode: str):
        return _Handle(self._path.open(mode), self._failing)


class _Handle:
    def __init__(self, file, failing) -> None:
        self._file, self._failing = file, failing

    def __enter__(self):
        return self

    def __exit__(self, *_) -> None:
        self._file.close()

    def __getattr__(self, name):
        return self._failing.get(name) or getattr(self._file, name)


@pytest.mark.parametrize(
    "failing",
    [{"fileno": lambda: -1}, {"seek": _io_error}, {"tell": _io_error}],
    ids=["size", "seek", "tell"],
)
def test_a_local_file_failing_after_its_opening_cannot_be_read_now(tmp_path, failing):
    path = tmp_path / "a.flac"
    path.write_bytes(flac({"TITLE": "Kept"}))
    with pytest.raises(music.ReadFailed):
        read_local(_Disk(path, **failing))


def test_a_seek_before_the_start_of_a_local_file_is_the_start_not_a_read_failure(tmp_path):
    path = tmp_path / "a.flac"
    path.write_bytes(flac({"TITLE": "Kept"}))
    with path.open("rb") as handle:
        local = music._LocalFile(handle)
        assert (local.seek(-10), local.seek(-10, io.SEEK_CUR), local.seek(-(10**6), io.SEEK_END)) == (0, 0, 0)


@pytest.mark.parametrize(
    "content_range",
    [lambda start, length: _content_range(start + length, length, 100_000), lambda start, length: None],
    ids=["another range", "no Content-Range"],
)
def test_a_206_that_is_not_the_block_asked_for_cannot_be_read_now(content_range):
    def handler(request: httpx.Request) -> httpx.Response:
        start, end = (int(x) for x in request.headers["range"].removeprefix("bytes=").split("-"))
        value = content_range(start, end - start + 1)
        return httpx.Response(206, content=bytes(end - start + 1), headers={"Content-Range": value} if value else {})

    with httpx.Client(transport=httpx.MockTransport(handler)) as client, pytest.raises(music.ReadFailed):
        read_remote(client, "http://nas/m", "/a.mp3", 100_000)
