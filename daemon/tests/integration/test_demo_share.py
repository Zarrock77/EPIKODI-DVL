"""Network source tests against the demo share of compose.yaml, run by the CI job "Daemon against the demo share".

Skipped unless MEDIAD_TEST_SHARE_URL points to the share; the login is in MEDIAD_TEST_SHARE_USER and
MEDIAD_TEST_SHARE_PASSWORD. What the share holds is read from the share itself; the titles to recognise come
from the demo manifest, for its files found on the share.
"""

import os
import tomllib
from pathlib import Path

import httpx
import pytest
from authed import authed, webdav
from test_recognize import _same_title

from mediad.api.app import create_app
from mediad.library.recognize import is_video
from mediad.library.webdav import walk

URL = os.environ.get("MEDIAD_TEST_SHARE_URL", "")
LOGIN = (os.environ.get("MEDIAD_TEST_SHARE_USER", ""), os.environ.get("MEDIAD_TEST_SHARE_PASSWORD", ""))
MANIFEST = Path(__file__).resolve().parents[2] / "scripts" / "demo_library.toml"

pytestmark = [
    pytest.mark.integration,
    pytest.mark.skipif(not URL, reason="MEDIAD_TEST_SHARE_URL is not set: start the demo share (compose.yaml)"),
]


@pytest.fixture(scope="module")
def share_files() -> dict[str, int]:
    """Path and size of every video of the share, read directly with the login, not through the daemon."""
    with httpx.Client(auth=LOGIN) as dav:
        files = {e.path: e.size for e in walk(dav, URL) if not e.is_dir and is_video(e.path)}
    assert files, "the share holds no video: install the demo library first"
    return files


def added(username: str = LOGIN[0], password: str = LOGIN[1], url: str = URL) -> tuple:
    """A client, and the id and finished index of the share added as a source with this login."""
    client = authed(create_app("local-token-for-tests"))
    response = client.post("/sources", json=webdav(url, username=username, password=password))
    assert response.status_code == 201, response.text
    sid = response.json()["id"]
    return client, sid, client.get(f"/sources/{sid}/index").json()


def check(url: str, password: str) -> httpx.Response:
    client = authed(create_app("local-token-for-tests"))
    return client.post("/sources/check", json=webdav(url, username=LOGIN[0], password=password))


def test_the_connection_check_passes_with_the_login():
    assert check(URL, LOGIN[1]).status_code == 204


@pytest.mark.parametrize(
    ("url", "password", "code"),
    [(URL, LOGIN[1] + "-wrong", "share_login_refused"), (URL + "/no-such-folder", LOGIN[1], "not_a_share")],
    ids=["wrong password", "wrong path"],
)
def test_the_connection_check_fails(url, password, code):
    response = check(url, password)
    assert response.status_code == 502
    assert response.json()["code"] == code


def test_a_share_refused_at_its_check_is_not_saved():
    client = authed(create_app("local-token-for-tests"))
    response = client.post("/sources", json=webdav(URL, username=LOGIN[0], password=LOGIN[1] + "-wrong"))
    assert response.status_code == 502
    assert response.json()["code"] == "share_login_refused"
    assert client.get("/sources").json() == []


def test_the_index_finds_every_video_of_the_share(share_files):
    client, _, progress = added()
    assert progress["state"] == "done", progress["error"]
    assert progress["found"] == progress["added"] == len(share_files)
    media = client.get("/media", params={"limit": 200}).json()
    assert {m["path"] for m in media["items"]} == set(share_files)


def test_the_files_of_the_demo_manifest_are_recognised(share_files):
    videos = tomllib.loads(MANIFEST.read_text(encoding="utf-8"))["video"]
    expected = [v for v in videos if f"/{v['install']}" in share_files]
    assert expected, "no file of the demo manifest is on the share"
    client, _, _ = added()
    movies = [(m["title"], m["year"]) for m in client.get("/movies", params={"limit": 200}).json()["items"]]
    episodes = []
    for series in client.get("/series", params={"limit": 200}).json()["items"]:
        for season in client.get(f"/series/{series['id']}").json()["seasons"]:
            page = client.get(f"/seasons/{season['id']}/episodes", params={"limit": 200}).json()
            episodes += [(series["title"], season["number"], e["number"]) for e in page["items"]]
    to_review = {m["path"] for m in client.get("/media", params={"to_review": True, "limit": 200}).json()["items"]}
    for video in expected:  # compared as test_recognize.py compares them (docs/demo-library/hard-names.md)
        want = video["expect"]
        if want["kind"] == "movie":
            found = any(_same_title(t, want["title"]) and y == want.get("year") for t, y in movies)
        elif want["kind"] == "episode":
            number = (want["season"], want["episode"])
            found = any(_same_title(s, want["series"]) and (n, e) == number for s, n, e in episodes)
        else:
            found = f"/{video['install']}" in to_review
        assert found, video["install"]


def test_a_second_index_changes_nothing(share_files):
    client, sid, _ = added()
    assert client.post(f"/sources/{sid}/index").status_code == 202
    again = client.get(f"/sources/{sid}/index").json()
    assert again["state"] == "done", again["error"]
    assert again["found"] == len(share_files)
    assert (again["added"], again["modified"], again["deleted"], again["renamed"]) == (0, 0, 0, 0)


def test_a_range_of_a_file_of_the_share_is_streamed(share_files):
    path, size = next((p, s) for p, s in sorted(share_files.items()) if s and s >= 1024)
    with httpx.Client(auth=LOGIN) as dav:
        first = dav.get(URL + path, headers={"Range": "bytes=0-1023"}).content
    client, sid, _ = added()
    response = client.get(f"/sources/{sid}/stream", params={"path": path}, headers={"Range": "bytes=0-1023"})
    assert response.status_code == 206
    assert response.headers["content-range"] == f"bytes 0-1023/{size}"
    assert response.content == first


def test_a_stopped_share_is_unreachable(share_files, unpluggable_share):
    url, unplug = unpluggable_share
    path = next(iter(share_files))
    client, sid, progress = added(url=url)
    assert progress["state"] == "done", progress["error"]
    unplug()
    response = client.get(f"/sources/{sid}/stream", params={"path": path}, headers={"Range": "bytes=0-1023"})
    assert response.status_code == 502
    assert response.json()["code"] == "source_unreachable"
