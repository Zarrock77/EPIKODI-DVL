"""Serve a small fake media library over WebDAV, to try the daemon and the apps without a NAS.

    uv run python scripts/demo_webdav.py        # then add http://127.0.0.1:8080/media as a source

The files are EMPTY (names only), so they can be listed and recognized but not played. A real
video dropped in the root (e.g. media-demo/Films/big.mkv) is served as-is: starting the server
only creates the missing names and never truncates an existing file. Issue #22 uses this to
stream a file of 1 GB or more. The real demo library with free media and licenses is a separate issue (S1-13).
Anonymous and local only: never expose this server.
"""

import argparse
from pathlib import Path

from cheroot import wsgi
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
    "Series/Demo Show/Demo.Show.S01E01.mkv",
    "Series/Demo Show/Demo.Show.S01E02.mkv",
    "Series/Demo Show/Demo Show 1x03.mkv",
    "Series/Demo Show/notes.txt",
]


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--port", type=int, default=8080)
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parent.parent / "media-demo")
    args = parser.parse_args()

    for name in FILES:
        path = args.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.touch()

    app = WsgiDAVApp(
        {
            "provider_mapping": {"/media": str(args.root)},
            "simple_dc": {"user_mapping": {"*": True}},
            "verbose": 1,
        }
    )
    server = wsgi.Server(("127.0.0.1", args.port), app)
    print(f"Demo library: {args.root}\nWebDAV source URL: http://127.0.0.1:{args.port}/media\nCtrl+C to stop.")
    try:
        server.start()
    except KeyboardInterrupt:
        server.stop()


if __name__ == "__main__":
    main()
