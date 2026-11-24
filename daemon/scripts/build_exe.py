"""Package the daemon as a single executable: `uv run python scripts/build_exe.py`.

The result is dist/mediad(.exe); build on each target OS, PyInstaller does not cross-compile.
"""

import os
from pathlib import Path

import PyInstaller.__main__

root = Path(__file__).resolve().parent.parent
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
        "--distpath",
        str(root / "dist"),
        "--workpath",
        str(root / "build"),
        "--specpath",
        str(root / "build"),
        "--noconfirm",
    ]
)
