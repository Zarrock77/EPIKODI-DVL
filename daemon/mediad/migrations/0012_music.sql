-- Music (#371, #372): what an audio file is, read from its tags or its folder tree (ADR 0005, section 3).
-- A track points to its media file, like a movie or an episode. mbid columns wait for MusicBrainz (#101),
-- lyrics for #126; locked = 1 is a user correction (#104): never overwritten.
CREATE TABLE artist (
    id INTEGER PRIMARY KEY,
    name TEXT NOT NULL UNIQUE, -- as tagged: "Bjork" and "Björk" stay two artists, nothing is guessed
    sort_name TEXT NOT NULL,
    mbid TEXT
);
CREATE TABLE album (
    id INTEGER PRIMARY KEY,
    artist_id INTEGER REFERENCES artist (id) ON DELETE SET NULL, -- the album artist, NULL when unknown
    title TEXT NOT NULL,
    sort_title TEXT NOT NULL,
    year INTEGER,
    mbid TEXT,
    cover_image_id INTEGER REFERENCES image (id) ON DELETE SET NULL,
    locked INTEGER NOT NULL DEFAULT 0 CHECK (locked IN (0, 1))
);
-- One album per album artist and title; an album without an artist is one album per title.
CREATE UNIQUE INDEX album_identity ON album (coalesce(artist_id, 0), title);
CREATE TABLE track (
    id INTEGER PRIMARY KEY,
    media_id INTEGER NOT NULL UNIQUE REFERENCES media (id) ON DELETE CASCADE,
    album_id INTEGER REFERENCES album (id) ON DELETE SET NULL,
    artist_id INTEGER REFERENCES artist (id) ON DELETE SET NULL,
    title TEXT NOT NULL,
    disc INTEGER,
    number INTEGER,
    duration_ms INTEGER,
    mbid TEXT,
    lyrics TEXT,
    locked INTEGER NOT NULL DEFAULT 0 CHECK (locked IN (0, 1))
);
CREATE INDEX track_album ON track (album_id);
CREATE INDEX track_artist ON track (artist_id);
CREATE TABLE album_genre (
    album_id INTEGER NOT NULL REFERENCES album (id) ON DELETE CASCADE,
    genre_id INTEGER NOT NULL REFERENCES genre (id) ON DELETE CASCADE,
    PRIMARY KEY (album_id, genre_id)
);
