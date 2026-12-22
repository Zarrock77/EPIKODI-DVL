"""A small indexed library with a movie and a series for each age rating, for the parental control tests.

The files are real ones in a local folder, so the index, the subtitles, the music tags and the streams go
through the code of the daemon. TMDB is not asked: the ratings and the images are written in the database.
"""

import sqlite3
from contextlib import closing
from pathlib import Path

from audio_samples import JPEG, mp3
from authed import LOCAL, authed
from fastapi.testclient import TestClient

from mediad.api.app import create_app
from mediad.library.images import file_name, folder_of

# The age rating of each title: one movie and one series (« <title> Tales ») have it.
RATINGS = {"Meadow": 0, "River": 10, "Storm": 12, "Cellar": 16, "Abyss": 18, "Riddle": None}
UNKNOWN = "/Films/test5.mkv"  # a video no rule recognises: to review
SONG = "/Music/The Band/First Album/01 Song.mp3"
NOTES = "/Films/notes.txt"  # on the disk, not in the index
PIN = "2580"


def movie_path(title: str) -> str:
    return f"/Films/{title} (2001).mkv"


def episode_path(title: str) -> str:
    return f"/Series/{title} Tales/Season 1/{title} Tales S01E01.mkv"


def subtitle_path(video: str) -> str:
    return video.removesuffix(".mkv") + ".en.srt"


VIDEOS = [path(title) for title in RATINGS for path in (movie_path, episode_path)] + [UNKNOWN]


def allowed_titles(maximum: int | None) -> list[str]:
    """The titles a profile may see, in alphabetical order; None is an adult profile."""
    return sorted(t for t, age in RATINGS.items() if maximum is None or (age is not None and age <= maximum))


def build(tmp_path: Path) -> TestClient:
    """The daemon on that library, with the local token. Its profile 1 is an adult one, and active."""
    root = tmp_path / "library"
    for path in [*VIDEOS, *map(subtitle_path, VIDEOS), NOTES]:
        (root / path[1:]).parent.mkdir(parents=True, exist_ok=True)
        (root / path[1:]).write_bytes(path.encode())
    (root / SONG[1:]).parent.mkdir(parents=True)
    (root / SONG[1:]).write_bytes(mp3({"TIT2": "Song", "TPE1": "The Band", "TALB": "First Album"}, cover=JPEG))

    db_path = tmp_path / "data" / "mediad.db"
    client = authed(create_app(LOCAL, db_path=db_path))
    body = {"kind": "local", "url": str(root), "name": "Library", "content": "mixed"}
    assert client.post("/sources", json=body).status_code == 201  # indexed when it returns
    client.post("/profiles/1/activate")
    with closing(sqlite3.connect(db_path)) as db:
        for title, age in RATINGS.items():
            for table, name in (("movie", title), ("series", f"{title} Tales")):
                images = [add_image(db, db_path, f"{name}-{kind}.jpg") for kind in ("poster", "backdrop")]
                changed = db.execute(
                    f"UPDATE {table} SET age_rating = ?, poster_image_id = ?, backdrop_image_id = ? WHERE title = ?",
                    (age, *images, name),
                )
                assert changed.rowcount == 1, name
            db.execute(
                "UPDATE season SET poster_image_id = ? WHERE series_id = (SELECT id FROM series WHERE title = ?)",
                (add_image(db, db_path, f"{title}-season.jpg"), f"{title} Tales"),
            )
        db.commit()
    return client


def add_image(db: sqlite3.Connection, db_path: Path, name: str) -> int:
    """An image row with its file in the cache; the bytes are its name."""
    url = f"https://images.test/{name}"
    file = file_name(url)
    (folder_of(db_path) / file).write_bytes(name.encode())
    return db.execute(
        "INSERT INTO image (url, thumb_file, large_file, bytes, last_used_at) VALUES (?, ?, ?, 1, '') RETURNING id",
        (url, file, file),
    ).fetchone()[0]


def change(tmp_path: Path, sql: str, *params) -> None:
    """One change in the database of `build`, as another part of the daemon would make it."""
    with closing(sqlite3.connect(tmp_path / "data" / "mediad.db")) as db:
        db.execute(sql, params)
        db.commit()


def ids(tmp_path: Path, sql: str, *params) -> dict:
    """The rows (name, id) of a query on the database of `build`, as a dict."""
    with closing(sqlite3.connect(tmp_path / "data" / "mediad.db")) as db:
        return dict(db.execute(sql, params).fetchall())


def add_child(client: TestClient, maximum: int, name: str = "Tom") -> int:
    body = {"name": name, "is_child": True, "max_age_rating": maximum, "pin": PIN}
    created = client.post("/profiles", json=body)
    assert created.status_code == 201, created.text
    return created.json()["id"]


def watch_as_child(client: TestClient, maximum: int) -> int:
    """Make a new child profile active; its id."""
    child = add_child(client, maximum)
    assert client.post(f"/profiles/{child}/activate").status_code == 200
    return child
