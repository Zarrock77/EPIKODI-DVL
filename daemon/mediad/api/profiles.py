"""Profile routes (ADR 0003): list, create, rename or change the avatar, delete; and the avatars.

A phone may read the profiles and the avatars; creating, changing and deleting a profile is for the
TV (local token). There is always at least one profile: the migration creates the first, and the
last one cannot be deleted. Deleting a profile deletes its data (foreign keys `ON DELETE CASCADE`).
"""

import sqlite3
from collections.abc import Callable
from datetime import UTC, datetime
from typing import Annotated

from fastapi import Depends, FastAPI, HTTPException, Response
from fastapi.responses import FileResponse
from pydantic import BaseModel, StringConstraints

from ..profiles import AVATAR_FOLDER, AVATARS
from .errors import ApiError

NAME_MAX_LENGTH = 30
# Spaces around the name are dropped; uniqueness ignores the case (column COLLATE NOCASE).
Name = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=NAME_MAX_LENGTH)]


class Profile(BaseModel):
    id: int
    name: str
    avatar: str | None  # null: the client shows the initial of the name
    avatar_url: str | None
    created_at: str


class ProfileList(BaseModel):
    items: list[Profile]


class ProfileIn(BaseModel):
    """What the user chooses, on a creation and on a change alike: a change sends both fields, as the
    generated clients always do, so a missing field and `null` cannot mean two things."""

    name: Name
    avatar: str | None = None  # null: the initial of the name


class Avatar(BaseModel):
    name: str
    label: str  # spoken name, for the screen reader
    url: str


class AvatarList(BaseModel):
    items: list[Avatar]


def _avatar_url(avatar: str) -> str:
    return f"/avatars/{avatar}"


def _check_avatar(avatar: str | None) -> None:
    if avatar is not None and avatar not in AVATARS:
        raise ApiError(400, "unknown avatar: use a name from GET /avatars", "unknown_avatar")


def _name_taken() -> ApiError:
    return ApiError(409, "another profile already has this name", "name_taken")


def add_profile_routes(
    app: FastAPI,
    db: sqlite3.Connection,
    any_token: Callable,
    local_only: Callable,
) -> None:
    read = {"dependencies": [Depends(any_token)], "tags": ["profiles"]}
    write = {"dependencies": [Depends(local_only)], "tags": ["profiles"]}

    def profile(profile_id: int) -> Profile:
        row = db.execute("SELECT id, name, avatar, created_at FROM profile WHERE id = ?", (profile_id,)).fetchone()
        if row is None:
            raise HTTPException(404, "no such profile")
        return _as_profile(row)

    @app.get("/profiles", **read)
    def list_profiles() -> ProfileList:
        rows = db.execute("SELECT id, name, avatar, created_at FROM profile ORDER BY id").fetchall()
        return ProfileList(items=[_as_profile(row) for row in rows])

    @app.post("/profiles", status_code=201, **write)
    def create_profile(body: ProfileIn) -> Profile:
        _check_avatar(body.avatar)
        created_at = datetime.now(UTC).isoformat(timespec="seconds")
        try:
            cursor = db.execute(
                "INSERT INTO profile (name, avatar, created_at) VALUES (?, ?, ?)",
                (body.name, body.avatar, created_at),
            )
        except sqlite3.IntegrityError as exc:  # the only constraint a valid body can break
            raise _name_taken() from exc
        return profile(cursor.lastrowid)

    @app.patch("/profiles/{profile_id}", **write)
    def change_profile(profile_id: int, body: ProfileIn) -> Profile:
        profile(profile_id)
        _check_avatar(body.avatar)
        try:
            db.execute("UPDATE profile SET name = ?, avatar = ? WHERE id = ?", (body.name, body.avatar, profile_id))
        except sqlite3.IntegrityError as exc:
            raise _name_taken() from exc
        return profile(profile_id)

    @app.delete("/profiles/{profile_id}", status_code=204, **write)
    def delete_profile(profile_id: int) -> Response:
        profile(profile_id)
        # One statement, so two deletions at the same time cannot remove the last two profiles.
        deleted = db.execute(
            "DELETE FROM profile WHERE id = ? AND (SELECT count(*) FROM profile) > 1", (profile_id,)
        ).rowcount
        if not deleted:
            raise ApiError(409, "the last profile cannot be deleted", "last_profile")
        return Response(status_code=204)

    @app.get("/avatars", **read)
    def list_avatars() -> AvatarList:
        return AvatarList(
            items=[Avatar(name=name, label=label, url=_avatar_url(name)) for name, label in AVATARS.items()]
        )

    @app.get(
        "/avatars/{name}",
        response_class=FileResponse,
        responses={200: {"content": {"image/svg+xml": {}}}},
        **read,
    )
    def avatar_image(name: str) -> FileResponse:
        if name not in AVATARS:  # also keeps the path inside the avatar folder
            raise HTTPException(404, "no such avatar")
        return FileResponse(
            AVATAR_FOLDER / f"{name}.svg",
            media_type="image/svg+xml",
            headers={"Cache-Control": "private, max-age=604800"},
        )


def _as_profile(row: tuple) -> Profile:
    profile_id, name, avatar, created_at = row
    return Profile(
        id=profile_id,
        name=name,
        avatar=avatar,
        avatar_url=None if avatar is None else _avatar_url(avatar),
        created_at=created_at,
    )
