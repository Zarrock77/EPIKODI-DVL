"""How long TMDB data is kept (ADR 0011): fetched again once it is old, deleted before it is 6 months old.

The TMDB terms (section 1.C) forbid caching their data for longer than 6 months. Each movie, series,
season and image row stores when its data was fetched (`fetched_at`); the daemon checks them at
startup and every day (`api/app.py`).
"""

from datetime import UTC, datetime, timedelta

REFRESH_AFTER = timedelta(days=150)  # about 5 months: a month of daily tries before the limit
KEEP_AT_MOST = timedelta(days=180)  # shorter than any 6 months
CHECK_EVERY = timedelta(days=1)


def utc_now() -> datetime:
    """The wall clock of the dates; the tests give their own."""
    return datetime.now(UTC)


def stamp(moment: datetime) -> str:
    """The form of a `fetched_at` value: ISO 8601 in UTC to the second, so that the text sorts by date."""
    return moment.astimezone(UTC).isoformat(timespec="seconds")
