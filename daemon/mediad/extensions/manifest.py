"""The manifest of an extension package (ADR 0006, story #135).

`manifest.json`, at the root of the package, is read into `Manifest`. Every field has a limit, and a
broken rule gives a sentence an extension author understands (`PydanticCustomError`), not a regular
expression. The fields and the package layout are explained in docs/extensions/package-format.md;
the JSON Schema exported from these models is docs/extensions/manifest.schema.json.
"""

import ipaddress
import json
import re
import unicodedata
from typing import Annotated, Literal

from pydantic import AfterValidator, BaseModel, ConfigDict, Field, model_validator
from pydantic_core import PydanticCustomError

API_VERSION = 1  # protocol version of ADR 0006, section 3
MANIFEST = "manifest.json"
ASSETS = "assets/"
IMAGE_SUFFIXES = (".png", ".jpg", ".jpeg")
# The extension points of #139; settings are not a type, any extension may declare some.
ExtensionType = Literal["source", "metadata", "widget", "playback"]
# The permissions of ADR 0006, section 4 and its note of #458; `network:<host>` is checked by `host_problem`.
# The sentence that tells the user what each one allows is in `apps/desktop/lib/extension_permissions.dart`.
PERMISSIONS = (
    "storage",
    "library.read",
    "library.write",
    "library.add",
    "playback.read",
    "player.control",
    "widget",
)
NETWORK = "network:"

