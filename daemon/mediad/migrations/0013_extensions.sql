-- Installed extensions (#383, ADR 0006 section 7). The manifest fields are copied from the validated
-- package; the code stays in `path`, the files are never stored here (ADR 0005, section 3).
CREATE TABLE extension (
    id TEXT PRIMARY KEY, -- the manifest id, a reverse domain name
    name TEXT NOT NULL,
    version TEXT NOT NULL,
    type TEXT NOT NULL,
    api_version INTEGER NOT NULL,
    author TEXT NOT NULL,
    path TEXT NOT NULL, -- install folder, ~/.mediad/extensions/<id>
    state TEXT NOT NULL CHECK (state IN ('installed', 'running', 'stopped', 'failed')),
    installed_at TEXT NOT NULL
);
-- What the user accepted at install time (#142); every call of the extension is checked against it.
CREATE TABLE extension_permission (
    extension_id TEXT NOT NULL REFERENCES extension (id) ON DELETE CASCADE,
    permission TEXT NOT NULL,
    granted_at TEXT NOT NULL,
    PRIMARY KEY (extension_id, permission)
);
