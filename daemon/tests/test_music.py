"""Reading audio tags and covers, locally and over WebDAV, and the folder tree fallback (#372, #373).

Every sample file is written by `audio_samples` in the test: no media file is committed.
"""

import httpx
import pytest
from audio_samples import JPEG, MP3_FRAME, PNG, broken_mp3, flac, m4a, mp3, opus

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
            return httpx.Response(200, content=b"")
        start, end = (int(x) for x in wanted.removeprefix("bytes=").split("-"))
        body = self.byte(start, min(end, self.size - 1))
        self.served += len(body)
        return httpx.Response(206, content=body)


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
