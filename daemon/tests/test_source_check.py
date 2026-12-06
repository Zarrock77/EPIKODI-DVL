"""POST /sources/check, and the same check run by POST /sources before a share is saved (#363)."""

import httpx
import pytest
from authed import LOCAL, authed, webdav
from dav_mock import share_with_login

from mediad.api.app import create_app

PASSWORD = "s3cret-pw"


def _client(transport=None):
    return authed(create_app(LOCAL, webdav_transport=transport))


def _raises(exc: Exception) -> httpx.MockTransport:
    def handler(request):
        raise exc

    return httpx.MockTransport(handler)


# Each way a share can fail, and the code the check answers with.
FAILURES = {
    "share_login_refused": share_with_login("u", "right-pw"),
    "forbidden": httpx.MockTransport(lambda request: httpx.Response(403)),
    "source_unreachable": _raises(httpx.ConnectError("[Errno 11001] getaddrinfo failed")),
    "timeout": _raises(httpx.ConnectTimeout("timed out")),
    "tls": _raises(httpx.ConnectError("[SSL: CERTIFICATE_VERIFY_FAILED] self-signed certificate")),
    "not_a_share": httpx.MockTransport(lambda request: httpx.Response(200, text="<html>router login</html>")),
    "invalid_xml": httpx.MockTransport(lambda request: httpx.Response(207, text="<d:multistatus")),
}
CODES = {"forbidden": "share_login_refused", "timeout": "source_unreachable", "tls": "source_unreachable"}
CODES |= {"invalid_xml": "not_a_share"}


def test_a_share_that_answers_with_the_right_login_passes():
    client = _client(share_with_login("u", PASSWORD))
    assert (
        client.post("/sources/check", json=webdav("http://nas/m", username="u", password=PASSWORD)).status_code == 204
    )
    assert client.get("/sources").json() == []  # checking saves nothing


def test_a_real_share_passes_and_a_wrong_path_is_not_a_share(webdav_url):
    client = _client()
    assert client.post("/sources/check", json=webdav(webdav_url)).status_code == 204
    wrong = client.post("/sources/check", json=webdav(webdav_url + "/missing"))
    assert (wrong.status_code, wrong.json()["code"]) == (502, "not_a_share")


def test_a_closed_port_is_unreachable():
    response = _client().post("/sources/check", json=webdav("http://127.0.0.1:9/media"))
    assert (response.status_code, response.json()["code"]) == (502, "source_unreachable")


@pytest.mark.parametrize("case", FAILURES)
def test_each_failure_has_its_code_and_the_share_is_not_saved(case, caplog):
    caplog.set_level("DEBUG")
    client = _client(FAILURES[case])
    body = webdav("http://nas/m", username="u", password=PASSWORD)
    for route in ("/sources/check", "/sources"):
        response = client.post(route, json=body)
        assert (response.status_code, response.json()["code"]) == (502, CODES.get(case, case))
        assert PASSWORD not in response.text
        assert "nas/m" not in response.json()["detail"]  # a fixed sentence: no address, no OS message
    assert client.get("/sources").json() == []
    assert PASSWORD not in caplog.text
    ours = [r.getMessage() for r in caplog.records if r.name == "mediad"]
    assert ours and not any("nas/m" in line for line in ours)  # the outcome is logged, not the NAS address


def test_the_saved_address_has_one_spelling():
    client = _client(share_with_login("u", PASSWORD))
    added = client.post("/sources", json=webdav("  http://nas/m/  ", username="u", password=PASSWORD))
    assert (added.status_code, added.json()["url"]) == (201, "http://nas/m")


@pytest.mark.parametrize("url", ["http://u:pw@nas/m", "ftp://nas/m", "nas/m"])
def test_an_invalid_address_is_refused_before_any_request(url):
    client = _client(_raises(AssertionError("the share must not be contacted")))
    response = client.post("/sources/check", json=webdav(url))
    assert (response.status_code, response.json()["code"]) == (422, "invalid_body")


def test_a_password_without_a_user_name_is_refused_before_any_request():
    client = _client(_raises(AssertionError("the share must not be contacted")))
    for route in ("/sources/check", "/sources"):
        response = client.post(route, json=webdav("http://nas/m", password=PASSWORD))
        assert (response.status_code, response.json()["detail"]) == (422, "a password needs a user name")


def test_a_local_folder_is_checked_too(tmp_path):
    client = _client()
    folder = {"kind": "local", "name": "Films", "content": "movies"}
    assert client.post("/sources/check", json=folder | {"url": str(tmp_path)}).status_code == 204
    assert client.post("/sources/check", json=folder | {"url": str(tmp_path / "gone")}).status_code == 422
