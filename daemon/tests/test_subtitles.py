import pytest
from authed import LOCAL, authed

from mediad.api.app import create_app
from mediad.db import open_database
from mediad.library.index import apply_scan
from mediad.library.subtitles import (
    MAX_SUBTITLE_BYTES,
    Description,
    apply_subtitles,
    describe,
    is_subtitle,
    owner,
)
from mediad.library.webdav import Entry

TOS = "/Films/Tears of Steel (2012)/Tears of Steel (2012).mkv"


@pytest.mark.parametrize(
    ("name", "expected"),
    [
        ("Tears of Steel (2012).srt", Description(None, False, False, "srt")),
        ("Tears of Steel (2012).en.srt", Description("en", False, False, "srt")),
        ("Tears of Steel (2012).fre.vtt", Description("fre", False, False, "vtt")),
        ("Tears of Steel (2012).fr.forced.srt", Description("fr", True, False, "srt")),
        ("Tears of Steel (2012).forced.srt", Description(None, True, False, "srt")),
        ("Tears of Steel (2012).en.sdh.ass", Description("en", False, True, "ass")),
        ("Tears of Steel (2012).cc.srt", Description(None, False, True, "srt")),  # a flag, not a language
        ("Tears of Steel (2012).hi.srt", Description("hi", False, False, "srt")),  # Hindi, not "hearing impaired"
        ("TEARS OF STEEL (2012).EN.SRT", Description("en", False, False, "srt")),  # letter case aside
        ("Tears of Steel (2012).director.en.srt", Description("en", False, False, "srt")),  # other parts ignored
    ],
)
def test_the_name_gives_the_language_and_the_flags(name, expected):
    path = f"/Films/Tears of Steel (2012)/{name}"
    assert owner(path, [TOS]) == TOS
    assert describe(path, TOS) == expected


def test_only_subtitle_extensions_count():
    assert is_subtitle("/a.en.srt") and is_subtitle("/a.VTT") and is_subtitle("/a.ass")
    assert not is_subtitle("/a.mkv") and not is_subtitle("/a.sub") and not is_subtitle("/srt")


@pytest.mark.parametrize(
    "path",
    [
        "/Films/Tears of Steel (2012)/Other film.en.srt",  # another name
        "/Films/Tears of Steel (2012)/Tears of Steel (2012) extras.srt",  # the name goes on without a dot
        "/Films/Tears of Steel (2012).en.srt",  # the right name, in another folder
    ],
)
def test_a_subtitle_file_without_its_video_belongs_to_none(path):
    assert owner(path, [TOS]) is None


def test_the_longest_video_name_wins():
    videos = ["/Show.mkv", "/Show.Extended.mkv"]
    assert owner("/Show.Extended.en.srt", videos) == "/Show.Extended.mkv"
    assert owner("/Show.en.srt", videos) == "/Show.mkv"


def _db():
    db = open_database(None)
    db.execute("INSERT INTO source (kind, url, name, content) VALUES ('webdav', 'http://nas/m', 'NAS', 'mixed')")
    return db


def _file(path, fingerprint=None):
    return Entry(path=path, is_dir=False, size=1, mtime="t1", fingerprint=fingerprint)


def _links(db):
    return dict(db.execute("SELECT s.path, m.path FROM subtitle s JOIN media m ON m.id = s.media_id"))


def test_files_are_linked_to_their_video_and_keep_their_id():
    db = _db()
    apply_scan(db, "1", [_file("/a.mkv"), _file("/b.mkv")])
    assert apply_subtitles(db, "1", ["/a.en.srt", "/a.fr.srt", "/orphan.srt"]) == 2
    assert _links(db) == {"/a.en.srt": "/a.mkv", "/a.fr.srt": "/a.mkv"}
    ids = dict(db.execute("SELECT path, id FROM subtitle"))
    assert apply_subtitles(db, "1", ["/a.en.srt", "/a.fr.srt", "/b.srt"]) == 3
    assert dict(db.execute("SELECT path, id FROM subtitle WHERE path != '/b.srt'")) == ids


def test_a_deleted_subtitle_file_or_video_loses_its_link():
    db = _db()
    apply_scan(db, "1", [_file("/a.mkv"), _file("/b.mkv")])
    apply_subtitles(db, "1", ["/a.en.srt", "/b.en.srt"])
    apply_subtitles(db, "1", ["/b.en.srt"])
    assert _links(db) == {"/b.en.srt": "/b.mkv"}
    apply_scan(db, "1", [_file("/a.mkv")])  # b.mkv is missing now
    apply_subtitles(db, "1", ["/b.en.srt"])
    assert _links(db) == {}


def test_a_renamed_video_keeps_its_subtitles_only_when_they_are_renamed_too():
    db = _db()
    apply_scan(db, "1", [_file("/a.mkv", fingerprint="f")])
    apply_subtitles(db, "1", ["/a.en.srt"])
    apply_scan(db, "1", [_file("/c.mkv", fingerprint="f")])  # the same media row, renamed
    apply_subtitles(db, "1", ["/a.en.srt"])
    assert _links(db) == {}  # a.en.srt no longer fits c.mkv
    apply_subtitles(db, "1", ["/c.en.srt"])
    assert _links(db) == {"/c.en.srt": "/c.mkv"}


