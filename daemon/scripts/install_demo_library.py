"""Download the demo library (free media listed in demo_library.toml) and install it ready to scan.

    uv run python scripts/install_demo_library.py                 # into daemon/media-demo
    uv run python scripts/install_demo_library.py --reduced       # small subset (CI, quick tests)
    uv run python scripts/install_demo_library.py --target D:/demo

Each file is checked against its size and SHA-256 before it gets its installed name, so a run can
be repeated: it downloads only what is missing, partial or damaged. LICENCES.md, written in the
target, gives the title, author, licence and source of every item, podcast feeds included.
"""

import argparse
import hashlib
import sys
import tomllib
import urllib.request
from pathlib import Path

MANIFEST = Path(__file__).with_name("demo_library.toml")
DEFAULT_TARGET = Path(__file__).resolve().parent.parent / "media-demo"
LICENCE_FILE = "LICENCES.md"
USER_AGENT = "dvl-demo-library-install"  # some music hosts refuse urllib's default agent


def files(manifest: dict) -> list[dict]:
    """Every file to download: videos, their extra files (subtitles), then tracks."""
    result = []
    for video in manifest.get("video", []):
        result.append(video)
        for extra in video.get("extra", []):
            result.append({**extra, "id": f"{video['id']} ({extra['what']})", "reduced": video["reduced"]})
    return result + manifest.get("track", [])


def download(url: str, dest: Path, size: int) -> None:
    """Write `url` to `dest`; stops once more than `size` bytes came, so a bad mirror cannot fill the disk."""
    # shortcut: no resume of an interrupted .part and a 60 s stalled read fails the item, add a Range
    # resume if big files (Sintel, 1.18 GB) keep failing on slow mirrors.
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(request, timeout=60) as response, dest.open("wb") as out:
        if not response.url.startswith("https://"):  # the checksum guards the content, this the transport
            raise ValueError(f"redirected to {response.url}, not https")
        written = 0
        while chunk := response.read(1 << 20):
            written += len(chunk)
            if written > size:
                raise ValueError(f"more than the {size} bytes of the manifest")
            out.write(chunk)


_FORBIDDEN = set('<>:"\\|?*')  # not valid in a Windows name (docs/demo-library/manifest.md)


def install_path(target: Path, install: str) -> Path:
    """Where `install` goes in `target`; ValueError for a name that could land outside it or break on Windows."""
    parts = install.split("/")
    if (
        install.startswith("/")
        or _FORBIDDEN & set(install)
        or any(p in ("", ".", "..") or p.endswith((" ", ".")) for p in parts)
    ):
        raise ValueError(f"install path {install!r} breaks the naming rules of the manifest")
    final = target.joinpath(*parts)
    if not final.resolve().is_relative_to(target.resolve()):
        raise ValueError(f"install path {install!r} leaves the library")
    return final


def problem(path: Path, item: dict) -> str | None:
    """Why the file at path is not the one of the manifest, or None when it is."""
    if not path.is_file():
        return "missing"
    if (size := path.stat().st_size) != item["size"]:
        return f"{size} bytes instead of {item['size']}"
    with path.open("rb") as f:
        if hashlib.file_digest(f, "sha256").hexdigest() != item["sha256"]:
            return "wrong SHA-256"
    return None


def install(item: dict, target: Path) -> bool:
    """Install one file; False when it was already there. Raises when the download is wrong."""
    final = install_path(target, item["install"])
    if problem(final, item) is None:
        return False
    final.parent.mkdir(parents=True, exist_ok=True)
    partial = final.with_name(final.name + ".part")
    try:
        download(item["url"], partial, item["size"])
    except BaseException:  # never leave a .part that the WebDAV demo server would serve
        partial.unlink(missing_ok=True)
        raise
    if error := problem(partial, item):
        partial.unlink()
        raise ValueError(f"downloaded file rejected ({error}), not installed")
    partial.replace(final)
    return True


def licences(manifest: dict, selected: list[dict]) -> str:
    def line(title: str, by: str, item: dict) -> str:
        licence = f"[{item['licence']}]({item.get('licence_url', item['licence_source'])})"
        checked = f"checked at <{item['licence_source']}>"
        return f"- **{title}**, {by}. Licence: {licence}, {checked}. Source: <{item['source']}>"

    ids = {item["id"] for item in selected}
    videos = [v for v in manifest.get("video", []) if v["id"] in ids]
    tracks = [t for t in manifest.get("track", []) if t["id"] in ids]
    out = ["# Licences of the demo library", "", "Every item below is free media; credit it as its licence asks.", ""]
    out += ["## Videos", ""]
    out += [line(f"{v['title']} ({v['year']})", v["author"], v) for v in videos]
    out += ["", "## Music", ""]
    out += [line(t["title"], f"{t['artist']}, album {t['album']}", t) for t in tracks]
    out += ["", "## Podcasts", "", "Feeds, not files: nothing is downloaded, subscribe in the app.", ""]
    out += [line(p["title"], p["author"], p) + f". Feed: <{p['feed']}>" for p in manifest.get("podcast", [])]
    return "\n".join(out) + "\n"


def megabytes(items: list[dict]) -> str:
    return f"{sum(item['size'] for item in items) / 1e6:.0f} MB"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--target", type=Path, default=DEFAULT_TARGET, help="library folder (default: %(default)s)")
    parser.add_argument("--reduced", action="store_true", help="only the items marked reduced (CI, quick tests)")
    args = parser.parse_args(argv)
    for stream in (sys.stdout, sys.stderr):  # a name the console cannot show must not fail its item
        stream.reconfigure(errors="replace")

    manifest = tomllib.loads(MANIFEST.read_text(encoding="utf-8"))
    every = files(manifest)
    selected = [item for item in every if item["reduced"]] if args.reduced else every
    print(f"{len(selected)} files, {megabytes(selected)} (full library {megabytes(every)}) into {args.target}")

    downloaded, failed = 0, []
    for item in selected:
        try:
            if install(item, args.target):
                downloaded += 1
                print(f"  downloaded  {item['install']}")
        except Exception as error:  # one bad item (network, checksum, disk) must not stop the others
            failed.append(item["id"])
            print(f"  FAILED      {item['install']}: {error}", file=sys.stderr)

    present = len(selected) - downloaded - len(failed)
    # demo_webdav.py reads LICENCES.md as "a real library is installed": not written when nothing is
    if downloaded or present:
        (args.target / LICENCE_FILE).write_text(licences(manifest, selected), encoding="utf-8")
    print(f"Done: {downloaded} downloaded, {present} already present, {len(failed)} failed. Licences: {LICENCE_FILE}")
    if failed:
        print("Failed: " + ", ".join(failed) + ". Run the command again to retry them.", file=sys.stderr)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
