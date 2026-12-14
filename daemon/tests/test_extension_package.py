"""Validation of extension packages, malicious ones included (#379, #380).

Every package is built in a temporary folder by `extension_package.build`; each test checks that the
problem points to the right field or file.
"""

import contextlib
import json
import os
import random
import stat
import zipfile

import pytest
from extension_package import JPEG, MINIMAL, PNG, build, manifest

from mediad.extensions import package
from mediad.extensions.package import PackageError, Problem, validate_package

REQUIRED = ["id", "name", "version", "author", "description", "type", "permissions", "api_version", "entry"]


def _problems(path) -> list[Problem]:
    with pytest.raises(PackageError) as caught:
        validate_package(path)
    assert str(caught.value) == "\n".join(str(p) for p in caught.value.problems)
    return caught.value.problems


def _only(path) -> Problem:
    [problem] = _problems(path)
    return problem


def _entry(name: str, unix_mode: int = 0o100644, dos: int = 0) -> zipfile.ZipInfo:
    info = zipfile.ZipInfo(name)
    info.filename = name  # as written: on Windows the constructor turns a backslash into /
    info.create_system = 3  # Unix: the mode is in the high 16 bits
    info.external_attr = (unix_mode << 16) | dos
    return info


def test_a_valid_minimal_package_gives_its_manifest_and_writes_nothing(tmp_path):
    path = build(tmp_path)
    before = sorted(os.listdir(tmp_path))
    assert validate_package(path).id == MINIMAL["id"]
    assert sorted(os.listdir(tmp_path)) == before


def test_a_complete_package_is_valid(tmp_path):
    fields = manifest(
        permissions=["widget", "storage", "library.add", "playback.read", "network:api.open-meteo.com"],
        icon="assets/icon.png",
        settings=[{"type": "text", "id": "city", "label": "City", "default": "Lyon"}],
    )
    files = {"assets/icon.png": PNG, "assets/sun.jpg": JPEG, "lib/util.ts": b"export const x = 1;\n"}
    assert validate_package(build(tmp_path, fields, files)).icon == "assets/icon.png"


@pytest.mark.parametrize("field", REQUIRED)
def test_each_missing_field_is_named(tmp_path, field):
    assert _only(build(tmp_path, manifest(**{field: ...}))) == Problem(field, "is required")


@pytest.mark.parametrize(
    ("field", "value", "message"),
    [
        ("name", 5, "must be a text"),
        ("permissions", "widget", "must be a list [ ... ]"),
        ("api_version", "1", "must be a whole number"),
        ("api_version", True, "must be a whole number"),
        ("type", "theme", "must be one of: source, metadata, widget or playback"),
        ("settings", {}, "must be a list [ ... ]"),
        ("description", "x" * 281, "must be at most 280 characters"),
    ],
)
def test_wrong_types_and_lengths_are_named(tmp_path, field, value, message):
    assert _only(build(tmp_path, manifest(**{field: value}))) == Problem(field, message)


def test_a_bad_semver_is_named(tmp_path):
    problem = _only(build(tmp_path, manifest(version="1.0")))
    assert problem.location == "version" and "semantic version" in problem.message


def test_an_unknown_permission_is_named_with_its_index(tmp_path):
    problem = _only(build(tmp_path, manifest(permissions=["widget", "camera"])))
    assert problem.location == "permissions[1]"
    assert problem.message.startswith('"camera": unknown permission, use one of: storage, library.read')


@pytest.mark.parametrize(
    ("host", "reason"),
    [
        ("192.168.1.2", "an IP address is not allowed, use a host name"),
        ("[::1]", "an IP address is not allowed"),
        ("::1", "an IP address is not allowed"),
        ("localhost", "localhost is not allowed"),
        ("api.localhost", "localhost is not allowed"),
        ("nas.local", "a .local name is not allowed"),
        ("nas", "a name without a dot is not allowed"),
        ("example.com:8080", "a port is not allowed"),
        ("Example.com", "the host name must be in lower case"),
        ("", "a host name is missing"),
        ("exa mple.com", "is not a valid host name"),
        ("*.example.com", "is not a valid host name"),
        ("1.2.3", "an IP address is not allowed"),
        ("0x8.0x8.0x8.0x8", "an IP address is not allowed"),  # 8.8.8.8 for the URL standard, so for Deno
        ("8.8.8.0x8", "an IP address is not allowed"),
        ("0x7f.0x1", "an IP address is not allowed"),  # the loopback
    ],
)
def test_each_refused_host_is_named(tmp_path, host, reason):
    problem = _only(build(tmp_path, manifest(permissions=["widget", f"network:{host}"])))
    assert problem.location == "permissions[1]"
    assert problem.message.startswith(f'"network:{host}": {reason}')


