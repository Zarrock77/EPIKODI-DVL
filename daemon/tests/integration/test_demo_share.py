"""Smoke tests against the demo share of compose.yaml, run by the CI job "Daemon against the demo share".

Skipped unless MEDIAD_TEST_SHARE_URL points to the share; the login is in MEDIAD_TEST_SHARE_USER and
MEDIAD_TEST_SHARE_PASSWORD. The full set of network source tests is #365.
"""

import os

import httpx
import pytest
from authed import authed, webdav

from mediad.api.app import create_app
from mediad.library.webdav import walk

URL = os.environ.get("MEDIAD_TEST_SHARE_URL", "")
LOGIN = (os.environ.get("MEDIAD_TEST_SHARE_USER", ""), os.environ.get("MEDIAD_TEST_SHARE_PASSWORD", ""))

pytestmark = [
    pytest.mark.integration,
    pytest.mark.skipif(not URL, reason="MEDIAD_TEST_SHARE_URL is not set: start the demo share (compose.yaml)"),
]


def index(username: str, password: str) -> tuple:
    """A client, and the id and finished index of the share added as a source with this login."""
    client = authed(create_app("local-token-for-tests"))
    added = client.post("/sources", json=webdav(URL, username=username, password=password))
    assert added.status_code == 201, added.text
    sid = added.json()["id"]
    return client, sid, client.get(f"/sources/{sid}/index").json()


def test_the_share_is_indexed_with_its_login():
    _, _, progress = index(*LOGIN)
    assert progress["state"] == "done", progress["error"]
    assert progress["found"] > 0


def test_a_wrong_password_is_refused():
    client = authed(create_app("local-token-for-tests"))
    added = client.post("/sources", json=webdav(URL, username=LOGIN[0], password=LOGIN[1] + "-wrong"))
    # Two answers are right while #428 (connection check when a source is added) is not in dev: the
    # source is refused at once, or it is saved and its index fails on the 401.
    # shortcut: keep only the first branch once #428 is merged.
    if added.status_code == 502:
        assert added.json()["code"] == "share_login_refused"
        return
    assert added.status_code == 201, added.text
    progress = client.get(f"/sources/{added.json()['id']}/index").json()
    assert progress["state"] == "failed"
    assert "401" in progress["error"]


def test_a_range_of_a_file_of_the_share_is_streamed():
    with httpx.Client(auth=LOGIN) as dav:
        entry = next(e for e in walk(dav, URL) if e.size and e.size >= 4)
        first = dav.get(URL + entry.path, headers={"Range": "bytes=0-3"}).content
    client, sid, _ = index(*LOGIN)
    response = client.get(f"/sources/{sid}/stream", params={"path": entry.path}, headers={"Range": "bytes=0-3"})
    assert response.status_code == 206
    assert response.headers["content-range"] == f"bytes 0-3/{entry.size}"
    assert response.content == first
