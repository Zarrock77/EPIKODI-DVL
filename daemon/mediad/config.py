"""Daemon settings, read once from the environment (documented in daemon/.env.example).

The daemon does not load `.env` itself: `uv run --env-file .env` or the container does it.
"""

import logging
import os
import re
from dataclasses import dataclass
from pathlib import Path

# The TMDB token of the project (ADR 0010). Only scripts/build_exe.py writes this file, inside the
# executable of the packages; the sources never hold it, so a run from them has no shipped token.
BUNDLED_TMDB_TOKEN = Path(__file__).with_name("bundled_tmdb_token")


class ConfigError(ValueError):
    """A variable has a value the daemon cannot use; the message names it."""


@dataclass(frozen=True)
class Settings:
    local_token: str | None = None  # generated at startup when unset
    tmdb_token: str | None = None
    tmdb_language: str = "en-US"  # language of the TMDB texts, region of the age ratings
    host: str = "127.0.0.1"
    port: int = 8000
    mdns: bool = True
    mdns_name: str = "Media daemon"
    db_path: Path = Path.home() / ".mediad" / "mediad.db"
    image_cache_mb: int = 500  # cap of cache/images/, in MB of 1,048,576 bytes
    log_level: str = "INFO"
    deno: Path | None = None  # the Deno binary of the extensions; None: next to mediad, else daemon/bin
    exit_with_parent: bool = False


def shipped_tmdb_token(file: Path = BUNDLED_TMDB_TOKEN) -> str | None:
    """The TMDB token shipped in the executable; None without one, or when it cannot be read."""
    try:
        return file.read_text(encoding="utf-8").strip() or None
    except OSError:  # the library works without metadata: never a reason not to start
        return None


def load(env: dict[str, str] | None = None, bundled_token: Path = BUNDLED_TMDB_TOKEN) -> Settings:
    """Read the settings from `env` (default: the process environment). An empty value means unset.

    The TMDB token is `TMDB_READ_TOKEN`, else the one shipped in the executable (`bundled_token`).
    """
    env = os.environ if env is None else env

    def get(name: str) -> str | None:
        return env.get(name) or None

    port = get("MEDIAD_PORT") or "8000"
    if not port.isdigit() or not 0 < int(port) < 65536:
        raise ConfigError(f"MEDIAD_PORT must be a port number (1 to 65535), not {port!r}")
    level = (get("MEDIAD_LOG_LEVEL") or "INFO").upper()
    if level not in logging.getLevelNamesMapping():
        raise ConfigError(f"MEDIAD_LOG_LEVEL must be DEBUG, INFO, WARNING or ERROR, not {level!r}")
    mdns = get("MEDIAD_MDNS") or "on"
    if mdns not in ("on", "off"):
        raise ConfigError(f"MEDIAD_MDNS must be on or off, not {mdns!r}")
    language = get("MEDIAD_TMDB_LANGUAGE") or Settings.tmdb_language
    if not re.fullmatch(r"[a-z]{2}(-[A-Z]{2})?", language):
        raise ConfigError(f"MEDIAD_TMDB_LANGUAGE must be a language such as en-US or fr-FR, not {language!r}")
    cache = get("MEDIAD_IMAGE_CACHE_MB") or str(Settings.image_cache_mb)
    if not cache.isdigit() or int(cache) < 1:
        raise ConfigError(f"MEDIAD_IMAGE_CACHE_MB must be a whole number of MB (1 or more), not {cache!r}")
    db = get("MEDIAD_DB")
    return Settings(
        local_token=get("MEDIAD_LOCAL_TOKEN"),
        tmdb_token=get("TMDB_READ_TOKEN") or shipped_tmdb_token(bundled_token),
        tmdb_language=language,
        host=get("MEDIAD_HOST") or Settings.host,
        port=int(port),
        mdns=mdns == "on",
        mdns_name=get("MEDIAD_MDNS_NAME") or Settings.mdns_name,
        db_path=Path(db).expanduser() if db else Settings.db_path,
        image_cache_mb=int(cache),
        log_level=level,
        deno=Path(get("MEDIAD_DENO")).expanduser() if get("MEDIAD_DENO") else None,
        exit_with_parent=get("MEDIAD_EXIT_WITH_PARENT") == "1",
    )
