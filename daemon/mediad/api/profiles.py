"""Profile routes (ADR 0003): list, create, rename or change the avatar, delete, the active profile,
the settings of a profile; and the avatars.

A phone may read the profiles, the active profile and the avatars; creating, changing, deleting and
activating a profile is for the TV (local token). There is always at least one adult profile: the
migration creates the first, and the last one cannot be deleted or made a child. Deleting a profile
deletes its data (foreign keys `ON DELETE CASCADE`).

A child profile (#131) is protected by a code, sent in the header X-Profile-Pin: it is needed to leave
the profile, to change it and to delete it. While a child profile is active, no profile can be created,
changed or deleted.

One profile is active for every client (#300): per-profile routes read it with `active_profile_id`,
so a phone never sends a profile id. The routes are `async def` without any `await`: each one runs
whole on the event loop, so the transaction of a deletion never mixes with another profile request.
"""

import contextlib
import json
import logging
import re
import sqlite3
from collections.abc import Callable
from datetime import UTC, datetime
from typing import Annotated, Self

from fastapi import Depends, FastAPI, Header, HTTPException, Response
from fastapi.responses import FileResponse
from pydantic import (
    AfterValidator,
    BaseModel,
    ConfigDict,
    Field,
    SecretStr,
    StringConstraints,
    ValidationError,
    model_validator,
)

from ..profiles import AVATAR_FOLDER, AVATARS
from ..profiles.parental import MAX_AGE_RATINGS, hash_pin, pin_matches, valid_pin
from .attempts import AttemptLimit, TooManyAttempts
from .errors import ApiError

log = logging.getLogger("mediad.profiles")  # events only: never a code

PIN_MAX_FAILURES = 5  # wrong codes for one child profile before its code is blocked
PIN_BLOCK_TTL = 300  # seconds it stays blocked

NAME_MAX_LENGTH = 30
# Spaces around the name are dropped; uniqueness ignores the case (column COLLATE NOCASE).
Name = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=NAME_MAX_LENGTH)]


class Profile(BaseModel):
    id: int
    name: str
    avatar: str | None  # null: the client shows the initial of the name
    avatar_url: str | None
    created_at: str
    # Defaults: a client built later can read an older daemon, which had neither field.
    is_child: bool = False
    max_age_rating: int | None = None  # 0, 10, 12 or 16 for a child profile, null for an adult one


class ProfileList(BaseModel):
    items: list[Profile]


def _known_rating(rating: int) -> int:
    if rating not in MAX_AGE_RATINGS:
        raise ValueError(f"unknown maximum rating, expected one of {', '.join(map(str, MAX_AGE_RATINGS))}")
    return rating


def _four_digits(pin: SecretStr) -> SecretStr:
    if not valid_pin(pin.get_secret_value()):
        raise ValueError("the code must be 4 digits")
    return pin


class ProfileIn(BaseModel):
    """What the user chooses, on a creation and on a change alike: a change sends every field, as the
    generated clients always do, so a missing field and `null` cannot mean two things. The one
    exception is `pin`, which cannot be read back: `null` keeps the code a child profile has."""

    name: Name
    avatar: str | None = None  # null: the initial of the name
    is_child: bool = False
    max_age_rating: Annotated[int, AfterValidator(_known_rating)] | None = None
    pin: Annotated[SecretStr, AfterValidator(_four_digits)] | None = None  # its repr hides it from a log

    @model_validator(mode="after")
    def _child_fields(self) -> Self:
        if self.is_child and self.max_age_rating is None:
            raise ValueError("a child profile needs a maximum rating")
        if not self.is_child and (self.max_age_rating is not None or self.pin is not None):
            raise ValueError("only a child profile has a maximum rating and a code")
        return self


# The code of a child profile: a header, the same for every protected route (a DELETE has no body).
PinHeader = Annotated[str | None, Header(alias="X-Profile-Pin")]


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


