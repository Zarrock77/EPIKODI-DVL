"""Extension packages built inside the tests: no binary package is committed (#380, #385)."""

import json
import zipfile
from pathlib import Path

EXTENSIONS = Path(__file__).parent / "extensions"  # the test extensions, as sources
SDK = Path(__file__).resolve().parents[2] / "extensions" / "sdk" / "dvl.ts"

PNG = b"\x89PNG\r\n\x1a\n" + b"\x00" * 32
JPEG = b"\xff\xd8\xff\xe0" + b"\x00" * 32
MINIMAL = {
    "id": "org.dvl.hello",
    "name": "Hello",
    "version": "1.0.0",
    "author": "DVL team",
    "description": "Says hello.",
    "type": "widget",
    "permissions": ["widget"],
    "api_version": 1,
    "entry": "main.ts",
}


def manifest(**changes) -> dict:
    """MINIMAL with some fields changed; a field set to `...` is left out."""
    return {k: v for k, v in (MINIMAL | changes).items() if v is not ...}


def build(
    folder: Path,
    manifest_: dict | bytes | None = MINIMAL,
    files: dict[str, bytes] | None = None,
    entries: list[tuple[zipfile.ZipInfo, bytes]] = (),
) -> Path:
    """`folder`/hello.dvlx: the manifest (None for none), main.ts, `files`, then raw `entries`."""
    path = folder / "hello.dvlx"
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as archive:
        if manifest_ is not None:
            data = manifest_ if isinstance(manifest_, bytes) else json.dumps(manifest_).encode()
            archive.writestr("manifest.json", data)
        for name, data in {"main.ts": b"export {};\n", **(files or {})}.items():
            archive.writestr(name, data)
        for info, data in entries:
            archive.writestr(info, data)
    return path


def pack(folder: Path, name: str, **changes) -> Path:
    """`folder`/<name>.dvlx from tests/extensions/<name>/ and the SDK helper, with manifest fields changed."""
    source = EXTENSIONS / name
    fields = json.loads((source / "manifest.json").read_text(encoding="utf-8")) | changes
    files = {p.name: p.read_bytes() for p in source.iterdir() if p.name != "manifest.json"}
    path = build(folder, fields, files | {"dvl.ts": SDK.read_bytes()})
    return path.replace(folder / f"{name}.dvlx")
