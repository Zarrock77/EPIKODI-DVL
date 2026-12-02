"""Validation of an extension package before it is installed (ADR 0006 sections 2 and 7, story #135).

`validate_package(path)` reads a `.dvlx` file (a zip archive) and returns its `Manifest`, or raises
`PackageError` listing every problem found, each with its location and a sentence for the author.
Nothing is extracted or written: the entries are read from the archive in memory, within the limits
below, so a zip bomb is refused before it is decompressed. The rules are in
docs/extensions/package-format.md.
"""

import json
import re
import stat
import zipfile
import zlib
from dataclasses import dataclass
from pathlib import Path

from pydantic import ValidationError

from .manifest import ASSETS, IMAGE_SUFFIXES, MANIFEST, Manifest, quoted

KB = 1024
MB = 1024 * KB
MAX_PACKAGE_BYTES = 10 * MB  # the .dvlx file itself
MAX_FILES = 500
MAX_FILE_BYTES = 5 * MB  # one file, uncompressed
MAX_TOTAL_BYTES = 20 * MB  # all the files, uncompressed
MAX_RATIO = 100  # uncompressed / compressed size of one file of more than RATIO_FROM bytes
RATIO_FROM = 1 * MB
MAX_MANIFEST_BYTES = 64 * KB
MAX_IMAGE_BYTES = 256 * KB  # ADR 0006, section 5
SIGNATURES = {".png": b"\x89PNG\r\n\x1a\n", ".jpg": b"\xff\xd8\xff", ".jpeg": b"\xff\xd8\xff"}
_DRIVE = re.compile(r"[A-Za-z]:")
_REPARSE_POINT = 0x400  # MS-DOS attribute of a Windows symlink or junction
_UNIX_TYPES_ALLOWED = (0, stat.S_IFREG, stat.S_IFDIR)


@dataclass(frozen=True)
class Problem:
    location: str  # a manifest field (`permissions[1]`), a file of the package, or `package`
    message: str

    def __str__(self) -> str:
        return f"{self.location}: {self.message}"


class PackageError(Exception):
    """The package cannot be installed; `problems` says everything that is wrong with it."""

    def __init__(self, problems: list[Problem]) -> None:
        super().__init__("\n".join(str(p) for p in problems))
        self.problems = problems


def validate_package(path: Path) -> Manifest:
    problems: list[Problem] = []
    size = path.stat().st_size
    if size > MAX_PACKAGE_BYTES:
        raise PackageError([Problem("package", f"is {size} bytes, the limit is {MAX_PACKAGE_BYTES}")])
    try:
        archive = zipfile.ZipFile(path)
    except (zipfile.BadZipFile, OSError):
        raise PackageError([Problem("package", "is not a zip archive, or it is damaged")]) from None
    with archive:
        files = _check_entries(archive.infolist(), problems)
        if problems:  # unsafe names, links or sizes: nothing is decompressed
            raise PackageError(problems)
        contents = _read(archive, files, problems)
    manifest = _manifest(contents.get(MANIFEST), problems)
    if manifest is not None:
        if manifest.entry not in contents:
            problems.append(Problem("entry", f"{quoted(manifest.entry)} is not a file of the package"))
        if manifest.icon is not None and manifest.icon not in contents:
            problems.append(Problem("icon", f"{quoted(manifest.icon)} is not a file of the package"))
    for name, data in contents.items():
        if name.startswith(ASSETS):
            _check_image(name, data, problems)
    if problems:
        raise PackageError(problems)
    return manifest


def _name_problem(name: str) -> str | None:
    """Why the entry `name` could land outside the folder it is extracted to, or None."""
    if "\\" in name:
        return "uses a backslash: package paths separate folders with /"
    if name.startswith("/") or _DRIVE.match(name):
        return "is an absolute path"
    if any(ord(c) < 32 or ord(c) == 127 for c in name):
        return "holds a control character"
    parts = name.removesuffix("/").split("/")
    if ".." in parts:
        return "goes outside the package (..)"
    if any(part in ("", ".") for part in parts):
        return "is not a clean path (empty or . part)"
    return None


def _check_entries(entries: list[zipfile.ZipInfo], problems: list[Problem]) -> list[zipfile.ZipInfo]:
    """The file entries, once names, types and declared sizes are checked; directory entries are skipped."""
    if len(entries) > MAX_FILES:
        problems.append(Problem("package", f"holds {len(entries)} entries, the limit is {MAX_FILES}"))
        return []
    files, seen, total = [], set(), 0
    for entry in entries:
        location = quoted(entry.filename)
        problem = _name_problem(entry.filename)
        unix_type = stat.S_IFMT(entry.external_attr >> 16)
        if problem is None and (unix_type not in _UNIX_TYPES_ALLOWED or entry.external_attr & _REPARSE_POINT):
            problem = "is a link or a special file: a package holds plain files and folders only"
        if problem is None and entry.filename.casefold() in seen:
            problem = "appears twice in the package (names are compared without case)"
        if problem is None and not entry.is_dir() and entry.file_size > MAX_FILE_BYTES:
            problem = f"is {entry.file_size} bytes once uncompressed, the limit is {MAX_FILE_BYTES}"
        if problem is None and entry.file_size > RATIO_FROM and entry.file_size > MAX_RATIO * entry.compress_size:
            problem = f"is compressed more than {MAX_RATIO} times: refused as a possible zip bomb"
        if problem:
            problems.append(Problem(location, problem))
            continue
        seen.add(entry.filename.casefold())
        if not entry.is_dir():
            files.append(entry)
            total += entry.file_size
    if total > MAX_TOTAL_BYTES:
        problems.append(Problem("package", f"is {total} bytes once uncompressed, the limit is {MAX_TOTAL_BYTES}"))
    return files


