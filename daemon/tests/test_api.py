from authed import LOCAL, authed, webdav

from mediad.api.app import create_app


def _add_source(client, url):
    return client.post("/sources", json=webdav(url, username="u", password="secret")).json()["id"]


def test_health():
    assert authed(create_app(LOCAL)).get("/health").json() == {"status": "ok"}


def test_passwords_are_never_returned(webdav_url):
    client = authed(create_app(LOCAL))
    _add_source(client, webdav_url)
    assert "secret" not in client.get("/sources").text


def test_a_login_inside_the_url_is_refused_and_never_stored():
    client = authed(create_app(LOCAL))
    response = client.post("/sources", json=webdav("http://me:secret@nas/webdav"))
    assert response.status_code == 422
    assert client.get("/sources").json() == []


def test_only_http_urls_are_accepted():
    client = authed(create_app(LOCAL))
    for url in ("ftp://nas/media", "file:///etc/passwd", "nas/media"):
        assert client.post("/sources", json=webdav(url)).status_code == 422
