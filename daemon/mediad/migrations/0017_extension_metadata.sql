-- Metadata given by a `metadata` extension (#465): who gave it (NULL for TMDB) and the notice to show
-- with it. No foreign key: the data and its notice stay when the extension is removed.
ALTER TABLE movie ADD COLUMN metadata_extension TEXT;
ALTER TABLE movie ADD COLUMN attribution TEXT;
ALTER TABLE series ADD COLUMN metadata_extension TEXT;
ALTER TABLE series ADD COLUMN attribution TEXT;
-- 1 while titles may have been marked not found without the answer of this extension (just installed,
-- stopped, failed): they are asked again when it starts.
ALTER TABLE extension ADD COLUMN titles_missed INTEGER NOT NULL DEFAULT 1 CHECK (titles_missed IN (0, 1));
