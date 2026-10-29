-- Hash of the size and of the first and last 64 KB (#85), to follow a renamed file. NULL when unknown.
ALTER TABLE media ADD COLUMN fingerprint TEXT;
