"""Profile routes (ADR 0003): list, create, rename or change the avatar, delete, the active profile,
the settings of a profile; and the avatars.

A phone may read the profiles, the active profile and the avatars; creating, changing, deleting and
activating a profile is for the TV (local token). There is always at least one profile: the
migration creates the first, and the last one cannot be deleted. Deleting a profile deletes its data
(foreign keys `ON DELETE CASCADE`).

One profile is active for every client (#300): per-profile routes read it with `active_profile_id`,
so a phone never sends a profile id. The routes are `async def` without any `await`: each one runs
whole on the event loop, so the transaction of a deletion never mixes with another profile request.
"""

import contextlib
import json
import re
import sqlite3
from collections.abc import Callable
from datetime import UTC, datetime
from typing import Annotated

from fastapi import Depends, FastAPI, HTTPException, Response
from fastapi.responses import FileResponse
from pydantic import AfterValidator, BaseModel, ConfigDict, Field, StringConstraints, ValidationError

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


# The themes the desktop app ships (apps/desktop/assets/themes/<id>.json, docs/desktop/themes.md).
# shortcut: a fixed list; themes shipped by an extension (#149) will have to be added to it.
THEMES = ("veillee", "repere")
_HEX_COLOR = re.compile(r"#[0-9A-F]{6}([0-9A-F]{2})?")


def _known_theme(theme: str) -> str:
    if theme not in THEMES:
        raise ValueError(f"unknown theme, expected one of {', '.join(THEMES)}")
    return theme


def _hex_color(color: str) -> str:
    if not _HEX_COLOR.fullmatch(color):
        raise ValueError("expected #RRGGBB or #RRGGBBAA, upper case")
    return color


Theme = Annotated[str, AfterValidator(_known_theme)]
HexColor = Annotated[str, AfterValidator(_hex_color)]
SubtitleSize = Annotated[int, Field(ge=50, le=200)]  # percent of the Subtitle style (ui-spec 4)
SubtitleDelay = Annotated[int, Field(ge=-60_000, le=60_000)]


class ProfileSettings(BaseModel):
    """The settings of a profile: a closed list, each key with its default. Adding a key is an
    additive change (ADR 0003, section 5)."""

    theme: Theme = "veillee"
    subtitle_size: SubtitleSize = 100
    subtitle_color: HexColor = "#FFFFFF"  # the Subtitle style of ui-spec 4: white
    subtitle_background: HexColor = "#000000C7"  # `scrim` of the default theme, black at 78 %
    subtitle_delay_ms: SubtitleDelay = 0


class ProfileSettingsChange(BaseModel):
    """A partial change: only the keys sent change, and `null` resets a key to its default. An unknown
    key is a `422`."""

    model_config = ConfigDict(extra="forbid")

    theme: Theme | None = None
    subtitle_size: SubtitleSize | None = None
    subtitle_color: HexColor | None = None
    subtitle_background: HexColor | None = None
    subtitle_delay_ms: SubtitleDelay | None = None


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
    publish: Callable[..., None],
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

    def settings_of(profile_id: int) -> ProfileSettings:
        # A key the model no longer has, or a value it no longer accepts (a theme removed, a range made
        # smaller, a value left by an older version), is ignored: that key keeps its default.
        rows = db.execute("SELECT key, value FROM profile_setting WHERE profile_id = ?", (profile_id,)).fetchall()
        stored = {}
        for key, value in rows:
            if key in ProfileSettings.model_fields:
                with contextlib.suppress(json.JSONDecodeError):
                    stored[key] = json.loads(value)
        try:
            return ProfileSettings(**stored)
        except ValidationError as exc:
            invalid = {error["loc"][0] for error in exc.errors()}
            return ProfileSettings(**{key: value for key, value in stored.items() if key not in invalid})

    @app.get("/profiles/{profile_id}/settings", **read)
    async def profile_settings(profile_id: int) -> ProfileSettings:
        profile(profile_id)
        return settings_of(profile_id)

    @app.patch("/profiles/{profile_id}/settings", **write)
    async def change_profile_settings(profile_id: int, body: ProfileSettingsChange) -> ProfileSettings:
        profile(profile_id)
        changes = body.model_dump(include=body.model_fields_set)
        db.execute("BEGIN")  # all the keys of the change, or none
        try:
            for key, value in changes.items():
                if value is None:
                    db.execute("DELETE FROM profile_setting WHERE profile_id = ? AND key = ?", (profile_id, key))
                else:
                    db.execute(
                        "INSERT INTO profile_setting (profile_id, key, value) VALUES (?, ?, ?) "
                        "ON CONFLICT (profile_id, key) DO UPDATE SET value = excluded.value",
                        (profile_id, key, json.dumps(value)),
                    )
            db.execute("COMMIT")
        except BaseException:
            db.execute("ROLLBACK")
            raise
        if changes:  # the TV applies a change made from another client
            publish("profile.settings_changed", profile_id=profile_id)
        return settings_of(profile_id)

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
