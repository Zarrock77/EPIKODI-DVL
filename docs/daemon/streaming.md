# Daemon: streaming

Part of the [daemon documentation](README.md).

`GET /sources/{source_id}/stream?path=<path>` (local or device token). `path` is a path as returned by
a scan item (decoded, starting with `/`); the daemon asks the share for `<source url><path>` with the
source credentials and relays the answer.

- It forwards a single `Range: bytes=a-b` header (other shapes are ignored and the whole file is
  served) and answers `200`, or `206` with `Content-Range`. `Content-Length`, `Accept-Ranges` (`none`
  when the share does not say) and `Content-Type` come from the share. The body is relayed with the
  raw bytes (`Accept-Encoding: identity`), chunk by chunk.
- `404` for an unknown source, or a file the share does not have; `416` for a range the share
  refuses; `400` for a `path` that is not clean; `502` when the share is unreachable, redirects or
  answers anything else.
- A clean path starts with `/` and has no `..` or `.` segment (also once percent-decoded, so `%2e%2e`
  is refused), no backslash, no control character and no `://`. The URL sent to the share is always
  the registered source URL plus the percent-encoded path, so the host cannot change; redirects are
  not followed. Only `Range` is copied from the client request, nothing else.
- The upstream response is closed when the body ends, fails, or the client leaves. The path, the
  source password and the tokens are never logged (a `502` logs the source id and the error class).

## Validation and trying it by hand

`tests/test_stream_webdav.py` streams a generated 3 MB binary file from a real wsgidav server (no
mock transport) and checks, byte for byte: the full `200` with `Accept-Ranges: bytes`, a `206` slice
with its `Content-Range` and `Content-Length`, an open range (`bytes=a-`), the last bytes
(`bytes=-n`) and a `416` past the end of the file. It runs offline in a few seconds.

By hand, with the demo server (`uv run python scripts/demo_webdav.py`, a video dropped in
`media-demo/Films/` is served as-is), a running daemon and a source added with `POST /sources`:

```
curl -s -o /dev/null -D - -H "Authorization: Bearer $TOKEN" -H "Range: bytes=0-99"   "http://127.0.0.1:8000/sources/$SOURCE_ID/stream?path=/Films/big.mkv"
```

Expect `206`, `Content-Range: bytes 0-99/<size>` and `Content-Length: 100`.

