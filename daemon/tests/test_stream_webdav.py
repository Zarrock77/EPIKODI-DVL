import os

from authed import authed, webdav

from mediad.api.app import create_app

SIZE = 3 * 1024 * 1024 + 17  # a few MB, not a round number
BLOB = os.urandom(SIZE)


def stream(webdav_url, tmp_path):
    """A client streaming BLOB through the real route from a real WebDAV server (no mock transport)."""
    (tmp_path / "My Media" / "blob.bin").write_bytes(BLOB)
    client = authed(create_app("local-token-for-tests"))
    sid = client.post("/sources", json=webdav(webdav_url)).json()["id"]
    return lambda **headers: client.get(f"/sources/{sid}/stream", params={"path": "/blob.bin"}, headers=headers)


def test_the_whole_file_is_streamed_byte_for_byte(webdav_url, tmp_path):
    response = stream(webdav_url, tmp_path)()
    assert response.status_code == 200
    assert response.headers["accept-ranges"] == "bytes"
    assert response.headers["content-length"] == str(SIZE)
    assert response.content == BLOB


def test_a_range_is_served_as_the_exact_slice(webdav_url, tmp_path):
    response = stream(webdav_url, tmp_path)(range="bytes=1000-1999999")
    assert response.status_code == 206
    assert response.headers["content-range"] == f"bytes 1000-1999999/{SIZE}"
    assert response.headers["content-length"] == "1999000"
    assert response.content == BLOB[1000:2000000]


def test_open_and_last_bytes_ranges(webdav_url, tmp_path):
    get = stream(webdav_url, tmp_path)
    tail = get(range=f"bytes={SIZE - 100}-")
    assert tail.status_code == 206
    assert tail.headers["content-range"] == f"bytes {SIZE - 100}-{SIZE - 1}/{SIZE}"
    assert tail.content == BLOB[-100:]
    last = get(range="bytes=-100")
    assert last.status_code == 206
    assert last.headers["content-range"] == f"bytes {SIZE - 100}-{SIZE - 1}/{SIZE}"
    assert last.content == BLOB[-100:]


def test_a_range_past_the_end_is_refused(webdav_url, tmp_path):
    assert stream(webdav_url, tmp_path)(range=f"bytes={SIZE}-{SIZE + 10}").status_code == 416
