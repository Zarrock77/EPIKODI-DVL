"""Profile routes (ADR 0003): list, create, rename or change the avatar, delete, the active profile;
and the avatars.

A phone may read the profiles, the active profile and the avatars; creating, changing, deleting and
activating a profile is for the TV (local token). There is always at least one profile: the
migration creates the first, and the last one cannot be deleted. Deleting a profile deletes its data
(foreign keys `ON DELETE CASCADE`).

One profile is active for every client (#300): per-profile routes read it with `active_profile_id`,
so a phone never sends a profile id. The routes are `async def` without any `await`: each one runs
whole on the event loop, so the transaction of a deletion never mixes with another profile request.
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


def active_profile_id(db: sqlite3.Connection) -> int:
    """The active profile, for a per-profile route; `409` `no_active_profile` before the TV chose one."""
    (profile_id,) = db.execute("SELECT profile_id FROM active_profile").fetchone()
    if profile_id is None:
        raise ApiError(409, "no profile is active yet: choose one on the TV", "no_active_profile")
    return profile_id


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
    async def list_profiles() -> ProfileList:
        rows = db.execute("SELECT id, name, avatar, created_at FROM profile ORDER BY id").fetchall()
        return ProfileList(items=[_as_profile(row) for row in rows])

    @app.get("/profiles/active", **read)
    async def active_profile() -> Profile:
        return profile(active_profile_id(db))

    @app.post("/profiles/{profile_id}/activate", **write)
    async def activate_profile(profile_id: int) -> Profile:
        chosen = profile(profile_id)
        db.execute("UPDATE active_profile SET profile_id = ?", (profile_id,))
        # shortcut: the profile.changed event and the profile_id of the snapshot wait for /ws/events
        # (#261, pull request #331).
        return chosen

    @app.post("/profiles", status_code=201, **write)
    async def create_profile(body: ProfileIn) -> Profile:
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
    async def change_profile(profile_id: int, body: ProfileIn) -> Profile:
        profile(profile_id)
        _check_avatar(body.avatar)
        try:
            db.execute("UPDATE profile SET name = ?, avatar = ? WHERE id = ?", (body.name, body.avatar, profile_id))
        except sqlite3.IntegrityError as exc:
            raise _name_taken() from exc
        return profile(profile_id)

    @app.delete("/profiles/{profile_id}", status_code=204, **write)
    async def delete_profile(profile_id: int) -> Response:
        profile(profile_id)
        db.execute("BEGIN")
        try:
            (was_active,) = db.execute("SELECT profile_id IS ? FROM active_profile", (profile_id,)).fetchone()
            deleted = db.execute(
                "DELETE FROM profile WHERE id = ? AND (SELECT count(*) FROM profile) > 1", (profile_id,)
            ).rowcount
            if deleted and was_active:  # the oldest remaining profile takes over
                db.execute("UPDATE active_profile SET profile_id = (SELECT min(id) FROM profile)")
            db.execute("COMMIT")
        except BaseException:
            db.execute("ROLLBACK")
            raise
        if not deleted:
            raise ApiError(409, "the last profile cannot be deleted", "last_profile")
        return Response(status_code=204)

    @app.get("/avatars", **read)
    async def list_avatars() -> AvatarList:
        return AvatarList(
            items=[Avatar(name=name, label=label, url=_avatar_url(name)) for name, label in AVATARS.items()]
        )

    @app.get(
        "/avatars/{name}",
        response_class=FileResponse,
        responses={200: {"content": {"image/svg+xml": {}}}},
        **read,
    )
    async def avatar_image(name: str) -> FileResponse:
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