def test_an_audio_file_never_owns_a_subtitle_file():
    db = _db()
    apply_scan(db, "1", [_file("/Song.mp3"), _file("/Film.mkv")])
    assert apply_subtitles(db, "1", ["/Song.srt", "/Song.en.srt", "/Film.srt"]) == 1
    assert _links(db) == {"/Film.srt": "/Film.mkv"}


def test_an_incomplete_walk_keeps_the_links_of_the_folders_it_did_not_read():
    db = _db()
    apply_scan(db, "1", [_file("/a.mkv"), _file("/private/b.mkv")])
    apply_subtitles(db, "1", ["/a.en.srt", "/private/b.en.srt"])
    apply_scan(db, "1", [_file("/a.mkv")], complete=False)
    assert apply_subtitles(db, "1", [], folders={"/"}) == 0
    assert _links(db) == {"/private/b.en.srt": "/private/b.mkv"}  # /private was not read


@pytest.fixture
def library(tmp_path):
    """Tears of Steel with an English and a French file, and a subtitle file whose video is gone."""
    folder = tmp_path / "Vidéos" / "Films" / "Tears of Steel (2012)"
    folder.mkdir(parents=True)
    (folder / "Tears of Steel (2012).mkv").write_bytes(b"v" * 10)
    (folder / "Tears of Steel (2012).fr.srt").write_text("1\n00:00:01,000 --> 00:00:02,000\nBonjour\n")
    (folder / "Tears of Steel (2012).en.srt").write_text("1\n00:00:01,000 --> 00:00:02,000\nHello\n")
    (folder / "Old cut.en.srt").write_text("")
    return tmp_path / "Vidéos"


def _index(library):
    client = authed(create_app(LOCAL))
    body = {"kind": "local", "url": str(library), "name": "Vidéos", "content": "movies"}
    client.post("/sources", json=body)  # indexed before the call returns
    (media,) = client.get("/media").json()["items"]  # the subtitle files are not media
    return client, media["media_id"]


def test_the_api_lists_the_subtitle_files_of_a_video_and_streams_them(library):
    client, media_id = _index(library)
    subtitles = client.get(f"/media/{media_id}/subtitles").json()
    assert [(s["language"], s["file_name"], s["forced"], s["hearing_impaired"], s["format"]) for s in subtitles] == [
        ("en", "Tears of Steel (2012).en.srt", False, False, "srt"),
        ("fr", "Tears of Steel (2012).fr.srt", False, False, "srt"),
    ]
    assert subtitles[0]["url"] == (
        "/sources/1/stream?path=/Films/Tears%20of%20Steel%20%282012%29/Tears%20of%20Steel%20%282012%29.en.srt"
    )
    assert "Hello" in client.get(subtitles[0]["url"]).text


def test_a_subtitle_file_added_later_is_listed_after_the_next_index(library):
    client, media_id = _index(library)
    (library / "Films" / "Tears of Steel (2012)" / "Tears of Steel (2012).de.srt").write_text("")
    client.post("/sources/1/index")
    languages = [s["language"] for s in client.get(f"/media/{media_id}/subtitles").json()]
    assert languages == ["de", "en", "fr"]


def test_a_file_too_large_for_a_subtitle_is_not_listed(library):
    folder = library / "Films" / "Tears of Steel (2012)"
    with (folder / "Tears of Steel (2012).de.srt").open("wb") as largest:
        largest.truncate(MAX_SUBTITLE_BYTES)
    with (folder / "Tears of Steel (2012).es.srt").open("wb") as too_large:
        too_large.truncate(MAX_SUBTITLE_BYTES + 1)
    client, media_id = _index(library)
    assert [s["language"] for s in client.get(f"/media/{media_id}/subtitles").json()] == ["de", "en", "fr"]

    with (folder / "Tears of Steel (2012).en.srt").open("wb") as grown:  # linked, then too large
        grown.truncate(MAX_SUBTITLE_BYTES + 1)
    client.post("/sources/1/index")
    assert [s["language"] for s in client.get(f"/media/{media_id}/subtitles").json()] == ["de", "fr"]


def test_an_unknown_or_missing_video_is_404(library):
    client, media_id = _index(library)
    assert client.get("/media/999/subtitles").json()["code"] == "not_found"
    (library / "Films" / "Tears of Steel (2012)" / "Tears of Steel (2012).mkv").unlink()
    client.post("/sources/1/index")
    assert client.get(f"/media/{media_id}/subtitles").status_code == 404


def test_the_list_needs_a_token(library):
    client, media_id = _index(library)
    assert client.get(f"/media/{media_id}/subtitles", headers={"Authorization": ""}).status_code == 401
