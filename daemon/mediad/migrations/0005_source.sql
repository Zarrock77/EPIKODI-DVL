-- Sources kept across restarts (#267). The media rows written so far point to in-memory source ids
-- that no longer exist, so `media` is created again with a foreign key to `source` and its rows are
-- dropped, with the catalogue rows recognised from them (0004): the next index of each source added
-- again rebuilds both. The catalogue is emptied first, so this holds even with foreign keys off.
CREATE TABLE source (
    id INTEGER PRIMARY KEY,
    kind TEXT NOT NULL CHECK (kind IN ('local', 'webdav')),
    url TEXT NOT NULL,
    name TEXT NOT NULL,
    content TEXT NOT NULL CHECK (content IN ('movies', 'series', 'mixed')),
    credential_ref TEXT,
    last_scan_at TEXT
);

DELETE FROM episode;
DELETE FROM season;
DELETE FROM series;
DELETE FROM movie;
DROP TABLE media;
CREATE TABLE media (
    id INTEGER PRIMARY KEY,
    source_id INTEGER NOT NULL REFERENCES source (id) ON DELETE CASCADE,
    path TEXT NOT NULL,
    size INTEGER NOT NULL,
    mtime TEXT,
    status TEXT NOT NULL DEFAULT 'ok' CHECK (status IN ('ok', 'missing')),
    added_at TEXT NOT NULL,
    fingerprint TEXT,
    recognized_path TEXT,
    to_review INTEGER NOT NULL DEFAULT 0 CHECK (to_review IN (0, 1)),
    UNIQUE (source_id, path)
);
