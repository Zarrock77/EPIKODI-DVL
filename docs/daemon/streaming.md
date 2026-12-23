# Daemon: streaming

Part of the [daemon documentation](README.md).

`GET /sources/{source_id}/stream?path=<path>` (local or device token). `path` is a path as returned by
a scan item (decoded, starting with `/`); for a WebDAV source the daemon asks the share for
`<source url><path>` with the source credentials and relays the answer. A local source is served
from the disk, see [Local sources](#local-sources).

- It forwards a single `Range: bytes=a-b` header (other shapes are ignored and the whole file is
  served) and answers `200`, or `206` with `Content-Range`. `Content-Length`, `Accept-Ranges` (`none`
  when the share does not say) and `Content-Type` come from the share. The body is relayed with the
  raw bytes (`Accept-Encoding: identity`), chunk by chunk.
- `404` for an unknown source, a file the active child profile may not see
  ([profiles.md](profiles.md#what-a-child-profile-sees)), or a file the share does not have; `416` for a range the share
  refuses; `400` for a `path` that is not clean; `502` when the share is unreachable, redirects or
  answers anything else, or when the stored login cannot be decrypted ([credentials.md](credentials.md)).
- A clean path starts with `/` and has no `..` or `.` segment (also once percent-decoded, so `%2e%2e`
  is refused), no backslash, no control character and no `://`. The URL sent to the share is always
  the registered source URL plus the percent-encoded path, so the host cannot change; redirects are
  not followed. Only `Range` is copied from the client request, nothing else.
- The upstream response is closed when the body ends, fails, or the client leaves. The path, the
  source login and the tokens are never logged (a `502` logs the source id and the error class).

## Videos added by an extension

They do not go through this route: their `stream_url` is the https address of the website, which the
player opens itself (this route answers `404` for them). Consequences:

- The daemon's token is never sent to that website: the desktop app adds it only for a URL of the
  daemon (`headersFor` in `apps/desktop/lib/main.dart`).
- Resume point and watched mark work as for any movie, they are kept by media id
  ([progress.md](progress.md)).
- The film page shows the author, the licence and the extension that added it.
- A **stopped** extension keeps its films, shown and playable: the player needs only the address. Only
  the refresh of the list fails. Removing the extension removes them.
- Without internet the player says the website does not answer
  ([desktop playback](../desktop/playback.md)); the rest of the library keeps working.

## Local sources

The same route serves the files of a local source, from the disk (Starlette `FileResponse`).

**Why the route and not the local path.** ADR 0002 (rule 3) allows either; the route is used because:

- the player then gets one kind of URL for every source, built the same way (`streamUrl()` in the
  desktop app), and needs no file access of its own (the daemon may run in a container or on
  another machine than the player);
- the daemon keeps the path checks: a request names a path relative to the source, never a machine
  path, so a client cannot make the player open any file. Handing out local paths would need
  `POST /player/play` to accept them, which widens bug #219 instead of leaving it alone;
- the token is checked on every request, as for a share.

The cost is one local HTTP hop per read, negligible next to the bitrate of a video.

- `200` for the whole file, `206` with `Content-Range` for a range, `416` past the end;
  `Accept-Ranges: bytes`, `Content-Length` and `Last-Modified` come from the file. Starlette also
  answers a multi-range request (`multipart/byteranges`), where the share route serves the file whole.
- `400` for a `path` that is not clean (same checks as above). The path is then joined to the folder
  of the source and resolved (symlinks and junctions included): a target outside the folder, a
  missing file or a folder is `404`.
- `secret.key`, the database and its side files (`-wal`, `.bak`) are `404` too, when the folder of
  the source contains the data folder: a paired phone may stream, and must never get the key of the
  share logins ([credentials.md](credentials.md)).
- A file that exists but cannot be opened is `502` (`the file cannot be read`). The log line holds
  the source id and the error class only, never the path.

## Validation and trying it by hand

`tests/test_stream_webdav.py` streams a generated 3 MB binary file from a real wsgidav server (no
mock transport) and checks, byte for byte: the full `200` with `Accept-Ranges: bytes`, a `206` slice
with its `Content-Range` and `Content-Length`, an open range (`bytes=a-`), the last bytes
(`bytes=-n`) and a `416` past the end of the file. It runs offline in a few seconds. `tests/test_stream_local.py` does the same for a local folder
(whole file, ranges, past the end, paths and links that leave the folder, unknown source, missing
and unreadable file, device token allowed, no token refused, key and database never served).

By hand on Windows: add a local folder holding a real video (`POST /sources` with `kind: local`),
then play it from the desktop app and seek; the request above works the same with its source id.

By hand, with the demo server (`uv run python scripts/demo_webdav.py`, a video dropped in
`media-demo/Films/` is served as-is), a running daemon and a source added with `POST /sources`:

```
curl -s -o /dev/null -D - -H "Authorization: Bearer $TOKEN" -H "Range: bytes=0-99"   "http://127.0.0.1:8000/sources/$SOURCE_ID/stream?path=/Films/big.mkv"
```

Expect `206`, `Content-Range: bytes 0-99/<size>` and `Content-Length: 100`.
