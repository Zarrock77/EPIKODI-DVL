"""Package the daemon as a single executable: `uv run python scripts/build_exe.py`.

The result is dist/mediad(.exe); build on each target OS, PyInstaller does not cross-compile.
"""

from pathlib import Path

import PyInstaller.__main__

root = Path(__file__).resolve().parent.parent
PyInstaller.__main__.run(
    [
        str(root / "mediad" / "__main__.py"),
        "--name", "mediad",
        "--onefile",
        "--paths", str(root),
        # Imported lazily by uvicorn or zeroconf, so the static analysis misses them.
        "--collect-submodules", "uvicorn",
        "--collect-submodules", "zeroconf",
        "--distpath", str(root / "dist"),
        "--workpath", str(root / "build"),
        "--specpath", str(root / "build"),
        "--noconfirm",
    ]
)
