-- Paired phones (ADR 0004). IF NOT EXISTS keeps the databases created before the migrations (#26).
CREATE TABLE IF NOT EXISTS devices (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    token_hash BLOB NOT NULL
);
