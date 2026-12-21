"""Parental control (#131): what a child profile may see, and the code that protects it.

The rules are in docs/daemon/profiles.md. The filter is the SQL conditions below, which every query that
gives content must use (the `*_allowed` functions): they read the active profile themselves, so a query
cannot use the rating of another one. For an adult profile, or before the TV chose one, they are always true.

The code is never stored nor logged: only its hash is.
"""

import hashlib
import secrets
import sqlite3
from pathlib import Path
from urllib.parse import unquote

# The maximum ratings a child profile can have: the ones of the catalogue below 18 (library/tmdb.py).
MAX_AGE_RATINGS = (0, 10, 12, 16)
_SALT_BYTES = 16

# The maximum rating of the active profile; NULL when it is not a child profile.
_MAXIMUM = "(SELECT p.max_age_rating FROM active_profile a JOIN profile p ON p.id = a.profile_id WHERE p.is_child = 1)"


def rating_allowed(rating: str) -> str:
    """SQL condition: the active profile may see a movie or a series of this `rating` (a column).

    Without a rating (NULL) the comparison is NULL, so not true: hidden from a child profile.
    """
    return f"({_MAXIMUM} IS NULL OR {rating} <= {_MAXIMUM})"


def media_allowed(media_id: str) -> str:
    """SQL condition: the active profile may see this file (a column holding a `media.id`).

    A movie by its rating, an episode by the one of its series, a track always. A video that was not
    recognised is none of them: hidden from a child profile.
    """
    return (
        f"({_MAXIMUM} IS NULL "
        f"OR EXISTS (SELECT 1 FROM track WHERE track.media_id = {media_id}) "
        f"OR EXISTS (SELECT 1 FROM movie WHERE movie.media_id = {media_id} AND movie.age_rating <= {_MAXIMUM}) "
        "OR EXISTS (SELECT 1 FROM episode JOIN season ON season.id = episode.season_id "
        "JOIN series ON series.id = season.series_id "
        f"WHERE episode.media_id = {media_id} AND series.age_rating <= {_MAXIMUM}))"
    )


def image_allowed(image_id: str) -> str:
    """SQL condition: the active profile may see this image (a column holding an `image.id`): something it
    may see shows it. An album cover always is; an image nothing uses any more is hidden from a child."""
    return (
        f"({_MAXIMUM} IS NULL "
        f"OR EXISTS (SELECT 1 FROM album WHERE cover_image_id = {image_id}) "
        f"OR EXISTS (SELECT 1 FROM movie WHERE {image_id} IN (poster_image_id, backdrop_image_id) "
        f"AND age_rating <= {_MAXIMUM}) "
        f"OR EXISTS (SELECT 1 FROM series WHERE {image_id} IN (poster_image_id, backdrop_image_id) "
        f"AND age_rating <= {_MAXIMUM}) "
        "OR EXISTS (SELECT 1 FROM season JOIN series ON series.id = season.series_id "
        f"WHERE season.poster_image_id = {image_id} AND series.age_rating <= {_MAXIMUM}))"
    )


def path_allowed(db: sqlite3.Connection, source_id: str, path: str) -> bool:
    """Whether the active profile may stream the file at `path` of a source: a video, a track, or a subtitle
    file, which follows its video. A child profile only gets files of the index, by their exact path."""
    (allowed,) = db.execute(
        f"SELECT {_MAXIMUM} IS NULL "
        f"OR EXISTS (SELECT 1 FROM media m WHERE m.source_id = :source AND m.path = :path AND {media_allowed('m.id')}) "
        "OR EXISTS (SELECT 1 FROM subtitle f JOIN media m ON m.id = f.media_id "
        f"WHERE m.source_id = :source AND f.path = :path AND {media_allowed('m.id')})",
        {"source": source_id, "path": path},
    ).fetchone()
    return bool(allowed)


def location_allowed(db: sqlite3.Connection, url: str) -> bool:
    """Whether the active profile may play `url`, what a play command gives the player: any URL or file path for an
    adult. A child profile only gets the files `path_allowed` gives it, by their real location: the folder or the
    address of a source, then the path of the index; and the videos of an extension it may see, by their exact
    address. Any other spelling, scheme or host is refused."""
    if db.execute(f"SELECT {_MAXIMUM} IS NULL").fetchone()[0]:
        return True
    # A video of an extension (#463) is played from the address it gave, written as it is in the index.
    if db.execute(
        f"SELECT 1 FROM media m WHERE m.url = ? AND m.status = 'ok' AND {media_allowed('m.id')}", (url,)
    ).fetchone():
        return True
    for source_id, kind, root in db.execute("SELECT id, kind, url FROM source").fetchall():
        if kind == "local":
            try:
                path = "/" + Path(url).relative_to(root).as_posix()
            except ValueError:  # not in this folder
                continue
        else:
            base = root.rstrip("/")
            rest = url.removeprefix(base)
            # The path must start here, or the host is another one; a query or a fragment is not in the path.
            if rest == url or not rest.startswith("/") or "?" in rest or "#" in rest:
                continue
            path = unquote(rest)
        if path_allowed(db, source_id, path):
            return True
    return False


def _scrypt(pin: str, salt: bytes) -> bytes:
    # About 16 MB and 50 to 200 ms per try: slow on purpose, a code of 4 digits has only 10,000 values.
    return hashlib.scrypt(pin.encode(), salt=salt, n=2**14, r=8, p=1, dklen=32)


def hash_pin(pin: str) -> bytes:
    """What `profile.pin_hash` holds: a random salt, then the hash of the code with it."""
    salt = secrets.token_bytes(_SALT_BYTES)
    return salt + _scrypt(pin, salt)


def pin_matches(pin: str, pin_hash: bytes) -> bool:
    return secrets.compare_digest(_scrypt(pin, pin_hash[:_SALT_BYTES]), pin_hash[_SALT_BYTES:])


def valid_pin(pin: str) -> bool:
    return len(pin) == 4 and pin.isascii() and pin.isdigit()


def replace_pin(db: sqlite3.Connection, name: str, pin: str) -> bool:
    """Give the child profile called `name` a new code, the old one being forgotten. False: no such child."""
    changed = db.execute("UPDATE profile SET pin_hash = ? WHERE name = ? AND is_child = 1", (hash_pin(pin), name))
    return changed.rowcount == 1
