-- Image cache (#279, ADR 0005 section 4): one row per provider image, its two files in cache/images/.
-- A file column is NULL until the file is downloaded, and again once it is evicted (#280).
CREATE TABLE image (
    id INTEGER PRIMARY KEY,
    url TEXT NOT NULL UNIQUE, -- provider URL at the original size
    thumb_file TEXT,
    large_file TEXT,
    bytes INTEGER NOT NULL DEFAULT 0, -- size of the files on disk
    last_used_at TEXT NOT NULL
);
CREATE INDEX image_last_used ON image (last_used_at);

ALTER TABLE movie ADD COLUMN poster_image_id INTEGER REFERENCES image (id) ON DELETE SET NULL;
ALTER TABLE movie ADD COLUMN backdrop_image_id INTEGER REFERENCES image (id) ON DELETE SET NULL;
ALTER TABLE series ADD COLUMN poster_image_id INTEGER REFERENCES image (id) ON DELETE SET NULL;
ALTER TABLE series ADD COLUMN backdrop_image_id INTEGER REFERENCES image (id) ON DELETE SET NULL;
ALTER TABLE season ADD COLUMN poster_image_id INTEGER REFERENCES image (id) ON DELETE SET NULL;

-- The TMDB file paths stored by 0007 become image rows, downloaded at the next enrichment.
INSERT OR IGNORE INTO image (url, last_used_at)
SELECT 'https://image.tmdb.org/t/p/original' || path, strftime('%Y-%m-%dT%H:%M:%fZ', 'now') FROM (
    SELECT poster_path AS path FROM movie UNION SELECT backdrop_path FROM movie
    UNION SELECT poster_path FROM series UNION SELECT backdrop_path FROM series
    UNION SELECT poster_path FROM season
) WHERE path IS NOT NULL;
UPDATE movie SET
    poster_image_id = (SELECT id FROM image WHERE url = 'https://image.tmdb.org/t/p/original' || poster_path),
    backdrop_image_id = (SELECT id FROM image WHERE url = 'https://image.tmdb.org/t/p/original' || backdrop_path);
UPDATE series SET
    poster_image_id = (SELECT id FROM image WHERE url = 'https://image.tmdb.org/t/p/original' || poster_path),
    backdrop_image_id = (SELECT id FROM image WHERE url = 'https://image.tmdb.org/t/p/original' || backdrop_path);
UPDATE season SET
    poster_image_id = (SELECT id FROM image WHERE url = 'https://image.tmdb.org/t/p/original' || poster_path);

ALTER TABLE movie DROP COLUMN poster_path;
ALTER TABLE movie DROP COLUMN backdrop_path;
ALTER TABLE series DROP COLUMN poster_path;
ALTER TABLE series DROP COLUMN backdrop_path;
ALTER TABLE season DROP COLUMN poster_path;
