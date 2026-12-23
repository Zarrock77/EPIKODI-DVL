"""Pack an extension into its .dvlx file, checked as the daemon checks it before an installation.

    uv run python scripts/pack_extension.py ../extensions/examples/watched-today
    uv run python scripts/pack_extension.py ../../my-extension --target ~/Downloads

The folder holds manifest.json (docs/extensions/package-format.md). All its files go into the package,
except the hidden ones (.git, .vscode) and other packages. The SDK, extensions/sdk/dvl.ts, is added at
the root when the folder has no dvl.ts. A link to a file of the folder is packed as that file; any other
link (or Windows junction) is refused: it would put files of the disk into the package, or leave some out
without a word. When something is wrong, every problem is printed and no file is written.
"""

import argparse
import shutil
import sys
import tempfile
import zipfile
from collections.abc import Iterator
from pathlib import Path

from mediad.extensions.package import PackageError, validate_package

SDK = Path(__file__).resolve().parents[2] / "extensions" / "sdk" / "dvl.ts"
SUFFIX = ".dvlx"


class RefusedLinks(Exception):
    """Links of the folder that do not lead to one of its files."""


def _is_link(path: Path) -> bool:
    return path.is_symlink() or path.is_junction()


def _entries(folder: Path) -> Iterator[Path]:
    """The files and the links under `folder`, without the hidden ones and the packages. A link is not
    followed: rglob goes into a junction (without end when it leads to a parent), not into a symbolic link."""
    for path in sorted(folder.iterdir()):
        if path.name.startswith("."):
            continue
        if path.is_dir() and not _is_link(path):
            yield from _entries(path)
        elif path.suffix != SUFFIX:
            yield path


def package_files(folder: Path) -> dict[str, bytes]:
    """What the package of the extension in `folder` holds, by path in the package. RefusedLinks names the
    links to a folder, to a file out of `folder` or to nothing."""
    entries = {path.relative_to(folder).as_posix(): path for path in _entries(folder)}
    root = folder.resolve()
    if refused := [
        name
        for name, path in entries.items()
        if _is_link(path) and not (path.is_file() and path.resolve().is_relative_to(root))
    ]:
        raise RefusedLinks(", ".join(refused))
    return {SDK.name: SDK.read_bytes()} | {name: path.read_bytes() for name, path in entries.items()}


def write_package(path: Path, files: dict[str, bytes]) -> Path:
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as archive:
        for name, data in files.items():
            archive.writestr(name, data)
    return path


def main() -> None:
    parser = argparse.ArgumentParser(description="Pack an extension into its .dvlx file.")
    parser.add_argument("folder", type=Path, help="the extension: the folder that holds manifest.json")
    parser.add_argument("--target", type=Path, help="where to write the package (default: next to the extension)")
    args = parser.parse_args()
    folder = args.folder.expanduser().resolve()
    target = args.target.expanduser().resolve() if args.target else folder.parent
    for path in (folder, target):
        if not path.is_dir():
            sys.exit(f"{path} is not a folder")
    # Before any file is read: a wrong folder (the home folder, a parent) is said at once.
    if not (folder / "manifest.json").is_file():
        sys.exit(f"{folder} holds no manifest.json: give the folder of the extension")
    try:
        files = package_files(folder)
    except RefusedLinks as e:
        sys.exit(f"{folder} holds links that do not lead to one of its files: {e}. Copy the files in their place")
    with tempfile.TemporaryDirectory() as tmp:
        package = write_package(Path(tmp) / f"{folder.name}{SUFFIX}", files)
        try:
            manifest = validate_package(package)
        except PackageError as e:
            sys.exit(f"{folder} is not a valid extension:\n{e}")
        written = shutil.copy(package, target)
    print(f"{manifest.id} {manifest.version} is packed in {written}")


if __name__ == "__main__":
    main()
