import sqlite3

import pytest

from mediad import db
from mediad.__main__ import main

LATEST = len(db.migrations())

# The table as the code of #26 created it, before the migrations existed.
DEVICES_26 = "CREATE TABLE IF NOT EXISTS devices (id TEXT PRIMARY KEY, name TEXT NOT NULL, token_hash BLOB NOT NULL)"


def _version(conn: sqlite3.Connection) -> int:
    return conn.execute("PRAGMA user_version").fetchone()[0]


def _tables(conn: sqlite3.Connection) -> set[str]:
    return {row[0] for row in conn.execute("SELECT name FROM sqlite_master WHERE type = 'table'")}


def test_every_migration_applies_on_an_empty_database():
    conn = db.open_database(None)
    assert _version(conn) == LATEST
    assert _tables(conn) == {
        "devices",
        "source",
        "media",
        "movie",
        "series",
        "season",
        "episode",
        "profile",
        "profile_setting",
        "active_profile",
        "genre",
        "movie_genre",
        "series_genre",
        "movie_cast",
        "series_cast",
        "progress",
        "image",
        "daemon",
        "subtitle",
        "artist",
        "album",
        "track",
        "album_genre",
        "extension",
        "extension_permission",
        "extension_setting",
    }
    assert conn.execute("SELECT count(*) FROM daemon").fetchone()[0] == 1  # one id per database
    assert [row[1] for row in conn.execute("PRAGMA table_info(devices)")] == ["id", "name", "token_hash"]


def test_the_shipped_migrations_are_numbered_without_a_gap():
    assert [p.name[:4] for p in db.migrations()] == [f"{n:04d}" for n in range(1, LATEST + 1)]


def test_connections_get_the_settings_of_adr_0005(tmp_path):
    conn = db.connect(str(tmp_path / "mediad.db"))
    assert conn.execute("PRAGMA foreign_keys").fetchone()[0] == 1
    assert conn.execute("PRAGMA journal_mode").fetchone()[0] == "wal"
    assert conn.execute("PRAGMA busy_timeout").fetchone()[0] == 5000


def test_the_folder_is_created_and_an_up_to_date_file_is_left_alone(tmp_path):
    path = tmp_path / "data" / "mediad.db"
    db.open_database(path).close()
    assert path.is_file()

    db.open_database(path).close()  # nothing to apply: no backup
    assert not path.with_name("mediad.db.bak").exists()


def test_a_database_from_issue_26_keeps_its_devices_and_is_backed_up_first(tmp_path):
    path = tmp_path / "mediad.db"
    old = sqlite3.connect(path)
    old.execute(DEVICES_26)
    old.execute("INSERT INTO devices VALUES ('3f9a1c2b', 'Phone', x'00')")
    old.commit()
    old.close()

    conn = db.open_database(path)
    assert _version(conn) == LATEST
    assert conn.execute("SELECT id, name FROM devices").fetchall() == [("3f9a1c2b", "Phone")]
    backup = sqlite3.connect(path.with_name("mediad.db.bak"))
    assert _version(backup) == 0
    assert backup.execute("SELECT id FROM devices").fetchall() == [("3f9a1c2b",)]


def _folder(tmp_path, *scripts: str):
    folder = tmp_path / "migrations"
    folder.mkdir(exist_ok=True)
    for number, sql in enumerate(scripts, start=1):
        (folder / f"{number:04d}_step.sql").write_text(sql)
    return folder


def test_a_database_at_the_previous_version_gets_only_the_new_migration(tmp_path):
    path = tmp_path / "mediad.db"
    conn = db.connect(str(path))
    assert db.migrate(conn, _folder(tmp_path, "CREATE TABLE a (x);")) == 1

    folder = _folder(tmp_path, "CREATE TABLE a (x);", "CREATE TABLE b (y);")  # 0001 would fail if run again
    assert db.migrate(conn, folder, backup=tmp_path / "mediad.db.bak") == 2
    assert _tables(conn) == {"a", "b"}
    assert _tables(sqlite3.connect(tmp_path / "mediad.db.bak")) == {"a"}


def test_a_failing_migration_changes_nothing(tmp_path):
    conn = db.connect(":memory:")
    folder = _folder(tmp_path, "CREATE TABLE a (x);", "CREATE TABLE b (y); INSERT INTO missing VALUES (1);")
    with pytest.raises(sqlite3.OperationalError):
        db.migrate(conn, folder)
    assert _version(conn) == 1
    assert _tables(conn) == {"a"}  # b was rolled back with the version
    assert not conn.in_transaction


