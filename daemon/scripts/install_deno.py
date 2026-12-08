"""Download the pinned Deno runtime of the extensions: `uv run python scripts/install_deno.py [--target DIR]`.

It reads scripts/deno.toml, downloads the release zip of this OS and machine, checks its SHA-256,
and extracts `deno` (`deno.exe` on Windows) into daemon/bin/ (ignored by git), where the daemon finds
it in development (docs/daemon/extension-runtime.md). A binary already there at the pinned version
is kept. Standard library only.
"""

import argparse
import hashlib
import io
import platform
import subprocess
import sys
import tomllib
import urllib.request
import zipfile
from pathlib import Path

PIN = Path(__file__).with_name("deno.toml")
DEFAULT_TARGET = Path(__file__).resolve().parent.parent / "bin"
MAX_BYTES = 200 * 1024 * 1024  # the zip is about 43 MB: a bigger answer is not it


def asset_key() -> str:
    system = {"win32": "windows", "linux": "linux"}.get(sys.platform)
    machine = {"amd64": "x86_64", "x86_64": "x86_64", "aarch64": "aarch64", "arm64": "aarch64"}.get(
        platform.machine().lower()
    )
    if system is None or machine is None:
        sys.exit(f"no pinned Deno for {sys.platform} {platform.machine()}: add it to {PIN.name}")
    return f"{system}-{machine}"


def installed_version(binary: Path) -> str | None:
    try:
        out = subprocess.run([binary, "--version"], capture_output=True, text=True, timeout=30, check=True)
    except (OSError, subprocess.SubprocessError):
        return None
    return out.stdout.split()[1] if out.stdout.startswith("deno ") else None


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--target", type=Path, default=DEFAULT_TARGET, help="folder of the binary (daemon/bin)")
    target = parser.parse_args().target
    pin = tomllib.loads(PIN.read_text(encoding="utf-8"))
    asset = pin["assets"][asset_key()]
    binary = target / ("deno.exe" if sys.platform == "win32" else "deno")
    if installed_version(binary) == pin["version"]:
        print(f"Deno {pin['version']} already in {binary}")
        return 0
    url = pin["url"].format(version=pin["version"], file=asset["file"])
    print(f"downloading {url}")
    with urllib.request.urlopen(url, timeout=120) as response:
        if not response.url.startswith("https://"):
            sys.exit(f"redirected to {response.url}, not https")
        data = response.read(MAX_BYTES + 1)
    if len(data) > MAX_BYTES:
        sys.exit(f"{asset['file']} is larger than {MAX_BYTES} bytes")
    digest = hashlib.sha256(data).hexdigest()
    if digest != asset["sha256"]:
        sys.exit(f"{asset['file']}: SHA-256 {digest} is not the pinned {asset['sha256']}")
    target.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        part = binary.with_name(binary.name + ".part")
        part.write_bytes(archive.read(binary.name))
    part.chmod(0o755)
    part.replace(binary)
    print(f"Deno {installed_version(binary)} installed in {binary}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
