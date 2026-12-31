"""The values of the settings of an extension (#461, ADR 0006 section 5).

The manifest declares the settings (`manifest.Setting`); `extension_setting` keeps the value the user
gave to each one, as JSON, and a setting without a row has its default. Every value is checked against
the manifest of the installed version, when it is changed and again when it is read: a saved value
that this version no longer accepts gives the default. docs/daemon/extension-runtime.md#settings
explains it.
"""

import json
import math
import sqlite3
from typing import Annotated, Any

from pydantic import StrictStr, TypeAdapter, ValidationError

from .manifest import ChoiceSetting, Manifest, NumberSetting, Setting, shown_text

Value = str | float
TEXT_LENGTH = 200  # characters of a text value, the limit of its default in the manifest
_TEXT = TypeAdapter(Annotated[StrictStr, shown_text(TEXT_LENGTH, empty=True)])


class SettingsRefused(Exception):
    """Changes that are not saved: `problems` maps each refused setting id to the reason."""

    def __init__(self, problems: dict[str, str]) -> None:
        super().__init__("; ".join(f"{k}: {v}" for k, v in problems.items()))
        self.problems = problems


def default(setting: Setting) -> Value:
    if isinstance(setting, ChoiceSetting):
        return setting.choices[0].value if setting.default is None else setting.default
    return setting.default


def problem(setting: Setting, value: Any) -> str | None:
    """Why `value` cannot be the value of `setting`, or None."""
    if isinstance(setting, NumberSetting):
        number = _number(value)
        if number is None:
            return "must be a number"
        if setting.min is not None and number < setting.min:
            return f"must be at least {setting.min:g}"
        if setting.max is not None and number > setting.max:
            return f"must be at most {setting.max:g}"
        return None
    if isinstance(setting, ChoiceSetting):
        values = [c.value for c in setting.choices]
        return None if isinstance(value, str) and value in values else f"must be one of: {', '.join(values)}"
    if not isinstance(value, str):
        return "must be a text"
    try:
        _TEXT.validate_python(value)
    except ValidationError as exc:
        return exc.errors()[0]["msg"]
    return None


def _number(value: Any) -> float | None:
    """`value` as a finite float; None for anything else (a boolean, a text, a number too large)."""
    if isinstance(value, bool) or not isinstance(value, int | float):
        return None
    try:
        number = float(value)
    except OverflowError:
        return None
    return number if math.isfinite(number) else None


def current(db: sqlite3.Connection, extension_id: str, manifest: Manifest) -> dict[str, Value]:
    """The value of every setting of `manifest`, in its order: the saved one if it is still valid."""
    saved = dict(db.execute("SELECT setting_id, value FROM extension_setting WHERE extension_id = ?", (extension_id,)))
    values = {}
    for setting in manifest.settings:
        value = default(setting)
        if setting.id in saved:
            try:
                stored = json.loads(saved[setting.id])
            except ValueError:
                stored = None
            if stored is not None and problem(setting, stored) is None:
                value = float(stored) if isinstance(setting, NumberSetting) else stored
        values[setting.id] = value
    return values


def change(db: sqlite3.Connection, extension_id: str, manifest: Manifest, changes: dict[str, Any]) -> None:
    """Save `changes` (`null` gives the default back), all of them or, with SettingsRefused, none."""
    declared = {s.id: s for s in manifest.settings}
    problems = {}
    for setting_id, value in changes.items():
        if setting_id not in declared:
            problems[setting_id] = "this extension has no such setting"
        elif value is not None and (reason := problem(declared[setting_id], value)):
            problems[setting_id] = reason
    if problems:
        raise SettingsRefused(problems)
    db.execute("BEGIN")
    try:
        for setting_id, value in changes.items():
            if value is None:
                db.execute(
                    "DELETE FROM extension_setting WHERE extension_id = ? AND setting_id = ?",
                    (extension_id, setting_id),
                )
            else:
                if isinstance(declared[setting_id], NumberSetting):
                    value = float(value)
                db.execute(
                    "INSERT INTO extension_setting (extension_id, setting_id, value) VALUES (?, ?, ?) "
                    "ON CONFLICT (extension_id, setting_id) DO UPDATE SET value = excluded.value",
                    (extension_id, setting_id, json.dumps(value)),
                )
        db.execute("COMMIT")
    except BaseException:
        db.execute("ROLLBACK")
        raise