def test_the_example_message_of_the_issue(tmp_path):
    problem = _only(build(tmp_path, manifest(permissions=["widget", "network:192.168.1.2"])))
    assert str(problem) == 'permissions[1]: "network:192.168.1.2": an IP address is not allowed, use a host name'


def test_a_permission_listed_twice_is_named(tmp_path):
    problem = _only(build(tmp_path, manifest(permissions=["storage", "storage"])))
    assert problem == Problem("permissions", '"storage" is listed twice: each permission must appear once')


def test_api_version_2_needs_a_newer_dvl(tmp_path):
    problem = _only(build(tmp_path, manifest(api_version=2)))
    assert problem == Problem(
        "api_version", "this extension needs a newer DVL: it asks for API version 2, this one has 1"
    )


def test_unknown_fields_are_refused(tmp_path):
    assert _only(build(tmp_path, manifest(permision=["widget"]))) == Problem(
        "permision", "is not a known field (check its spelling)"
    )


def test_a_missing_entry_file_is_named(tmp_path):
    assert _only(build(tmp_path, manifest(entry="src/main.ts"))) == Problem(
        "entry", '"src/main.ts" is not a file of the package'
    )


def test_an_entry_must_be_a_script_outside_assets(tmp_path):
    assert _only(build(tmp_path, manifest(entry="main.py"))).location == "entry"
    assert _only(build(tmp_path, manifest(entry="../main.ts"))).location == "entry"


def test_a_missing_icon_file_is_named(tmp_path):
    assert _only(build(tmp_path, manifest(icon="assets/icon.png"))) == Problem(
        "icon", '"assets/icon.png" is not a file of the package'
    )


def test_an_image_that_is_too_big_is_named(tmp_path):
    big = PNG + b"\x00" * package.MAX_IMAGE_BYTES
    problem = _only(build(tmp_path, files={"assets/big.png": big}))
    assert problem.location == '"assets/big.png"' and "an image is at most 262144" in problem.message


@pytest.mark.parametrize(
    ("name", "data", "kind"),
    [("assets/a.png", JPEG, "PNG"), ("assets/b.png", os.urandom(64), "PNG"), ("assets/c.jpg", PNG, "JPEG")],
)
def test_a_fake_image_is_named(tmp_path, name, data, kind):
    assert _only(build(tmp_path, files={name: data})) == Problem(
        f'"{name}"', f"is not a {kind} image: its content does not match its name"
    )


def test_assets_hold_images_only(tmp_path):
    assert _only(build(tmp_path, files={"assets/logo.svg": b"<svg/>"})) == Problem(
        '"assets/logo.svg"', "assets/ holds PNG and JPEG images only"
    )


@pytest.mark.parametrize(
    ("name", "reason"),
    [
        ("../evil.ts", "goes outside the package (..)"),
        ("lib/../../evil.ts", "goes outside the package (..)"),
        ("/etc/evil.ts", "is an absolute path"),
        ("C:/Windows/evil.ts", "is an absolute path"),
        ("lib//evil.ts", "is not a clean path"),
    ],
)
def test_zip_slip_is_refused(tmp_path, name, reason):
    problem = _only(build(tmp_path, entries=[(_entry(name), b"evil")]))
    assert problem.location == f'"{name}"' and problem.message.startswith(reason)


def test_a_backslash_path_is_refused(tmp_path):
    # zipfile turns \ into / when it reads an archive on Windows, so the entry is refused for its ".."
    # there and for its backslash elsewhere: either way it never reaches the disk.
    problem = _only(build(tmp_path, entries=[(_entry("lib\\..\\..\\evil.ts"), b"evil")]))
    assert problem.message.startswith(("uses a backslash", "goes outside the package (..)"))


@pytest.mark.parametrize(
    "info",
    [
        _entry("link.ts", unix_mode=stat.S_IFLNK | 0o777),  # a Unix symlink
        _entry("fifo", unix_mode=stat.S_IFIFO | 0o644),
        _entry("junction.ts", unix_mode=0, dos=0x400),  # a Windows reparse point (symlink or junction)
    ],
)
def test_links_and_special_files_are_refused(tmp_path, info):
    problem = _only(build(tmp_path, entries=[(info, b"/home/user")]))
    assert problem.location == f'"{info.filename}"' and "link or a special file" in problem.message


def test_names_differing_only_by_case_are_refused(tmp_path):
    problem = _only(build(tmp_path, files={"Main.ts": b""}))
    assert problem == Problem('"Main.ts"', "appears twice in the package (names are compared without case)")


