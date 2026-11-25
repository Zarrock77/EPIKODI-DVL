import httpx
import pytest
from authed import authed, bearer, webdav
from fastapi.testclient import TestClient

from mediad.api.app import create_app

FILE = b"0123456789" * 10  # 100 bytes
SOURCE = {"url": "http://nas/m", "username": "kodi", "password": "s3cret-pass"}


class Body(httpx.AsyncByteStream):
    """An upstream body that records that it was closed, and can fail half way."""

    def __init__(self, chunks, fail=False):
        self.chunks, self.fail, self.closed = chunks, fail, False

    async def __aiter__(self):
        for chunk in self.chunks:
            yield chunk
        if self.fail:
            raise httpx.ReadError("share went away")

    async def aclose(self):
        self.closed = True


def reply(status, headers, content):
    """Like a real transport, the body is a stream that has not been read yet."""
    return httpx.Response(status, headers={**headers, "Content-Length": str(len(content))}, stream=Body([content]))


def share(seen, status=200):
    """A share serving FILE with Range support; `seen` collects the requests it received."""

    def handler(request):
        seen.append(request)
        if status != 200:
            return httpx.Response(status)
        headers = {"Content-Type": "video/x-matroska", "Accept-Ranges": "bytes"}
        if "range" in request.headers:
            start, end = request.headers["range"].removeprefix("bytes=").split("-")
            start, end = int(start), int(end or len(FILE) - 1)
            headers["Content-Range"] = f"bytes {start}-{end}/{len(FILE)}"
            return reply(206, headers, FILE[start : end + 1])
        return reply(200, headers, FILE)

    return httpx.MockTransport(handler)


def client_for(transport):
    """A client and a source on `transport`; the index started by POST /sources sees an empty share."""

    def streams_only(request):
        if request.method == "PROPFIND":
            return httpx.Response(207, content=b'<d:multistatus xmlns:d="DAV:"/>')
        return transport.handler(request)

    client = authed(create_app("local-token-for-tests", webdav_transport=httpx.MockTransport(streams_only)))
    return client, client.post("/sources", json=webdav(**SOURCE)).json()["id"]


def test_the_whole_file_is_streamed_with_the_share_credentials():
    seen = []
    client, sid = client_for(share(seen))
    response = client.get(f"/sources/{sid}/stream", params={"path": "/Films/Big Buck.mkv"})
    assert response.status_code == 200
    assert response.content == FILE
    assert response.headers["content-length"] == "100"
    assert response.headers["content-type"] == "video/x-matroska"
    assert response.headers["accept-ranges"] == "bytes"
    assert str(seen[0].url) == "http://nas/m/Films/Big%20Buck.mkv"
    assert seen[0].headers["authorization"].startswith("Basic ")
    assert seen[0].headers["accept-encoding"] == "identity"


def test_a_range_is_forwarded_and_answered_with_a_206():
    seen = []
    client, sid = client_for(share(seen))
    response = client.get(f"/sources/{sid}/stream", params={"path": "/a.mkv"}, headers={"Range": "bytes=10-19"})
    assert response.status_code == 206
    assert response.content == FILE[10:20]
    assert response.headers["content-range"] == "bytes 10-19/100"
    assert response.headers["content-length"] == "10"
    assert seen[0].headers["range"] == "bytes=10-19"


def test_a_range_that_is_not_a_single_range_is_not_forwarded():
    seen = []
    client, sid = client_for(share(seen))
    for wanted in ("bytes=0-1,5-6", "items=1-2", "bytes=0-1 x"):
        response = client.get(f"/sources/{sid}/stream", params={"path": "/a.mkv"}, headers={"Range": wanted})
        assert response.status_code == 200
    assert all("range" not in request.headers for request in seen)


def test_an_unknown_source_is_a_404_and_a_missing_token_a_401():
    client, sid = client_for(share([]))
    assert client.get("/sources/nope/stream", params={"path": "/a.mkv"}).status_code == 404
    assert TestClient(client.app).get(f"/sources/{sid}/stream", params={"path": "/a.mkv"}).status_code == 401


def test_a_device_token_may_stream():
    client, sid = client_for(share([]))
    code = client.post("/pairing").json()["code"]
    token = client.post("/pair", json={"code": code, "device_name": "Phone"}).json()["token"]
    response = client.get(f"/sources/{sid}/stream", params={"path": "/a.mkv"}, headers=bearer(token))
    assert response.status_code == 200


