import httpx
import pytest
from dav_mock import share_with_folder_loop, share_with_forbidden_folder, share_with_special_folder_names

from mediad.library.webdav import Entry, WebDavError, fingerprint, list_dir, walk


def test_list_dir_marks_directories_and_skips_itself(webdav_url):
    with httpx.Client() as client:
        entries = {e.path: e for e in list_dir(client, webdav_url)}
    # Directories keep the trailing slash the server gave: some servers redirect without it.
    assert entries["/Films/"].is_dir
    assert entries["/Series/"].is_dir
    assert not entries["/Café 1x03.mkv"].is_dir
    assert entries["/Café 1x03.mkv"].size == 1
    assert "/" not in entries


def test_walk_returns_every_file_recursively_on_a_share_with_a_space(webdav_url):
    assert "%20" in webdav_url  # the share path is "My Media"
    with httpx.Client() as client:
        paths = sorted(e.path for e in walk(client, webdav_url))
    assert paths == [
        "/Café 1x03.mkv",
        "/Films/Big.Buck.Bunny.2008.1080p.mkv",
        "/Films/notes.txt",
        "/Series/Some Show/some.show.S01E02.mp4",
    ]


def test_unreachable_server_raises_a_clear_error():
    with httpx.Client(timeout=1.0) as client, pytest.raises(WebDavError, match="cannot reach"):
        list_dir(client, "http://127.0.0.1:9/media")


def test_non_webdav_answer_is_rejected():
    client = httpx.Client(transport=httpx.MockTransport(lambda r: httpx.Response(404)))
    with pytest.raises(WebDavError, match="404"):
        list_dir(client, "http://nas.invalid/media")


def test_forbidden_sub_folder_is_skipped_and_reported():
    errors = []
    with httpx.Client(transport=share_with_forbidden_folder()) as client:
        files = [e.path for e in walk(client, "http://nas/m", errors=errors)]
    assert files == ["/a.2008.mkv"]
    assert len(errors) == 1
    assert "403" in errors[0]


def test_forbidden_sub_folder_raises_when_errors_are_not_collected():
    with httpx.Client(transport=share_with_forbidden_folder()) as client, pytest.raises(WebDavError, match="403"):
        list(walk(client, "http://nas/m"))


def test_folder_names_with_url_special_characters_are_listed_once():
    errors = []
    with httpx.Client(transport=share_with_special_folder_names()) as client:
        files = sorted(e.path for e in walk(client, "http://nas/m", errors=errors))
    assert errors == []
    assert files == ["/100%41/a.2008.mkv", "/Film #1/a.2008.mkv", "/Q?/a.2008.mkv"]


def test_folder_loop_stops_at_the_depth_limit_and_is_reported():
    errors = []
    with httpx.Client(transport=share_with_folder_loop()) as client:
        assert list(walk(client, "http://nas/m", errors=errors)) == []
    assert len(errors) == 1
    assert "deep" in errors[0]


def test_fingerprint_follows_the_content_and_reads_only_the_ends(webdav_url, tmp_path):
    big = tmp_path / "My Media" / "big.mkv"
    big.write_bytes(b"a" * 100_000 + b"m" * 100_000 + b"z" * 100_000)
    with httpx.Client() as client:

        def print_of(path):
            return fingerprint(client, webdav_url, next(e for e in list_dir(client, webdav_url) if e.path == path))

        first = print_of("/big.mkv")
        assert first and first == print_of("/big.mkv")
        big.write_bytes(b"a" * 100_000 + b"M" * 100_000 + b"z" * 100_000)  # the middle is not read
        assert print_of("/big.mkv") == first
        big.write_bytes(b"a" * 100_000 + b"m" * 100_000 + b"Z" * 100_000)
        assert print_of("/big.mkv") != first
        small = print_of("/Café 1x03.mkv")
        assert small and small != first
        (tmp_path / "My Media" / "empty.mkv").write_bytes(b"")
        assert print_of("/empty.mkv") is None


def test_fingerprint_is_none_when_the_server_ignores_ranges():
    transport = httpx.MockTransport(lambda request: httpx.Response(200, content=b"x" * 10))
    with httpx.Client(transport=transport) as client:
        assert fingerprint(client, "http://nas/m", Entry(path="/a.mkv", is_dir=False, size=10)) is None