def test_a_highly_compressed_file_is_refused_as_a_zip_bomb(tmp_path):
    problem = _only(build(tmp_path, files={"data.bin": bytes(2 * package.MB)}))
    assert problem.location == '"data.bin"' and "possible zip bomb" in problem.message


def test_a_file_over_the_size_limit_is_refused(tmp_path):
    problem = _only(build(tmp_path, files={"data.bin": bytes(package.MAX_FILE_BYTES + 1)}))
    assert problem.location == '"data.bin"' and "the limit is 5242880" in problem.message


def test_the_total_size_and_the_number_of_files_are_capped(tmp_path, monkeypatch):
    monkeypatch.setattr(package, "MAX_TOTAL_BYTES", 100)
    problem = _only(build(tmp_path, files={f"lib/{i}.ts": b"x" * 40 for i in range(3)}))
    assert problem.location == "package" and "once uncompressed, the limit is 100" in problem.message
    monkeypatch.setattr(package, "MAX_FILES", 3)
    assert _only(build(tmp_path, files={"a.ts": b"", "b.ts": b""})).message == "holds 4 entries, the limit is 3"


def test_a_package_over_the_size_limit_is_refused(tmp_path, monkeypatch):
    monkeypatch.setattr(package, "MAX_PACKAGE_BYTES", 100)
    assert _only(build(tmp_path)).location == "package"


def test_a_file_that_is_not_a_zip_is_refused(tmp_path):
    path = tmp_path / "hello.dvlx"
    path.write_bytes(b"not a zip")
    assert _only(path) == Problem("package", "is not a zip archive, or it is damaged")


def test_a_damaged_file_is_refused(tmp_path):
    path = build(tmp_path, files={"lib/data.ts": b"export const data = '" + b"a" * 4000 + b"';\n"})
    raw = bytearray(path.read_bytes())
    at = raw.index(b"lib/data.ts") + len(b"lib/data.ts") + 2  # inside the compressed bytes of that file
    raw[at] ^= 0xFF
    path.write_bytes(bytes(raw))
    problem = _only(path)
    assert problem.location == '"lib/data.ts"' and "cannot be read" in problem.message


@pytest.mark.parametrize(
    ("data", "message"),
    [
        (None, "is missing: it must be at the root of the package"),
        (b"{", "is not valid JSON: Expecting property name enclosed in double quotes at line 1, column 2"),
        (b"[]", "must hold a JSON object { ... }"),
        (b"\xff\xfe{}", "is not UTF-8 text"),
    ],
)
def test_an_unreadable_manifest_is_named(tmp_path, data, message):
    assert _only(build(tmp_path, data)) == Problem("manifest.json", message)


def test_every_problem_is_listed_at_once(tmp_path):
    fields = manifest(id="Hello", api_version=2, permissions=["network:localhost"], entry="src/main.ts")
    problems = _problems(build(tmp_path, fields, files={"assets/a.png": JPEG}))
    assert [p.location for p in problems] == ["id", "permissions[0]", "api_version", '"assets/a.png"']


def test_settings_errors_point_to_the_setting(tmp_path):
    settings = [{"type": "text", "id": "city", "label": "City"}, {"type": "slider", "id": "x", "label": "X"}]
    assert _only(build(tmp_path, manifest(settings=settings))) == Problem(
        "settings[1]", "type must be text, number or choice"
    )
    settings = [{"type": "number", "id": "token", "label": "Token"}]
    problem = _only(build(tmp_path, manifest(settings=settings)))
    assert problem.location == "settings[0].id" and "secret setting" in problem.message


@pytest.mark.parametrize("method", [zipfile.ZIP_BZIP2, zipfile.ZIP_LZMA])
def test_a_compression_other_than_deflate_is_refused_before_anything_is_decompressed(tmp_path, method):
    # zipfile bounds deflate only: a bzip2 entry declaring 10 bytes would decompress all it holds.
    info = zipfile.ZipInfo("data.bin")
    info.compress_type = method
    problem = _only(build(tmp_path, entries=[(info, b"x" * 10)]))
    assert problem.location == '"data.bin"' and "unsupported compression: use deflate" in problem.message


