-- Indexed files of the sources (#83). shortcut: source_id is the in-memory source id until the sources are persisted (#91).
CREATE TABLE media (
    id INTEGER PRIMARY KEY,
    source_id TEXT NOT NULL,
    path TEXT NOT NULL,
    size INTEGER NOT NULL,
    mtime TEXT,
    status TEXT NOT NULL DEFAULT 'ok' CHECK (status IN ('ok', 'missing')),
    added_at TEXT NOT NULL,
    UNIQUE (source_id, path)
);
