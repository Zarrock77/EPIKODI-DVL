-- Videos given by a `source` extension (#463). `source.kind` gets the value 'extension'. Its CHECK
-- cannot be changed in place, and dropping `source` would delete every media by cascade: the column
-- is replaced instead. The source of an extension goes with it, its media and catalogue rows too.
ALTER TABLE source RENAME COLUMN kind TO old_kind;
ALTER TABLE source ADD COLUMN kind TEXT NOT NULL DEFAULT 'local' CHECK (kind IN ('local', 'webdav', 'extension'));
UPDATE source SET kind = old_kind;
ALTER TABLE source DROP COLUMN old_kind;
ALTER TABLE source ADD COLUMN extension_id TEXT REFERENCES extension (id) ON DELETE CASCADE;
CREATE UNIQUE INDEX source_extension ON source (extension_id);
-- For such a video, `media.path` holds the id the extension gives it, `url` the https address the
-- player opens, and its licence and author are shown with it. All three are NULL for a file.
ALTER TABLE media ADD COLUMN url TEXT;
ALTER TABLE media ADD COLUMN license TEXT;
ALTER TABLE media ADD COLUMN author TEXT;
