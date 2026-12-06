"""Minimal WebDAV client: list a directory and walk a tree with PROPFIND."""

import hashlib
import time
import xml.etree.ElementTree as ET
from collections.abc import Iterator
from dataclasses import dataclass
from urllib.parse import quote, unquote, urlparse

import httpx

_DAV = "{DAV:}"
FINGERPRINT_BYTES = 64 * 1024  # read from the start and the end of a file
MAX_DEPTH = 20  # a symlink loop on the share would otherwise recurse until Python gives up
LIST_SECONDS = 20.0  # for a whole folder listing; a NAS answers in well under a second
MAX_LIST_BYTES = 16 * 2**20  # a folder of 10 000 entries is about 5 MB of XML


class WebDavError(Exception):
    """The share could not be read. The subclasses tell why, so the API can answer each case."""


class ShareUnreachable(WebDavError):
    """No answer: unknown host, connection refused, timeout or TLS failure."""


class LoginRefused(WebDavError):
    """The share answered 401 or 403: no login, a wrong one, or one without access to the folder."""


class NotAShare(WebDavError):
    """The server answered, but not as a WebDAV folder (another status, or a body that is not XML)."""


@dataclass(frozen=True)
class Entry:
    path: str  # relative to the source root, always starts with "/"
    is_dir: bool
    size: int
    mtime: str | None = None  # getlastmodified as the server wrote it, only compared for equality
    fingerprint: str | None = None  # set by fingerprint(), only for the files that need it


def _propfind(client: httpx.Client, url: str) -> bytes:
    """The body of a PROPFIND `Depth: 1` answer, read as it arrives, within LIST_SECONDS and MAX_LIST_BYTES.

    The client timeout applies to each read only: a server dripping its body, or sending a huge
    one, would otherwise hold the caller and fill the memory.
    """
    deadline = time.monotonic() + LIST_SECONDS
    try:
        with client.stream("PROPFIND", url, headers={"Depth": "1"}) as response:
            if response.status_code in (401, 403):
                raise LoginRefused(f"{url} refused the login ({response.status_code})")
            if response.status_code != 207:
                raise NotAShare(f"{url} answered {response.status_code}, expected 207")
            body = bytearray()
            # shortcut: the deadline is checked as each piece arrives, so it can be passed by one read timeout,
            # and the headers are only bounded by that timeout per read; an async client with a cancel would
            # bound both if a share ever does it.
            for chunk in response.iter_bytes():
                body += chunk
                if len(body) > MAX_LIST_BYTES:
                    raise NotAShare(f"{url} sent more than {MAX_LIST_BYTES} bytes for one folder")
                if time.monotonic() > deadline:
                    raise ShareUnreachable(f"{url} did not finish its answer in {LIST_SECONDS:g} s")
            return bytes(body)
    except httpx.HTTPError as exc:
        raise ShareUnreachable(f"cannot reach {url}: {exc}") from exc


def list_dir(client: httpx.Client, base_url: str, path: str = "/") -> list[Entry]:
    url = base_url.rstrip("/") + quote(path)  # base_url is already encoded, path is decoded
    body = _propfind(client, url)
    try:
        root = ET.fromstring(body)
    except ET.ParseError as exc:
        raise NotAShare(f"{url} returned invalid XML") from exc

    prefix = unquote(urlparse(base_url).path).rstrip("/")  # decoded like the hrefs below
    here = path.rstrip("/") or "/"
    entries = []
    for node in root.iter(f"{_DAV}response"):
        href = unquote(urlparse(node.findtext(f"{_DAV}href", "")).path)
        rel = href.removeprefix(prefix) or "/"
        if rel.rstrip("/") == here.rstrip("/"):
            continue  # the directory itself
        is_dir = node.find(f".//{_DAV}resourcetype/{_DAV}collection") is not None
        size = int(node.findtext(f".//{_DAV}getcontentlength", "0") or 0)
        mtime = node.findtext(f".//{_DAV}getlastmodified")
        entries.append(Entry(path=rel, is_dir=is_dir, size=size, mtime=mtime))
    return entries


def walk(
    client: httpx.Client, base_url: str, path: str = "/", errors: list[str] | None = None, depth: int = 0
) -> Iterator[Entry]:
    """Yield every file below `path`.

    The root must be readable. A sub folder that fails is skipped and its error is added to
    `errors` when given (otherwise it raises WebDavError like the root). Folders deeper than
    MAX_DEPTH are treated the same way.
    """
    try:
        if depth > MAX_DEPTH:
            raise WebDavError(f"{path} is more than {MAX_DEPTH} folders deep (a loop?)")
        entries = list_dir(client, base_url, path)
    except WebDavError as exc:
        if errors is None or path == "/":
            raise
        errors.append(str(exc))
        return
    for entry in entries:
        if entry.is_dir:
            yield from walk(client, base_url, entry.path, errors, depth + 1)
        else:
            yield entry


def fingerprint_ranges(size: int) -> list[tuple[int, int]]:
    """The byte ranges (inclusive) a fingerprint reads: the first and the last 64 KB, never twice."""
    ranges = [(0, min(size, FINGERPRINT_BYTES) - 1)]
    if size > FINGERPRINT_BYTES:
        ranges.append((max(FINGERPRINT_BYTES, size - FINGERPRINT_BYTES), size - 1))
    return ranges


def fingerprint(client: httpx.Client, base_url: str, entry: Entry) -> str | None:
    """Hash of the size and of the first and last 64 KB of the file, read with `Range` requests.

    None when the file is empty or the server does not answer 206 (no ranges, error): the file
    is then just not followed through a rename. Never reads more than 128 KB.
    """
    if entry.size <= 0:
        return None
    url = base_url.rstrip("/") + quote(entry.path)
    digest = hashlib.sha256(str(entry.size).encode())
    for start, end in fingerprint_ranges(entry.size):
        try:
            response = client.get(url, headers={"Range": f"bytes={start}-{end}", "Accept-Encoding": "identity"})
        except httpx.HTTPError:
            return None
        if response.status_code != 206 or len(response.content) != end - start + 1:
            return None
        digest.update(response.content)
    return digest.hexdigest()
