"""Serve a small fake media library over WebDAV, to try the daemon and the apps without a NAS.

    uv run python scripts/demo_webdav.py        # then add http://127.0.0.1:8080/media as a source

The files are EMPTY (names only), so they can be listed and recognized but not played. A real
video dropped in the root (e.g. media-demo/Films/big.mkv) is served as-is: starting the server
only creates the missing names and never truncates an existing file. Issue #22 uses this to
stream a file of 1 GB or more. Once scripts/install_demo_library.py has installed the real demo
library in the root (it writes LICENCES.md there), no empty name is created: the real media is served.

Anonymous by default. With DEMO_SHARE_USER and DEMO_SHARE_PASSWORD set, it asks for that login, like a
NAS. --read-only refuses every write and creates no empty name: the container of compose.yaml uses it.
Demo only: never expose this server outside the machine.
"""

import argparse
import os
from pathlib import Path

from cheroot import wsgi
from wsgidav.fs_dav_provider import FilesystemProvider
from wsgidav.wsgidav_app import WsgiDAVApp

# Names of freely licensed films (Blender Foundation) and public domain titles, plus a few badly
# formatted names on purpose, to exercise recognition.
FILES = [
    "Films/Big.Buck.Bunny.2008.1080p.mkv",
    "Films/Sintel (2010).mkv",
    "Films/tears_of_steel_2012_720p.webm",
    "Films/Elephants.Dream.2006.mp4",
    "Films/Cosmos.Laundromat.2015.mkv",
    "Films/Spring.mp4",  # no year
    "Films/Night of the Living Dead 1968.avi",
    "Films/sintel.2010.4k.mkv",  # same film as above, other spelling
    "Films/Caminandes.Llama.Drama.2013.mkv",
    "Films/Glass Half (2015).mp4",
    "Films/Agent.327.Operation.Barbershop.2017.mkv",
    "Films/Hero.2018.1080p.mkv",
    "Films/Coffee Run (2020).mkv",
    "Films/Sprite.Fright.2021.mkv",
    "Films/Charge.2022.webm",
    "Films/Wing.It.2023.mkv",
    "Films/Nosferatu.1922.mkv",
    "Films/The General (1926).mp4",
    "Films/sherlock_jr_1924.avi",
    "Films/The.Kid.1921.mkv",  # 20 films: the list of the screen reader check (issue #9)
    "Series/Demo Show/Demo.Show.S01E01.mkv",
    "Series/Demo Show/Demo.Show.S01E02.mkv",
    "Series/Demo Show/Demo Show 1x03.mkv",
    "Series/Demo Show/notes.txt",
]


def create_empty_files(root: Path) -> None:
    """Create the missing empty names, unless root holds the library of install_demo_library.py."""
    if (root / "LICENCES.md").exists():
        return
    for name in FILES:
        path = root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.touch()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=8080)
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parent.parent / "media-demo")
    parser.add_argument("--read-only", action="store_true", help="refuse every write, create no empty name")
    args = parser.parse_args()

    user, password = os.environ.get("DEMO_SHARE_USER"), os.environ.get("DEMO_SHARE_PASSWORD")
    if bool(user) != bool(password):
        parser.error("set both DEMO_SHARE_USER and DEMO_SHARE_PASSWORD, or neither")
    if not args.read_only:
        create_empty_files(args.root)
    login = {"/media": {user: {"password": password}}} if user else {"*": True}

    app = WsgiDAVApp(
        {
            "provider_mapping": {"/media": FilesystemProvider(str(args.root), readonly=args.read_only)},
            "simple_dc": {"user_mapping": login},
            "verbose": 1,
        }
    )
    server = wsgi.Server((args.host, args.port), app)
    shown = "127.0.0.1" if args.host == "0.0.0.0" else args.host  # 0.0.0.0 listens everywhere but is no address
    print(f"Demo library: {args.root}\nWebDAV source URL: http://{shown}:{args.port}/media\nCtrl+C to stop.")
    try:
        server.start()
    except KeyboardInterrupt:
        server.stop()


if __name__ == "__main__":
    main()
