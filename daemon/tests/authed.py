from fastapi.testclient import TestClient

LOCAL = "local-token-for-tests"
LOCAL_HEADERS = {"Authorization": f"Bearer {LOCAL}"}


def bearer(token: str) -> dict:
    return {"Authorization": f"Bearer {token}"}


def authed(app) -> TestClient:
    """A client that sends the local token on HTTP calls. WebSocket calls pass LOCAL_HEADERS themselves."""
    return TestClient(app, headers=LOCAL_HEADERS)


def webdav(url: str, **login: str) -> dict:
    """The body of POST /sources for a WebDAV share."""
    return {"kind": "webdav", "url": url, "name": "NAS", "content": "mixed", **login}
