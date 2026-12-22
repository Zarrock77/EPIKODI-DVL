"""Pack an extension into its .dvlx file, checked as the daemon checks it before an installation.

    uv run python scripts/pack_extension.py ../extensions/examples/watched-today
    uv run python scripts/pack_extension.py ../../my-extension --target ~/Downloads

The folder holds manifest.json (docs/extensions/package-format.md). All its files go into the package,
except the hidden ones (.git, .vscode) and other packages. The SDK, extensions/sdk/dvl.ts, is added at
the root when the folder has no dvl.ts. A link that leads out of the folder (or a Windows junction) is
refused: it would put a file of the disk into the package. When something is wrong, every problem is
printed and no file is written.
"""

import argparse
import shutil
import sys
import tempfile
import zipfile
from pathlib import Path

from mediad.extensions.package import PackageError, validate_package

SDK = Path(__file__).resolve().parents[2] / "extensions" / "sdk" / "dvl.ts"
SUFFIX = ".dvlx"


class OutsideFolder(Exception):
    """Files of the folder that lead out of it, through a link or a junction."""


def package_files(folder: Path) -> dict[str, bytes]:
    """What the package of the extension in `folder` holds, by path in the package. OutsideFolder names
    the files that would be read from out of `folder`."""
    names = {path.relative_to(folder): path for path in sorted(folder.rglob("*")) if path.is_file()}
    kept = {
        name: path
        for name, path in names.items()
        if name.suffix != SUFFIX and not any(part.startswith(".") for part in name.parts)
    }
    root = folder.resolve()
    if outside := [name.as_posix() for name, path in kept.items() if not path.resolve().is_relative_to(root)]:
        raise OutsideFolder(", ".join(outside))
    return {SDK.name: SDK.read_bytes()} | {name.as_posix(): path.read_bytes() for name, path in kept.items()}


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
    except OutsideFolder as e:
        sys.exit(f"{folder} holds links to files outside it, which would go into the package: {e}")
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
