-- Metadata from TMDB (#99). match is NULL until asked, then 'auto' (found) or 'none' (not found);
-- 'manual' comes with the corrections (#104). Images are kept as the provider's file path until the
-- image cache (#279) replaces them with image ids. A row with locked = 1 is never overwritten.
ALTER TABLE movie ADD COLUMN overview TEXT;
ALTER TABLE movie ADD COLUMN runtime_ms INTEGER;
ALTER TABLE movie ADD COLUMN age_rating INTEGER;
ALTER TABLE movie ADD COLUMN rating REAL; -- TMDB vote average, 0 to 10
ALTER TABLE movie ADD COLUMN tmdb_id INTEGER;
ALTER TABLE movie ADD COLUMN poster_path TEXT;
ALTER TABLE movie ADD COLUMN backdrop_path TEXT;
ALTER TABLE movie ADD COLUMN match TEXT CHECK (match IN ('auto', 'none', 'manual'));

ALTER TABLE series ADD COLUMN overview TEXT;
ALTER TABLE series ADD COLUMN age_rating INTEGER;
ALTER TABLE series ADD COLUMN rating REAL;
ALTER TABLE series ADD COLUMN tmdb_id INTEGER;
ALTER TABLE series ADD COLUMN poster_path TEXT;
ALTER TABLE series ADD COLUMN backdrop_path TEXT;
ALTER TABLE series ADD COLUMN match TEXT CHECK (match IN ('auto', 'none', 'manual'));

-- One call per season gives its episodes; match is reset when an episode joins the season.
ALTER TABLE season ADD COLUMN title TEXT;
ALTER TABLE season ADD COLUMN overview TEXT;
ALTER TABLE season ADD COLUMN poster_path TEXT;
ALTER TABLE season ADD COLUMN match TEXT CHECK (match IN ('auto', 'none'));

ALTER TABLE episode ADD COLUMN overview TEXT;
ALTER TABLE episode ADD COLUMN air_date TEXT; -- YYYY-MM-DD
ALTER TABLE episode ADD COLUMN tmdb_id INTEGER;

CREATE TABLE genre (
    id INTEGER PRIMARY KEY,
    name TEXT NOT NULL UNIQUE
);
CREATE TABLE movie_genre (
    movie_id INTEGER NOT NULL REFERENCES movie (id) ON DELETE CASCADE,
    genre_id INTEGER NOT NULL REFERENCES genre (id) ON DELETE CASCADE,
    PRIMARY KEY (movie_id, genre_id)
);
CREATE TABLE series_genre (
    series_id INTEGER NOT NULL REFERENCES series (id) ON DELETE CASCADE,
    genre_id INTEGER NOT NULL REFERENCES genre (id) ON DELETE CASCADE,
    PRIMARY KEY (series_id, genre_id)
);
-- The main cast, in billing order (position 0 first).
CREATE TABLE movie_cast (
    movie_id INTEGER NOT NULL REFERENCES movie (id) ON DELETE CASCADE,
    position INTEGER NOT NULL,
    name TEXT NOT NULL,
    character TEXT,
    PRIMARY KEY (movie_id, position)
);
CREATE TABLE series_cast (
    series_id INTEGER NOT NULL REFERENCES series (id) ON DELETE CASCADE,
    position INTEGER NOT NULL,
    name TEXT NOT NULL,
    character TEXT,
    PRIMARY KEY (series_id, position)
);