def current_profile_id(db: sqlite3.Connection) -> int | None:
    """The active profile, None before the TV chose one."""
    return db.execute("SELECT profile_id FROM active_profile").fetchone()[0]


def active_profile_id(db: sqlite3.Connection) -> int:
    """The active profile, for a per-profile route; `409` `no_active_profile` before the TV chose one."""
    profile_id = current_profile_id(db)
    if profile_id is None:
        raise ApiError(409, "no profile is active yet: choose one on the TV", "no_active_profile")
    return profile_id


def add_profile_routes(
    app: FastAPI,
    db: sqlite3.Connection,
    any_token: Callable,
    local_only: Callable,
    publish: Callable[..., None],
    clock: Callable[[], float],
) -> None:
    read = {"dependencies": [Depends(any_token)], "tags": ["profiles"]}
    write = {"dependencies": [Depends(local_only)], "tags": ["profiles"]}

    attempts = AttemptLimit(PIN_MAX_FAILURES, PIN_BLOCK_TTL, clock)

    def profile(profile_id: int) -> Profile:
        row = db.execute(f"SELECT {_COLUMNS} FROM profile WHERE id = ?", (profile_id,)).fetchone()
        if row is None:
            raise HTTPException(404, "no such profile")
        return _as_profile(row)

    def pin_hash_of(profile_id: int) -> bytes:
        return db.execute("SELECT pin_hash FROM profile WHERE id = ?", (profile_id,)).fetchone()[0]

    def check_pin(child: Profile, pin: str | None) -> None:
        """Refuse the request unless `pin` is the code of `child`.

        shortcut: the hash runs on the event loop and holds the daemon for 50 to 200 ms. A blocked code is not
        hashed, so wrong codes cost at most 5 hashes per profile every 5 minutes, and only the TV can send them. In a
        thread, two requests would mix here: count the try before the `await`, and read the profiles again after.
        """
        if not pin:
            raise ApiError(403, "the code of this child profile is needed", "pin_required")
        try:
            attempts.check(child.id)
        except TooManyAttempts as exc:
            raise HTTPException(429, str(exc), headers={"Retry-After": str(exc.retry_after)}) from exc
        if not pin_matches(pin, pin_hash_of(child.id)):
            attempts.fail(child.id)
            log.warning("wrong code for the child profile %d", child.id)
            raise ApiError(403, "wrong code", "wrong_pin")
        attempts.clear(child.id)

    def refuse_to_a_child() -> None:
        """Creating, changing and deleting a profile wait until the parent left the child profile."""
        active_id = current_profile_id(db)
        if active_id is not None and profile(active_id).is_child:
            raise ApiError(403, "a child profile is active: leave it first", "child_profile_active")

    def has_other(profile_id: int, *, adult: bool) -> bool:
        where = "id <> ? AND is_child = 0" if adult else "id <> ?"
        return db.execute(f"SELECT 1 FROM profile WHERE {where}", (profile_id,)).fetchone() is not None

    @app.get("/profiles", **read)
    async def list_profiles() -> ProfileList:
        rows = db.execute(f"SELECT {_COLUMNS} FROM profile ORDER BY id").fetchall()
        return ProfileList(items=[_as_profile(row) for row in rows])

    @app.get("/profiles/active", **read)
    async def active_profile() -> Profile:
        return profile(active_profile_id(db))

    @app.post("/profiles/{profile_id}/activate", **write)
    async def activate_profile(profile_id: int, pin: PinHeader = None) -> Profile:
        """Make a profile active for every client. Leaving a child profile needs its code."""
        chosen = profile(profile_id)
        active_id = current_profile_id(db)
        if active_id == profile_id:  # nothing is left, so no code; nothing changed, so no event
            return chosen
        if active_id is not None and (active := profile(active_id)).is_child:
            check_pin(active, pin)
        db.execute("UPDATE active_profile SET profile_id = ?", (profile_id,))
        publish("profile.changed", profile_id=profile_id)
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
        refuse_to_a_child()
        _check_avatar(body.avatar)
        created_at = datetime.now(UTC).isoformat(timespec="seconds")
        try:
            cursor = db.execute(
                "INSERT INTO profile (name, avatar, is_child, max_age_rating, pin_hash, created_at) "
                "VALUES (?, ?, ?, ?, ?, ?)",
                (body.name, body.avatar, body.is_child, body.max_age_rating, _new_pin_hash(body), created_at),
            )
        except sqlite3.IntegrityError as exc:  # the only constraint a valid body can break
            raise _name_taken() from exc
        return profile(cursor.lastrowid)

    @app.patch("/profiles/{profile_id}", **write)
    async def change_profile(profile_id: int, body: ProfileIn, pin: PinHeader = None) -> Profile:
        """Change a profile. Changing a child profile needs its code; `pin` in the body is a new one."""
        before = profile(profile_id)
        refuse_to_a_child()
        if before.is_child:
            check_pin(before, pin)
        elif body.is_child and not has_other(profile_id, adult=True):
            raise ApiError(409, "the last adult profile cannot become a child profile", "last_adult_profile")
        _check_avatar(body.avatar)
        keeps_its_pin = before.is_child and body.is_child and body.pin is None
        pin_hash = pin_hash_of(profile_id) if keeps_its_pin else _new_pin_hash(body)
        try:
            db.execute(
                "UPDATE profile SET name = ?, avatar = ?, is_child = ?, max_age_rating = ?, pin_hash = ? WHERE id = ?",
                (body.name, body.avatar, body.is_child, body.max_age_rating, pin_hash, profile_id),
            )
        except sqlite3.IntegrityError as exc:
            raise _name_taken() from exc
        if current_profile_id(db) == profile_id:  # renamed, or now a child: the clients read it again
            publish("profile.changed", profile_id=profile_id)
        return profile(profile_id)

    @app.delete("/profiles/{profile_id}", status_code=204, **write)
    async def delete_profile(profile_id: int, pin: PinHeader = None) -> Response:
        """Delete a profile and its data. Deleting a child profile needs its code."""
        before = profile(profile_id)
        refuse_to_a_child()
        if before.is_child:
            check_pin(before, pin)
        elif not has_other(profile_id, adult=False):
            raise ApiError(409, "the last profile cannot be deleted", "last_profile")
        elif not has_other(profile_id, adult=True):
            raise ApiError(409, "the last adult profile cannot be deleted", "last_adult_profile")
        was_active = current_profile_id(db) == profile_id
        db.execute("BEGIN")
        try:
            db.execute("DELETE FROM profile WHERE id = ?", (profile_id,))
            if was_active:  # the oldest remaining profile takes over
                db.execute("UPDATE active_profile SET profile_id = (SELECT min(id) FROM profile)")
            db.execute("COMMIT")
        except BaseException:
            db.execute("ROLLBACK")
            raise
        if was_active:
            publish("profile.changed", profile_id=current_profile_id(db))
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


_COLUMNS = "id, name, avatar, created_at, is_child, max_age_rating"  # never pin_hash


def _as_profile(row: tuple) -> Profile:
    profile_id, name, avatar, created_at, is_child, max_age_rating = row
    return Profile(
        id=profile_id,
        name=name,
        avatar=avatar,
        avatar_url=None if avatar is None else _avatar_url(avatar),
        created_at=created_at,
        is_child=is_child,
        max_age_rating=max_age_rating,
    )


def _new_pin_hash(body: ProfileIn) -> bytes | None:
    """The `pin_hash` of a new child profile, None for an adult one; `422` for a child without a code."""
    if not body.is_child:
        return None
    if body.pin is None:
        raise HTTPException(422, "a child profile needs a code of 4 digits")
    return hash_pin(body.pin.get_secret_value())