@pytest.mark.parametrize(
    ("name", "reason"),
    [
        ("main.ts.", "ends a name with a dot or a space"),  # Windows writes it over main.ts
        ("main.ts ", "ends a name with a dot or a space"),
        ("assets./evil.svg", "ends a name with a dot or a space"),
        ("assets /evil.svg", "ends a name with a dot or a space"),
        ("Assets/evil.svg", "must be named assets/, in lower case"),  # the same folder as assets/ on Windows
        ("ASSETS/big.png", "must be named assets/, in lower case"),
        ("lib/x.ts:hidden", "a character Windows does not allow"),  # an alternate data stream
        ("lib/C:x", "a character Windows does not allow"),
        ("a<b>.ts", "a character Windows does not allow"),
        ("CON", "reserves for a device"),
        ("lib/nul.ts", "reserves for a device"),
        ("lib/COM1.js", "reserves for a device"),
        ("lib/" + "x" * 130 + ".ts", "is longer than 128 characters"),
        ("lib/‮gnp.ts", "invisible direction mark"),
        ("lib/x\U000e0041.ts", "a hidden character"),  # a tag character
        ("lib/x.ts​", "shows nothing"),  # looks like lib/x.ts
        ("lib/ㅤ.ts", "shows nothing"),  # a Hangul filler: looks like lib/.ts
        ("MANIFE~1.JSO", "Windows short name"),  # opens manifest.json where 8.3 names are kept
        ("lib/LONGEN~1.TS", "Windows short name"),
        ("nul .ts", "reserves for a device"),  # Windows drops the space before the extension
        ("CONIN$", "reserves for a device"),
        ("lib/CONOUT$.ts", "reserves for a device"),
    ],
)
def test_names_windows_would_rewrite_are_refused_on_every_system(tmp_path, name, reason):
    problem = _only(build(tmp_path, entries=[(_entry(name), b"x")]))
    assert problem.location == json.dumps(name, ensure_ascii=False) and reason in problem.message


def test_a_file_that_is_also_a_folder_is_refused(tmp_path):
    problem = _only(build(tmp_path, files={"lib": b"x", "lib/x.ts": b"x"}))
    assert problem == Problem('"lib"', "is a file and also the folder of other entries")


@pytest.mark.parametrize(
    ("data", "message"),
    [
        (b'{"api_version": ' + b"1" * 5000 + b"}", "a number is too long"),
        (rb'{"permissions": ["\ud800"]}', "not valid Unicode"),  # a lone surrogate written as a JSON escape
    ],
)
def test_a_hostile_manifest_is_a_package_error(tmp_path, data, message):
    problem = _only(build(tmp_path, data))
    assert problem.location == "manifest.json" and message in problem.message


def test_a_manifest_nested_too_deep_is_a_package_error(tmp_path):
    # RecursionError where the stack is small (Windows); elsewhere it parses and the fields are wrong.
    problems = _problems(build(tmp_path, b'{"a": ' + b"[" * 30_000 + b"]" * 30_000 + b"}"))
    assert {p.location for p in problems} <= {"manifest.json", "a", *REQUIRED}


@pytest.mark.parametrize(
    ("field", "value"),
    [("min", "-Infinity"), ("max", "Infinity"), ("default", "1e999")],  # 1e999 is read as Infinity
)
def test_a_number_setting_must_be_finite(tmp_path, field, value):
    setting = {"type": "number", "id": "n", "label": "N", field: 0}
    text = json.dumps(manifest(settings=[setting])).replace(f'"{field}": 0', f'"{field}": {value}')
    assert _only(build(tmp_path, text.encode())) == Problem(f"settings[0].{field}", "must be a finite number")


@pytest.mark.parametrize("default", ["\x00", "a\x00b", "\x00\n"])
def test_a_text_setting_default_cannot_hold_control_characters(tmp_path, default):
    fields = manifest(settings=[{"type": "text", "id": "city", "label": "City", "default": default}])
    assert _only(build(tmp_path, fields)) == Problem(
        "settings[0].default", "must not hold control characters such as a line break"
    )


def test_an_archive_needing_a_newer_zip_version_is_a_package_error(tmp_path):
    path = build(tmp_path)
    raw = bytearray(path.read_bytes())
    at = raw.index(b"PK\x01\x02") + 6  # "version needed to extract" of the first central directory entry
    raw[at] = 221  # version 22.1
    path.write_bytes(bytes(raw))
    assert _problems(path)  # a PackageError, not NotImplementedError


def test_random_damage_only_ever_gives_a_package_error(tmp_path):
    original = build(tmp_path, files={"lib/a.ts": b"export const a = 1;\n" * 20}).read_bytes()
    rng = random.Random(135)
    for _ in range(1500):
        raw = bytearray(original)
        for _ in range(rng.randint(1, 4)):
            raw[rng.randrange(len(raw))] = rng.randrange(256)
        path = tmp_path / "damaged.dvlx"
        path.write_bytes(bytes(raw))
        with contextlib.suppress(PackageError):  # anything else fails the test
            validate_package(path)
