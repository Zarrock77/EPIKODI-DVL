"""Tiny fake WebDAV shares for cases a real server cannot easily produce."""

import httpx


def _multistatus(*items: tuple[str, bool]) -> httpx.Response:
    body = "".join(
        f"<d:response><d:href>{href}</d:href><d:propstat><d:prop>"
        + (
            "<d:resourcetype><d:collection/></d:resourcetype>"
            if is_dir
            else "<d:getcontentlength>1</d:getcontentlength><d:resourcetype/>"
        )
        + "</d:prop></d:propstat></d:response>"
        for href, is_dir in items
    )
    return httpx.Response(207, content=f'<d:multistatus xmlns:d="DAV:">{body}</d:multistatus>')


def flat_share(*names: str) -> httpx.MockTransport:
    """A share at http://nas/m holding only these files."""
    return httpx.MockTransport(lambda request: _multistatus(("/m/", True), *((f"/m/{n}", False) for n in names)))


def share_with_forbidden_folder() -> httpx.MockTransport:
    """http://nas/m holds a.2008.mkv and a folder `private` that answers 403."""

    def handler(request):
        if request.url.path.rstrip("/") == "/m":
            return _multistatus(("/m/", True), ("/m/private/", True), ("/m/a.2008.mkv", False))
        return httpx.Response(403)

    return httpx.MockTransport(handler)


def share_with_folder_loop() -> httpx.MockTransport:
    """http://nas/m holds a folder `loop` that contains itself, forever (a symlink loop)."""

    def handler(request):
        here = request.url.path
        return _multistatus((here, True), (here.rstrip("/") + "/loop/", True))

    return httpx.MockTransport(handler)
