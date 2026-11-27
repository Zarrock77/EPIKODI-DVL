-- Where each profile is in each file (#296): the resume point and the watched mark, saved from the
-- reports of the player. Rules in docs/daemon/progress.md. Deleted with its profile or its file; a
-- missing or renamed file keeps its row (same media id).
CREATE TABLE progress (
    profile_id INTEGER NOT NULL REFERENCES profile (id) ON DELETE CASCADE,
    media_id INTEGER NOT NULL REFERENCES media (id) ON DELETE CASCADE,
    position_ms INTEGER NOT NULL, -- the resume point; 0: none, start from the beginning
    duration_ms INTEGER NOT NULL, -- as the player reported it; 0: unknown
    watched INTEGER NOT NULL DEFAULT 0 CHECK (watched IN (0, 1)),
    watched_at TEXT, -- last time it was watched to the end; NULL: never
    updated_at TEXT NOT NULL,
    PRIMARY KEY (profile_id, media_id)
);
-- Removing a source deletes its media one by one: without it each one would read the whole table.
CREATE INDEX progress_media ON progress (media_id);
