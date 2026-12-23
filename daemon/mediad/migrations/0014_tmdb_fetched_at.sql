-- When the TMDB data of a row was fetched (#514, ADR 0011): asked again once it is old, deleted before
-- it is 6 months old. NULL: nothing fetched (yet), or data that is not TMDB's (an embedded cover).
ALTER TABLE movie ADD COLUMN fetched_at TEXT;
ALTER TABLE series ADD COLUMN fetched_at TEXT;
ALTER TABLE season ADD COLUMN fetched_at TEXT;
ALTER TABLE image ADD COLUMN fetched_at TEXT;

-- What was asked before this migration has no date: it gets the start of the project, which no data
-- of a DVL database can be older than, so its 6 months never end later than they should. A row renamed
-- since (match back to NULL) still holds the data of its last answer: its TMDB id tells it.
UPDATE movie SET fetched_at = '2026-10-19T00:00:00+00:00' WHERE match IS NOT NULL OR tmdb_id IS NOT NULL;
UPDATE series SET fetched_at = '2026-10-19T00:00:00+00:00' WHERE match IS NOT NULL OR tmdb_id IS NOT NULL;
UPDATE season SET fetched_at = '2026-10-19T00:00:00+00:00'
WHERE match IS NOT NULL OR title IS NOT NULL OR overview IS NOT NULL OR poster_image_id IS NOT NULL;
UPDATE image SET fetched_at = '2026-10-19T00:00:00+00:00'
WHERE url LIKE 'https://image.tmdb.org/%' AND (thumb_file IS NOT NULL OR large_file IS NOT NULL);