def _read(archive: zipfile.ZipFile, files: list[zipfile.ZipInfo], problems: list[Problem]) -> dict[str, bytes]:
    """Every file, read once so a damaged one is found: the bytes of the manifest and the images, b"" for the rest."""
    contents: dict[str, bytes] = {}
    for entry in files:
        try:
            # zipfile stops at the declared size and checks the CRC: a lying header fails here.
            with archive.open(entry) as file:
                data = file.read(MAX_FILE_BYTES + 1)
        except (zipfile.BadZipFile, zlib.error, OSError, NotImplementedError, RuntimeError):
            problems.append(Problem(quoted(entry.filename), "cannot be read: the file is damaged or encrypted"))
            continue
        keep = entry.filename == MANIFEST or entry.filename.startswith(ASSETS)
        contents[entry.filename] = data if keep else b""
    return contents


def _manifest(data: bytes | None, problems: list[Problem]) -> Manifest | None:
    if data is None:
        problems.append(Problem(MANIFEST, "is missing: it must be at the root of the package"))
        return None
    if len(data) > MAX_MANIFEST_BYTES:
        problems.append(Problem(MANIFEST, f"is {len(data)} bytes, the limit is {MAX_MANIFEST_BYTES}"))
        return None
    try:
        fields = json.loads(data.decode("utf-8"))
    except UnicodeDecodeError:
        problems.append(Problem(MANIFEST, "is not UTF-8 text"))
        return None
    except json.JSONDecodeError as exc:
        problems.append(Problem(MANIFEST, f"is not valid JSON: {exc.msg} at line {exc.lineno}, column {exc.colno}"))
        return None
    if not isinstance(fields, dict):
        problems.append(Problem(MANIFEST, "must hold a JSON object { ... }"))
        return None
    try:
        return Manifest.model_validate(fields)
    except ValidationError as exc:
        problems.extend(Problem(_location(e["loc"]), _message(e)) for e in exc.errors())
        return None


def _location(loc: tuple) -> str:
    """`("settings", 0, "number", "id")` -> `settings[0].id` (the union tag is left out)."""
    text = ""
    for i, part in enumerate(loc):
        if isinstance(part, int):
            text += f"[{part}]"
        elif i > 0 and isinstance(loc[i - 1], int) and part in ("text", "number", "choice"):
            continue
        else:
            text += f".{part}" if text else part
    return text or MANIFEST


_MESSAGES = {
    "missing": "is required",
    "extra_forbidden": "is not a known field (check its spelling)",
    "string_type": "must be a text",
    "int_type": "must be a whole number",
    "float_type": "must be a number",
    "list_type": "must be a list [ ... ]",
    "model_type": "must be an object { ... }",
    "model_attributes_type": "must be an object { ... }",
    "union_tag_not_found": "needs a type: text, number or choice",
    "union_tag_invalid": "type must be text, number or choice",
}


def _message(error: dict) -> str:
    kind, ctx = error["type"], error.get("ctx", {})
    if kind == "manifest":
        return error["msg"]
    if kind == "literal_error":
        return f"must be one of: {ctx['expected'].replace(chr(39), '')}"
    if kind in ("string_too_long", "too_long"):
        unit = "characters" if kind == "string_too_long" else "items"
        return f"must have at most {ctx['max_length']} {unit}"
    if kind == "too_short":
        return f"must have at least {ctx['min_length']} items"
    if kind == "greater_than_equal":
        return f"must be {ctx['ge']} or more"
    return _MESSAGES.get(kind, error["msg"])


def _check_image(name: str, data: bytes, problems: list[Problem]) -> None:
    location = quoted(name)
    suffix = Path(name).suffix.lower()
    if suffix not in IMAGE_SUFFIXES:
        problems.append(Problem(location, "assets/ holds PNG and JPEG images only"))
    elif len(data) > MAX_IMAGE_BYTES:
        problems.append(Problem(location, f"is {len(data)} bytes, an image is at most {MAX_IMAGE_BYTES}"))
    elif not data.startswith(SIGNATURES[suffix]):
        kind = "PNG" if suffix == ".png" else "JPEG"
        problems.append(Problem(location, f"is not a {kind} image: its content does not match its name"))
