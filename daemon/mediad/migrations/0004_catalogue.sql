-- What an indexed file is (#273): movies, series, seasons and episodes, identity columns only (the
-- metadata columns come with #99). locked = 1 is a user correction (#104): never overwritten.
CREATE TABLE movie (
    id INTEGER PRIMARY KEY,
    media_id INTEGER NOT NULL UNIQUE REFERENCES media (id) ON DELETE CASCADE,
    title TEXT NOT NULL,
    sort_title TEXT NOT NULL,
    year INTEGER,
    locked INTEGER NOT NULL DEFAULT 0 CHECK (locked IN (0, 1))
);
CREATE TABLE series (
    id INTEGER PRIMARY KEY,
    title TEXT NOT NULL,
    sort_title TEXT NOT NULL,
    year INTEGER,
    locked INTEGER NOT NULL DEFAULT 0 CHECK (locked IN (0, 1))
);
CREATE TABLE season (
    id INTEGER PRIMARY KEY,
    series_id INTEGER NOT NULL REFERENCES series (id) ON DELETE CASCADE,
    number INTEGER NOT NULL,
    UNIQUE (series_id, number)
);
CREATE TABLE episode (
    id INTEGER PRIMARY KEY,
    season_id INTEGER NOT NULL REFERENCES season (id) ON DELETE CASCADE,
    media_id INTEGER NOT NULL UNIQUE REFERENCES media (id) ON DELETE CASCADE,
    number INTEGER NOT NULL,
    last_number INTEGER, -- a file holding several episodes: S01E01E02 is 1 to 2
    title TEXT,
    locked INTEGER NOT NULL DEFAULT 0 CHECK (locked IN (0, 1))
);
CREATE INDEX episode_season ON episode (season_id);
-- The path the catalogue rows were recognised from (NULL: not recognised yet), and the "to review"
-- flag of a file that no rule recognised.
ALTER TABLE media ADD COLUMN recognized_path TEXT;
ALTER TABLE media ADD COLUMN to_review INTEGER NOT NULL DEFAULT 0 CHECK (to_review IN (0, 1));
