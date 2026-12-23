"""Extension packages built inside the tests: no binary package is committed (#380, #385)."""

import json
import sys
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "scripts"))
from pack_extension import SDK, package_files, write_package  # noqa: E402, F401

EXTENSIONS = Path(__file__).parent / "extensions"  # the test extensions, as sources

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
    """`folder`/<name>.dvlx, packed as scripts/pack_extension.py does from tests/extensions/<name>/, with
    manifest fields changed."""
    files = package_files(EXTENSIONS / name)
    files["manifest.json"] = json.dumps(json.loads(files["manifest.json"]) | changes).encode()
    return write_package(folder / f"{name}.dvlx", files)