_LABEL = r"[a-z](?:[a-z0-9-]*[a-z0-9])?"
ID_PATTERN = rf"^{_LABEL}(?:\.{_LABEL})+$"
# semver.org, section "Is there a suggested regular expression"
# [0-9] instead of \d: in Python \d also matches the other Unicode digits, which the exported schema refuses.
SEMVER_PATTERN = (
    r"^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)"
    r"(?:-((?:0|[1-9][0-9]*|[0-9]*[a-zA-Z-][0-9a-zA-Z-]*)(?:\.(?:0|[1-9][0-9]*|[0-9]*[a-zA-Z-][0-9a-zA-Z-]*))*))?"
    r"(?:\+([0-9a-zA-Z-]+(?:\.[0-9a-zA-Z-]+)*))?$"
)
SETTING_ID_PATTERN = r"^[a-z][a-z0-9_]{0,31}$"
_HOST_LABEL = re.compile(r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?")
# Words of a setting id that name a secret: ADR 0006 (section 5) allows no secret setting yet.
_SECRET_WORDS = {"password", "passwd", "secret", "token", "key", "apikey", "credential", "credentials", "pin"}


def _fail(message: str) -> PydanticCustomError:
    return PydanticCustomError("manifest", message)


# Marks that change the direction of the text around them: "Weather‮gnp.exe" shows as "Weatherexe.png".
_BIDI = {chr(c) for c in [*range(0x202A, 0x202F), *range(0x2066, 0x206A), 0x200E, 0x200F, 0x061C]}
# Tag characters show nothing and can hide a whole text inside an accepted one.
_TAGS = range(0xE0000, 0xE0080)
# Letters that show as a blank: the Hangul fillers and the empty braille pattern.
_BLANK = {"ᅟ", "ᅠ", "ㅤ", "ﾠ", "⠀"}


def unsafe_character(text: str) -> bool:
    """Whether `text` holds a direction mark, a line or paragraph separator, a tag character or a lone
    surrogate.

    They change what a user reads before accepting an install (and what a screen reader speaks).
    """
    return any(c in _BIDI or ord(c) in _TAGS or unicodedata.category(c) in ("Cs", "Zl", "Zp") for c in text)


def shows_nothing(c: str) -> bool:
    """Whether `c` is a format mark (a zero-width space, a joiner) or a letter that shows as a blank."""
    return unicodedata.category(c) == "Cf" or c in _BLANK


def _visible(c: str) -> bool:
    # Neither a control, a format mark, a space nor a blank letter.
    return unicodedata.category(c)[0] not in "CZ" and c not in _BLANK


def shown_text(limit: int, multiline: bool = False, empty: bool = False):
    """A text of at most `limit` characters with something visible in it (or empty, if `empty`), without
    control characters (a line break only if `multiline`), direction marks, line separators or tag
    characters."""

    def check(value: str) -> str:
        allowed = "\n" if multiline else ""
        # Before the visibility check: a text of control characters only is told why.
        if any(unicodedata.category(c) == "Cc" and c not in allowed for c in value):
            raise _fail("must not hold control characters" + ("" if multiline else " such as a line break"))
        if not (value or empty) or (value and not any(map(_visible, value))):
            raise _fail("must not be empty or only invisible characters")
        if len(value) > limit:
            raise _fail(f"must be at most {limit} characters")
        if unsafe_character(value):
            raise _fail("must not hold direction marks, line separators or hidden characters")
        return value

    return AfterValidator(check)


def _package_path(value: str) -> str | None:
    """Why `value` is not a clean path inside the package, or None."""
    if not value or len(value) > 128:
        return "must be a path of 1 to 128 characters"
    if "\\" in value or value.startswith("/") or ":" in value:
        return "must be a relative path inside the package, with / between folders"
    if any(part in ("", ".", "..") for part in value.split("/")):
        return "must not hold empty, . or .. parts"
    return None


def _entry(value: str) -> str:
    problem = _package_path(value)
    if problem:
        raise _fail(problem)
    if not value.endswith((".ts", ".js")):
        raise _fail("must be a TypeScript (.ts) or JavaScript (.js) file")
    if value.startswith(ASSETS):
        raise _fail("must not be in assets/, which holds images only")
    return value


def image_path(value: str) -> str:
    """A PNG or JPEG image of the assets/ folder of the package, as the `icon` of the manifest names one."""
    problem = _package_path(value)
    if problem:
        raise _fail(problem)
    if not value.startswith(ASSETS) or not value.lower().endswith(IMAGE_SUFFIXES):
        raise _fail("must be a PNG or JPEG image of the assets/ folder, for example assets/icon.png")
    return value


def host_problem(host: str) -> str | None:
    """Why `host` cannot be granted by `network:<host>` (ADR 0006, section 4), or None."""
    if not host:
        return "a host name is missing after network:"
    try:
        ipaddress.ip_address(host.strip("[]"))
        return "an IP address is not allowed, use a host name"
    except ValueError:
        pass
    if ":" in host:
        return "a port is not allowed: the permission always means HTTPS on port 443"
    if host != host.lower():
        return "the host name must be in lower case"
    if host == "localhost" or host.endswith(".localhost"):
        return "localhost is not allowed"
    if host.endswith(".local"):
        return "a .local name is not allowed: it names a machine of the local network"
    if "." not in host:
        return "a name without a dot is not allowed: it names a machine of the local network"
    labels = host.split(".")
    if len(host) > 253 or not all(_HOST_LABEL.fullmatch(label) for label in labels):
        return "is not a valid host name"
    if not labels[-1][0].isalpha():  # every top-level domain does; "0x8.0x8.0x8.0x8" is the address 8.8.8.8
        return "an IP address is not allowed, use a host name (its last label must start with a letter)"
    return None


def _permission(value: str) -> str:
    if value.startswith(NETWORK):
        problem = host_problem(value.removeprefix(NETWORK))
    elif value in PERMISSIONS:
        problem = None
    else:
        problem = f"unknown permission, use one of: {', '.join(PERMISSIONS)} or network:<host>"
    if problem:  # the value is quoted: the message points to the exact entry
        raise PydanticCustomError("manifest", "{value}: " + problem, {"value": quoted(value)})
    return value


def quoted(value: str) -> str:
    """`value` in double quotes, escaped as in JSON, for an error message."""
    return json.dumps(value, ensure_ascii=False)


def _unique(what: str, key):
    def check(value: list) -> list:
        keys = [key(v) for v in value]
        for i, k in enumerate(keys):
            if k in keys[:i]:
                raise _fail(f"{quoted(str(k))} is listed twice: each {what} must appear once")
        return value

    return AfterValidator(check)


def _version(value: str) -> str:
    if not re.fullmatch(SEMVER_PATTERN, value):
        raise _fail("must be a semantic version such as 1.0.0 or 2.1.0-beta.1")
    return value


def _api_version(value: int) -> int:
    if value > API_VERSION:
        raise _fail(f"this extension needs a newer DVL: it asks for API version {value}, this one has {API_VERSION}")
    if value != API_VERSION:
        raise _fail(f"must be {API_VERSION}")
    return value


def _setting_id(value: str) -> str:
    if not re.fullmatch(SETTING_ID_PATTERN, value):
        raise _fail("must start with a lower-case letter, then up to 31 lower-case letters, digits or _")
    if _SECRET_WORDS & set(value.split("_")):
        raise _fail("a secret setting (password, token, key) is not supported yet: see ADR 0006, section 5")
    return value


def _id(value: str) -> str:
    if len(value) > 64:
        raise _fail("must be at most 64 characters")
    if not re.fullmatch(ID_PATTERN, value):
        raise _fail("must be a lower-case reverse domain name, for example org.dvl.weather")
    return value


Finite = Annotated[float, Field(allow_inf_nan=False)]  # Infinity and NaN: not JSON, and no usable bound
Id = Annotated[str, Field(json_schema_extra={"pattern": ID_PATTERN, "maxLength": 64}), AfterValidator(_id)]
Label = Annotated[str, Field(json_schema_extra={"minLength": 1, "maxLength": 40}), shown_text(40)]
SettingId = Annotated[str, Field(json_schema_extra={"pattern": SETTING_ID_PATTERN}), AfterValidator(_setting_id)]


class _Strict(BaseModel):
    # Unknown fields are refused, so a misspelt field ("permision") is reported instead of ignored.
    model_config = ConfigDict(extra="forbid", strict=True, frozen=True)


class TextSetting(_Strict):
    type: Literal["text"]
    id: SettingId
    label: Label
    default: Annotated[str, Field(json_schema_extra={"maxLength": 200}), shown_text(200, empty=True)] = ""


class NumberSetting(_Strict):
    type: Literal["number"]
    id: SettingId
    label: Label
    default: Finite = 0  # a whole number is accepted and read as a float
    min: Finite | None = None
    max: Finite | None = None

    @model_validator(mode="after")
    def _within_bounds(self):
        low = float("-inf") if self.min is None else self.min
        high = float("inf") if self.max is None else self.max
        if low > high:
            raise _fail("min must not be above max")
        if not low <= self.default <= high:
            raise _fail("default must be between min and max")
        return self


class Choice(_Strict):
    value: Annotated[str, Field(json_schema_extra={"minLength": 1, "maxLength": 32}), shown_text(32)]
    label: Label


class ChoiceSetting(_Strict):
    type: Literal["choice"]
    id: SettingId
    label: Label
    choices: Annotated[list[Choice], Field(min_length=2, max_length=20), _unique("choice value", lambda c: c.value)]
    default: str | None = None  # None: the first choice

    @model_validator(mode="after")
    def _known_default(self):
        if self.default is not None and self.default not in [c.value for c in self.choices]:
            raise _fail("default must be the value of one of the choices")
        return self


Setting = Annotated[TextSetting | NumberSetting | ChoiceSetting, Field(discriminator="type")]


class Manifest(_Strict):
    """What an extension declares about itself; see docs/extensions/package-format.md."""

    id: Id
    name: Label
    version: Annotated[
        str,
        Field(json_schema_extra={"pattern": SEMVER_PATTERN, "maxLength": 32}),
        shown_text(32),
        AfterValidator(_version),
    ]
    author: Annotated[str, Field(json_schema_extra={"minLength": 1, "maxLength": 64}), shown_text(64)]
    description: Annotated[str, Field(json_schema_extra={"minLength": 1, "maxLength": 280}), shown_text(280, True)]
    type: ExtensionType
    permissions: Annotated[
        list[Annotated[str, AfterValidator(_permission)]], Field(max_length=16), _unique("permission", str)
    ]
    api_version: Annotated[int, Field(ge=1), AfterValidator(_api_version)]
    entry: Annotated[str, AfterValidator(_entry)]
    settings: Annotated[list[Setting], Field(max_length=10), _unique("setting id", lambda s: s.id)] = []
    icon: Annotated[str, AfterValidator(image_path)] | None = None


def json_schema() -> dict:
    """The JSON Schema of `manifest.json`, committed as docs/extensions/manifest.schema.json.

    It documents the fields for editors; the daemon validates with the models above, whose messages are
    clearer, and a test checks that the committed file still matches them.
    """
    return {"$schema": "https://json-schema.org/draft/2020-12/schema", **Manifest.model_json_schema()}