@pytest.mark.parametrize(
    "path",
    [
        "",
        "a.mkv",  # not relative to the root
        "../a.mkv",
        "/../a.mkv",
        "/Films/../../a.mkv",
        "/./a.mkv",
        "/%2e%2e/a.mkv",  # encoded once more on top of the query encoding
        "/%2E%2e%2fa.mkv",
        "/Films/%2e%2e/a.mkv",
        "http://evil.example/a.mkv",
        "/x/http://evil.example/a.mkv",
        "\\\\evil\\a.mkv",
        "/Films\\a.mkv",
        "/a.mkv\x00.txt",
        "/a.mkv\r\nX-Evil: 1",
    ],
)
def test_a_path_that_is_not_a_clean_relative_path_is_a_400_and_never_reaches_the_share(path):
    seen = []
    client, sid = client_for(share(seen))
    assert client.get(f"/sources/{sid}/stream", params={"path": path}).status_code == 400
    assert seen == []


@pytest.mark.parametrize("path", ["//evil.example/a.mkv", "/@evil.example/a.mkv", "/a.mkv?x=1#y", "/100%25.mkv"])
def test_the_request_always_goes_to_the_registered_source(path):
    seen = []
    client, sid = client_for(share(seen))
    assert client.get(f"/sources/{sid}/stream", params={"path": path}).status_code == 200
    assert seen[0].url.host == "nas"
    assert seen[0].url.port is None
    assert seen[0].url.path.startswith("/m/")
    assert seen[0].url.query == b""  # a "?" in a file name stays in the path


def test_a_redirect_from_the_share_is_not_followed():
    seen = []

    def handler(request):
        seen.append(request)
        return httpx.Response(302, headers={"Location": "http://169.254.169.254/latest"})

    client, sid = client_for(httpx.MockTransport(handler))
    assert client.get(f"/sources/{sid}/stream", params={"path": "/a.mkv"}).status_code == 502
    assert len(seen) == 1


def test_an_unreachable_share_or_a_share_error_is_a_502_without_any_secret(caplog):
    caplog.set_level("INFO", logger="mediad")

    def down(request):
        raise httpx.ConnectError("refused for kodi:s3cret-pass at /Secret/Film.mkv")

    client, sid = client_for(httpx.MockTransport(down))
    assert client.get(f"/sources/{sid}/stream", params={"path": "/Secret/Film.mkv"}).status_code == 502
    client, sid = client_for(share([], status=500))
    assert client.get(f"/sources/{sid}/stream", params={"path": "/Secret/Film.mkv"}).status_code == 502
    assert "stream" in caplog.text
    for secret in ("s3cret-pass", "Secret", "Film.mkv", "local-token-for-tests"):
        assert secret not in caplog.text


def test_a_missing_file_and_an_unsatisfiable_range_are_passed_on():
    client, sid = client_for(share([], status=404))
    assert client.get(f"/sources/{sid}/stream", params={"path": "/a.mkv"}).status_code == 404
    client, sid = client_for(share([], status=416))
    assert client.get(f"/sources/{sid}/stream", params={"path": "/a.mkv"}).status_code == 416


def test_the_upstream_response_is_closed_after_the_body_and_when_the_share_fails_half_way():
    bodies = []

    def serving(fail):
        def handler(request):
            body = Body([b"abc", b"def"], fail=fail)
            bodies.append(body)
            return httpx.Response(200, headers={"Content-Length": "6"}, stream=body)

        return httpx.MockTransport(handler)

    client, sid = client_for(serving(fail=False))
    assert client.get(f"/sources/{sid}/stream", params={"path": "/a.mkv"}).content == b"abcdef"
    assert bodies[0].closed

    client, sid = client_for(serving(fail=True))
    with pytest.raises(httpx.ReadError):  # the response is cut: the test client re-raises the share's error
        client.get(f"/sources/{sid}/stream", params={"path": "/a.mkv"})
    assert bodies[1].closed


def test_a_real_webdav_server_answers_a_range(webdav_url):
    client = authed(create_app("local-token-for-tests"))
    sid = client.post("/sources", json=webdav(webdav_url)).json()["id"]
    params = {"path": "/Series/Some Show/some.show.S01E02.mp4"}
    response = client.get(f"/sources/{sid}/stream", params=params, headers={"Range": "bytes=5-9"})
    assert response.status_code == 206
    assert response.content == b"yyyyy"
    assert response.headers["content-range"] == "bytes 5-9/20"