def test_a_gap_in_the_numbers_is_refused(tmp_path):
    folder = _folder(tmp_path, "CREATE TABLE a (x);")
    (folder / "0003_late.sql").write_text("CREATE TABLE c (z);")
    with pytest.raises(RuntimeError, match="migration 0002 is missing"):
        db.migrations(folder)


def test_a_misnamed_migration_is_refused(tmp_path):
    folder = _folder(tmp_path, "CREATE TABLE a (x);")
    (folder / "0002-Late.sql").write_text("CREATE TABLE b (y);")
    with pytest.raises(RuntimeError, match="0002-Late.sql must be named"):
        db.migrations(folder)


def test_a_database_newer_than_the_code_is_refused_and_left_alone(tmp_path):
    path = tmp_path / "mediad.db"
    newer = sqlite3.connect(path)
    newer.execute(f"PRAGMA user_version = {LATEST + 1}")
    newer.close()

    with pytest.raises(db.DatabaseTooNew, match=f"schema version {LATEST + 1}"):
        db.open_database(path)
    assert _version(sqlite3.connect(path)) == LATEST + 1
    assert not path.with_name("mediad.db.bak").exists()


def test_the_daemon_stops_with_a_message_on_a_newer_database(tmp_path, monkeypatch, caplog):
    path = tmp_path / "mediad.db"
    newer = sqlite3.connect(path)
    newer.execute(f"PRAGMA user_version = {LATEST + 1}")
    newer.close()
    monkeypatch.setenv("MEDIAD_DB", str(path))
    monkeypatch.setenv("MEDIAD_LOCAL_TOKEN", "local")
    monkeypatch.setattr("mediad.logs.setup", lambda level: None)  # keep pytest's log capture

    assert main() == 1  # before the server starts
    assert "cannot start: the database is at schema version" in caplog.text


def test_the_daemon_stops_with_a_message_on_a_file_that_is_not_a_database(tmp_path, monkeypatch, caplog):
    path = tmp_path / "mediad.db"
    path.write_bytes(b"not a database" * 100)
    monkeypatch.setenv("MEDIAD_DB", str(path))
    monkeypatch.setenv("MEDIAD_LOCAL_TOKEN", "local")
    monkeypatch.setattr("mediad.logs.setup", lambda level: None)

    assert main() == 1
    assert "cannot start: file is not a database" in caplog.text


def test_the_daemon_stops_on_a_wrong_setting(monkeypatch, capsys):
    monkeypatch.setenv("MEDIAD_PORT", "eighty")
    assert main() == 2
    assert "MEDIAD_PORT" in capsys.readouterr().err


def test_version_4_media_and_catalogue_rows_are_dropped_by_the_source_migration(tmp_path):
    # Their source ids were in memory (#267): the next index of each source rebuilds them.
    first_four = tmp_path / "first_four"
    first_four.mkdir()
    for path in db.migrations()[:4]:
        (first_four / path.name).write_text(path.read_text(encoding="utf-8"), encoding="utf-8")
    conn = db.connect(str(tmp_path / "mediad.db"))
    assert db.migrate(conn, first_four) == 4
    conn.execute("INSERT INTO devices VALUES ('3f9a1c2b', 'Phone', x'00')")
    for media_id, path in ((1, "/a.mkv"), (2, "/Show.S01E01.mkv")):
        conn.execute(
            "INSERT INTO media (id, source_id, path, size, added_at) VALUES (?, 'a1b2c3d4', ?, 1, 't')",
            (media_id, path),
        )
    conn.execute("INSERT INTO movie (media_id, title, sort_title) VALUES (1, 'A', 'a')")
    conn.execute("INSERT INTO series (id, title, sort_title) VALUES (1, 'Show', 'show')")
    conn.execute("INSERT INTO season (id, series_id, number) VALUES (1, 1, 1)")
    conn.execute("INSERT INTO episode (season_id, media_id, number) VALUES (1, 2, 1)")

    assert db.migrate(conn) == LATEST
    for table in ("source", "media", "movie", "series", "season", "episode"):
        assert conn.execute(f"SELECT count(*) FROM {table}").fetchone() == (0,), table
    assert conn.execute("SELECT id FROM devices").fetchall() == [("3f9a1c2b",)]
    assert conn.execute("PRAGMA foreign_key_check").fetchall() == []
