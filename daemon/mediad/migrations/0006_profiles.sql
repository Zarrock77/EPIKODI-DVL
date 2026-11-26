-- Profiles of the household (#299). There is always at least one: this migration creates the first,
-- and the API refuses to delete the last. The child columns are used by parental control (#131).
CREATE TABLE profile (
    id INTEGER PRIMARY KEY,
    -- shortcut: NOCASE folds A-Z only, so « Élodie » and « élodie » are two names (docs/daemon/profiles.md)
    name TEXT NOT NULL UNIQUE COLLATE NOCASE,
    avatar TEXT, -- name of an avatar shipped with the daemon; NULL shows the initial of the name
    is_child INTEGER NOT NULL DEFAULT 0 CHECK (is_child IN (0, 1)),
    max_age_rating INTEGER,
    pin_hash BLOB, -- hash of the code that leaves a child profile, never the code
    created_at TEXT NOT NULL
);
-- Settings of one profile (theme, subtitle language...), value as text. Deleted with their profile.
CREATE TABLE profile_setting (
    profile_id INTEGER NOT NULL REFERENCES profile (id) ON DELETE CASCADE,
    key TEXT NOT NULL,
    value TEXT NOT NULL,
    PRIMARY KEY (profile_id, key)
);
INSERT INTO profile (name, created_at) VALUES ('Profile 1', strftime('%Y-%m-%dT%H:%M:%S+00:00', 'now'));
-- The profile the TV uses now, for every client (#300): one row, kept across restarts. NULL until the
-- TV chooses a profile for the first time; deleting the active profile makes the oldest one active.
CREATE TABLE active_profile (
    id INTEGER PRIMARY KEY CHECK (id = 1),
    profile_id INTEGER REFERENCES profile (id) ON DELETE SET NULL
);
INSERT INTO active_profile (id, profile_id) VALUES (1, NULL);
