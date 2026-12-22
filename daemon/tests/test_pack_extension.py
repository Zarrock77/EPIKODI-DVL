"""scripts/pack_extension.py, the command that makes the .dvlx file of an extension (#141)."""

import json
import sys
import zipfile

import extension_package  # noqa: F401  puts scripts/ on the path
import pack_extension
import pytest
from extension_package import MINIMAL, PNG, SDK

from mediad.extensions.package import validate_package


@pytest.fixture
def hello(tmp_path):
    folder = tmp_path / "work" / "hello"
    for name, data in {
        "manifest.json": json.dumps(MINIMAL).encode(),
        "main.ts": b"export {};\n",
        "lib/util.ts": b"export const x = 1;\n",
        "assets/icon.png": PNG,
        ".git/config": b"",
        "lib/.cache/x.js": b"",
        "old.dvlx": b"",
    }.items():
        (folder / name).parent.mkdir(parents=True, exist_ok=True)
        (folder / name).write_bytes(data)
    return folder


def pack(monkeypatch, *arguments) -> None:
    monkeypatch.setattr(sys, "argv", ["pack_extension.py", *map(str, arguments)])
    pack_extension.main()


def test_the_package_is_written_next_to_the_extension(hello, monkeypatch, capsys):
    pack(monkeypatch, hello)
    package = hello.parent / "hello.dvlx"
    assert capsys.readouterr().out == f"org.dvl.hello 1.0.0 is packed in {package}\n"
    assert validate_package(package).id == "org.dvl.hello"
    with zipfile.ZipFile(package) as archive:
        assert sorted(archive.namelist()) == ["assets/icon.png", "dvl.ts", "lib/util.ts", "main.ts", "manifest.json"]
        assert archive.read("dvl.ts") == SDK.read_bytes()


def test_another_folder_replaces_the_package_that_is_there(hello, tmp_path, monkeypatch):
    monkeypatch.setenv("HOME", str(tmp_path))
    monkeypatch.setenv("USERPROFILE", str(tmp_path))
    (tmp_path / "Downloads").mkdir()
    (tmp_path / "Downloads" / "hello.dvlx").write_bytes(b"an older one")
    (hello / "dvl.ts").write_bytes(b"// the copy of the author\n")
    pack(monkeypatch, hello, "--target", "~/Downloads")
    with zipfile.ZipFile(tmp_path / "Downloads" / "hello.dvlx") as archive:
        assert archive.read("dvl.ts") == b"// the copy of the author\n"
    assert not (hello.parent / "hello.dvlx").exists()


def test_a_wrong_extension_is_explained_and_nothing_is_written(hello, monkeypatch):
    fields = {k: v for k, v in MINIMAL.items() if k != "permissions"} | {"permision": ["widget"], "entry": "app.ts"}
    (hello / "manifest.json").write_text(json.dumps(fields))
    with pytest.raises(SystemExit) as stopped:
        pack(monkeypatch, hello)
    for problem in ("permissions: is required", "permision: is not a known field"):
        assert problem in stopped.value.code
    assert [p.name for p in hello.parent.iterdir()] == ["hello"]


def test_a_folder_that_does_not_exist_is_said(hello, monkeypatch):
    for arguments in ([hello / "nothing"], [hello, "--target", hello / "nothing"]):
        with pytest.raises(SystemExit, match="nothing is not a folder"):
            pack(monkeypatch, *arguments)
