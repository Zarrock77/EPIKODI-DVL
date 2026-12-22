"""Package the daemon as a single executable: `uv run python scripts/build_exe.py`.

The result is dist/mediad(.exe); build on each target OS, PyInstaller does not cross-compile.

`BUNDLED_TMDB_TOKEN`, when set, is the TMDB token of the project that the executable ships (ADR 0010);
the packaging workflow sets it from a GitHub secret. `TMDB_READ_TOKEN` is never read here, so a personal
token set for development is not shipped by mistake. Without it the build works, with no token inside.
"""

import os
from pathlib import Path

import PyInstaller.__main__

from mediad.config import BUNDLED_TMDB_TOKEN

root = Path(__file__).resolve().parent.parent
work = root / "build"  # ignored by git
token = os.environ.get("BUNDLED_TMDB_TOKEN", "").strip()
token_file = work / BUNDLED_TMDB_TOKEN.name
shipped: list[str] = []
if token:
    work.mkdir(exist_ok=True)
    token_file.write_text(token, encoding="utf-8")
    # Next to mediad/config.py inside the executable, where `load` looks for it.
    shipped = ["--add-data", f"{token_file}{os.pathsep}mediad"]
    print("build_exe: the TMDB token of BUNDLED_TMDB_TOKEN is included", flush=True)
else:
    print("build_exe: no TMDB token included (BUNDLED_TMDB_TOKEN is not set)", flush=True)
try:
    PyInstaller.__main__.run(
        [
            str(root / "mediad" / "__main__.py"),
            "--name",
            "mediad",
            "--onefile",
            "--paths",
            str(root),
            # Imported lazily by uvicorn or zeroconf, so the static analysis misses them.
            "--collect-submodules",
            "uvicorn",
            "--collect-submodules",
            "zeroconf",
            # The SQL migrations are read from the package folder at startup (mediad/db.py).
            "--add-data",
            f"{root / 'mediad' / 'migrations'}{os.pathsep}mediad/migrations",
            # The avatar images are served from the package folder (mediad/profiles/__init__.py).
            "--add-data",
            f"{root / 'mediad' / 'profiles' / 'avatars'}{os.pathsep}mediad/profiles/avatars",
            *shipped,
            "--distpath",
            str(root / "dist"),
            "--workpath",
            str(work),
            "--specpath",
            str(work),
            "--noconfirm",
        ]
    )
finally:
    # No plain copy left behind: only the executable and the work files of PyInstaller (ignored) hold it.
    token_file.unlink(missing_ok=True)
