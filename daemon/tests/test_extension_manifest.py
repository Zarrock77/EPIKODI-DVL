"""The manifest models, their JSON Schema and the example of the developer guide (#378, #136)."""

import json
import re
from pathlib import Path

import pytest
from extension_package import MINIMAL, manifest
from pydantic import ValidationError

from mediad.extensions.manifest import Manifest, host_problem, json_schema

DOCS = Path(__file__).resolve().parents[2] / "docs" / "extensions"


def _errors(fields: dict) -> list[tuple[tuple, str]]:
    with pytest.raises(ValidationError) as caught:
        Manifest.model_validate(fields)
    return [(e["loc"], e["msg"]) for e in caught.value.errors()]


def test_a_minimal_manifest_is_valid():
    parsed = Manifest.model_validate(MINIMAL)
    assert (parsed.id, parsed.settings, parsed.icon) == ("org.dvl.hello", [], None)


@pytest.mark.parametrize(
    "host",
    ["api.open-meteo.com", "example.com", "a-b.example.co.uk", "xn--bcher-kva.example"],
)
def test_public_host_names_are_allowed(host):
    assert host_problem(host) is None


@pytest.mark.parametrize(
    "id_",
    ["hello", "Org.dvl.hello", "org..hello", "org.dvl.", "1org.dvl", "org.dvl-.x", "org.d_vl", "o." + "a" * 63],
)
def test_an_id_must_be_a_lower_case_reverse_domain(id_):
    [(loc, msg)] = _errors(manifest(id=id_))
    assert loc == ("id",) and ("reverse domain" in msg or "64 characters" in msg)


@pytest.mark.parametrize("version", ["1.0", "01.0.0", "v1.0.0", "1.0.0-", "1.0.0+", "1\u0661.0.0"])  # Arabic-Indic
def test_the_version_must_be_semver(version):
    assert _errors(manifest(version=version)) == [
        (("version",), "must be a semantic version such as 1.0.0 or 2.1.0-beta.1")
    ]


def test_a_text_field_cannot_be_blank_or_hold_a_line_break():
    assert _errors(manifest(name="  ")) == [(("name",), "must not be empty or only invisible characters")]
    assert _errors(manifest(name="a\nb"))[0][0] == ("name",)
    assert Manifest.model_validate(manifest(description="Line one.\nLine two.")).description.count("\n") == 1


HIDDEN = "must not hold direction marks, line separators or hidden characters"
BLANK = "must not be empty or only invisible characters"


@pytest.mark.parametrize(
    ("field", "value", "message"),
    [
        ("name", "Weather‮gnp.exe", HIDDEN),  # shows as "Weatherexe.png"
        ("name", "Weather⁦x", HIDDEN),  # an isolate mark
        ("description", "Line one. Line two.", HIDDEN),  # a line separator
        ("description", "One. Two.", HIDDEN),  # a paragraph separator
        ("author", "DVL\ud800", HIDDEN),  # a lone surrogate
        ("name", "Weather\U000e0068\U000e0069", HIDDEN),  # tag characters: a hidden "hi"
        ("name", "​​", BLANK),  # zero-width spaces only
        ("name", "ㅤ", BLANK),  # a Hangul filler
        ("author", "⠀⠀", BLANK),  # the empty braille pattern
    ],
)
def test_a_text_shown_to_the_user_cannot_hide_or_reverse_what_it_says(field, value, message):
    assert _errors(manifest(**{field: value})) == [((field,), message)]


def test_a_joiner_inside_an_emoji_is_kept():
    family = "Family \U0001f468‍\U0001f469‍\U0001f467"
    assert Manifest.model_validate(manifest(name=family)).name == family


@pytest.mark.parametrize(
    ("setting", "loc", "words"),
    [
        ({"type": "text", "id": "api_key", "label": "Key"}, ("settings", 0, "text", "id"), "secret setting"),
        ({"type": "text", "id": "password", "label": "Password"}, ("settings", 0, "text", "id"), "secret setting"),
        ({"type": "text", "id": "City", "label": "City"}, ("settings", 0, "text", "id"), "lower-case letter"),
        ({"type": "number", "id": "n", "label": "N", "default": 5, "max": 3}, ("settings", 0, "number"), "between"),
        ({"type": "number", "id": "n", "label": "N", "min": 3, "max": 1}, ("settings", 0, "number"), "above max"),
        (
            {"type": "choice", "id": "u", "label": "U", "choices": [{"value": "c", "label": "C"}], "default": "c"},
            ("settings", 0, "choice", "choices"),
            "at least 2",
        ),
        (
            {
                "type": "choice",
                "id": "u",
                "label": "U",
                "default": "k",
                "choices": [{"value": "c", "label": "C"}, {"value": "f", "label": "F"}],
            },  # fmt: skip
            ("settings", 0, "choice"),
            "value of one of the choices",
        ),
    ],
)
def test_settings_are_checked(setting, loc, words):
    [(got_loc, msg)] = _errors(manifest(settings=[setting]))
    assert got_loc == loc and words in msg


def test_setting_ids_must_be_unique():
    city = {"type": "text", "id": "city", "label": "City"}
    [(loc, msg)] = _errors(manifest(settings=[city, city]))
    assert loc == ("settings",) and msg == '"city" is listed twice: each setting id must appear once'


def test_a_whole_number_setting_is_read_as_a_number():
    setting = {"type": "number", "id": "refresh", "label": "Refresh", "default": 15, "min": 1, "max": 60}
    assert Manifest.model_validate(manifest(settings=[setting])).settings[0].default == 15


def test_the_committed_json_schema_matches_the_models():
    committed = json.loads((DOCS / "manifest.schema.json").read_text(encoding="utf-8"))
    assert committed == json_schema(), "run: uv run python scripts/export_manifest_schema.py"


def test_the_example_of_the_developer_guide_is_valid():
    page = (DOCS / "package-format.md").read_text(encoding="utf-8")
    example = re.search(r"## Complete example.*?```json\n(.*?)```", page, re.S)
    assert example, "the guide must keep a JSON block under ## Complete example"
    assert Manifest.model_validate(json.loads(example.group(1))).id
