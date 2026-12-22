import logging
from pathlib import Path

import pytest

from mediad import config, logs


def test_defaults_when_nothing_is_set():
    settings = config.load({})
    assert (settings.host, settings.port, settings.mdns, settings.mdns_name) == (
        "127.0.0.1",
        8000,
        True,
        "Media daemon",
    )
    assert settings.db_path == Path.home() / ".mediad" / "mediad.db"
    assert settings.image_cache_mb == 500
    assert (settings.local_token, settings.tmdb_token, settings.log_level, settings.exit_with_parent) == (
        None,
        None,
        "INFO",
        False,
    )


def test_every_variable_is_read():
    settings = config.load(
        {
            "MEDIAD_LOCAL_TOKEN": "local",
            "TMDB_READ_TOKEN": "tmdb",
            "MEDIAD_HOST": "0.0.0.0",
            "MEDIAD_PORT": "9123",
            "MEDIAD_MDNS": "off",
            "MEDIAD_MDNS_NAME": "Living room",
            "MEDIAD_DB": "~/elsewhere/media.db",
            "MEDIAD_LOG_LEVEL": "debug",
            "MEDIAD_EXIT_WITH_PARENT": "1",
            "MEDIAD_TMDB_LANGUAGE": "fr-FR",
            "MEDIAD_IMAGE_CACHE_MB": "64",
        }
    )
    assert settings == config.Settings(
        local_token="local",
        tmdb_token="tmdb",
        tmdb_language="fr-FR",
        host="0.0.0.0",
        port=9123,
        mdns=False,
        mdns_name="Living room",
        db_path=Path.home() / "elsewhere" / "media.db",
        image_cache_mb=64,
        log_level="DEBUG",
        exit_with_parent=True,
    )


def test_an_empty_value_means_unset():
    settings = config.load(
        {
            "MEDIAD_LOCAL_TOKEN": "",
            "MEDIAD_PORT": "",
            "MEDIAD_DB": "",
            "TMDB_READ_TOKEN": "",
            "MEDIAD_IMAGE_CACHE_MB": "",
        }
    )
    assert settings == config.load({})


def test_the_variable_wins_over_the_token_of_the_executable(tmp_path):
    shipped = tmp_path / "bundled_tmdb_token"
    shipped.write_text("shipped\n", encoding="utf-8")
    assert config.load({"TMDB_READ_TOKEN": "personal"}, bundled_token=shipped).tmdb_token == "personal"
    assert config.load({}, bundled_token=shipped).tmdb_token == "shipped"  # the end of line is dropped
    assert config.load({"TMDB_READ_TOKEN": ""}, bundled_token=shipped).tmdb_token == "shipped"


def test_without_the_variable_nor_a_token_in_the_executable_there_is_no_token(tmp_path):
    empty = tmp_path / "empty"
    empty.write_text("\n", encoding="utf-8")
    assert config.load({}, bundled_token=tmp_path / "missing").tmdb_token is None
    assert config.load({}, bundled_token=empty).tmdb_token is None
    assert config.load({}, bundled_token=tmp_path).tmdb_token is None  # unreadable (a folder): no token, no crash


def test_the_process_environment_is_the_default(monkeypatch):
    monkeypatch.setenv("MEDIAD_PORT", "8123")
    assert config.load().port == 8123


@pytest.mark.parametrize(
    ("name", "value"),
    [
        ("MEDIAD_PORT", "eighty"),
        ("MEDIAD_PORT", "0"),
        ("MEDIAD_PORT", "70000"),
        ("MEDIAD_PORT", "-1"),
        ("MEDIAD_LOG_LEVEL", "LOUD"),
        ("MEDIAD_MDNS", "yes"),
        ("MEDIAD_TMDB_LANGUAGE", "french"),
        ("MEDIAD_TMDB_LANGUAGE", "fr_FR"),
        ("MEDIAD_IMAGE_CACHE_MB", "0"),
        ("MEDIAD_IMAGE_CACHE_MB", "-5"),
        ("MEDIAD_IMAGE_CACHE_MB", "1.5"),
        ("MEDIAD_IMAGE_CACHE_MB", "lots"),
    ],
)
def test_a_wrong_value_is_refused_with_the_name_of_the_variable(name, value):
    with pytest.raises(config.ConfigError, match=name):
        config.load({name: value})


@pytest.fixture
def root_logger():
    """Give the root logger back to pytest after logs.setup replaced its handlers."""
    root = logging.getLogger()
    handlers, level = root.handlers[:], root.level
    yield
    root.handlers[:] = handlers
    root.setLevel(level)


def test_the_log_level_and_format_are_applied(root_logger, capsys):
    logs.setup("WARNING")
    logging.getLogger("mediad.test").info("hidden")
    logging.getLogger("mediad.test").warning("shown %r", "a\nb")
    err = capsys.readouterr().err
    assert "hidden" not in err
    assert err.endswith(" WARNING mediad.test: shown 'a\\nb'\n")  # one line, whatever the text
