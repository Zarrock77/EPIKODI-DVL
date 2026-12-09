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

from .manifest import ASSETS, IMAGE_SUFFIXES, MANIFEST, Manifest, quoted, shows_nothing, unsafe_character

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
MAX_PATH = 128  # characters of a path in the package, as for `entry` and `icon`
# zipfile bounds the output of the decompressor for deflate only: bzip2, LZMA and Zstandard would
# decompress a whole entry before its declared size is checked.
COMPRESSIONS = (zipfile.ZIP_STORED, zipfile.ZIP_DEFLATED)
SIGNATURES = {".png": b"\x89PNG\r\n\x1a\n", ".jpg": b"\xff\xd8\xff", ".jpeg": b"\xff\xd8\xff"}
_DRIVE = re.compile(r"[A-Za-z]:")
_REPARSE_POINT = 0x400  # MS-DOS attribute of a Windows symlink or junction
_WINDOWS_FORBIDDEN = set('<>:"|?*')  # also refused on Linux: a package behaves the same everywhere
_DEVICES = {"con", "prn", "aux", "nul", "conin$", "conout$"} | {
    f"{d}{n}" for d in ("com", "lpt") for n in [*"123456789", *"¹²³"]
}
# An 8.3 short name (MANIFE~1.JSO): on a drive that keeps them, Windows opens the long file it stands for.
# Refused like Git does for NTFS (core.protectNTFS): a tilde followed by a digit.
_SHORT_NAME = re.compile(r"~[0-9]")
# Anything zipfile raises on a damaged archive: a bad header, an unknown version, a name flagged UTF-8
# that is not, truncated compressed data.
_DAMAGED = (zipfile.BadZipFile, zlib.error, OSError, NotImplementedError, RuntimeError, ValueError, EOFError)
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
    except _DAMAGED:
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
        if name.startswith(ASSETS):  # `Assets/` was refused by `_name_problem`
            _check_image(name, data, problems)
    if problems:
        raise PackageError(problems)
    return manifest


def _name_problem(name: str) -> str | None:
    """Why the entry `name` could land outside the folder it is extracted to, or elsewhere than its
    name says on one of the systems DVL runs on (Windows rewrites some names), or None."""
    if "\\" in name:
        return "uses a backslash: package paths separate folders with /"
    if name.startswith("/") or _DRIVE.match(name):
        return "is an absolute path"
    if any(ord(c) < 32 or ord(c) == 127 for c in name):
        return "holds a control character"
    if unsafe_character(name):
        return "holds an invisible direction mark, a line separator or a hidden character"
    if any(map(shows_nothing, name)):  # "lib/x.ts" then a zero-width space looks like "lib/x.ts"
        return "holds a character that shows nothing (a zero-width space or a blank letter)"
    parts = name.removesuffix("/").split("/")
    if ".." in parts:
        return "goes outside the package (..)"
    if any(part in ("", ".") for part in parts):
        return "is not a clean path (empty or . part)"
    if len(name.removesuffix("/")) > MAX_PATH:
        return f"is longer than {MAX_PATH} characters"
    if any(_WINDOWS_FORBIDDEN & set(part) for part in parts):
        return 'holds a character Windows does not allow in a name: < > : " | ? *'
    if any(part[-1] in ". " for part in parts):
        return "ends a name with a dot or a space, which Windows removes"
    if any(_SHORT_NAME.search(part) for part in parts):
        return "looks like a Windows short name (NAME~1), which can stand for another file of the package"
    # "nul .ts" is the device too: Windows drops the spaces before the extension.
    if any(part.split(".")[0].rstrip(" ").casefold() in _DEVICES for part in parts):
        return "uses a name Windows reserves for a device (CON, PRN, AUX, NUL, CONIN$, COM1, LPT1...)"
    if parts[0] != "assets" and parts[0].casefold() == "assets" and (len(parts) > 1 or name.endswith("/")):
        return "the images folder must be named assets/, in lower case"
    return None


def _parent(name: str, depth: int) -> str:
    """The folder `depth` levels above `name`: ("lib/a/x.ts", 1) is "lib/a"."""
    return name.rsplit("/", depth)[0]


def _check_entries(entries: list[zipfile.ZipInfo], problems: list[Problem]) -> list[zipfile.ZipInfo]:
    """The file entries, once names, types and declared sizes are checked; directory entries are skipped."""
    if len(entries) > MAX_FILES:
        problems.append(Problem("package", f"holds {len(entries)} entries, the limit is {MAX_FILES}"))
        return []
    files, seen, total = [], set(), 0
    folders = {_parent(e.filename.casefold(), depth) for e in entries for depth in range(1, e.filename.count("/") + 1)}
    for entry in entries:
        # The name as written: on Windows zipfile has already turned a backslash into / in `filename`.
        location = quoted(entry.orig_filename)
        problem = _name_problem(entry.orig_filename)
        unix_type = stat.S_IFMT(entry.external_attr >> 16)
        if problem is None and (unix_type not in _UNIX_TYPES_ALLOWED or entry.external_attr & _REPARSE_POINT):
            problem = "is a link or a special file: a package holds plain files and folders only"
        if problem is None and entry.filename.casefold() in seen:
            problem = "appears twice in the package (names are compared without case)"
        if problem is None and not entry.is_dir() and entry.filename.casefold() in folders:
            problem = "is a file and also the folder of other entries"
        if problem is None and not entry.is_dir() and entry.compress_type not in COMPRESSIONS:
            problem = "uses an unsupported compression: use deflate (or no compression)"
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
        except _DAMAGED:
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
    except (ValueError, RecursionError):  # a number of thousands of digits, or objects nested too deep
        problems.append(Problem(MANIFEST, "is not valid JSON: a number is too long or the nesting too deep"))
        return None
    try:  # a lone surrogate (`"\ud800"`) is valid JSON but no text: it could be neither stored nor shown
        json.dumps(fields, ensure_ascii=False).encode()
    except (UnicodeEncodeError, RecursionError):
        problems.append(Problem(MANIFEST, "holds a text that is not valid Unicode (a lone surrogate)"))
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
    "finite_number": "must be a finite number",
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
