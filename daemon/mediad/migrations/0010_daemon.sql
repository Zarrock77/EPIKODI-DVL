-- Identity of this daemon (#357): one row, created once and kept across restarts. Published as the `id`
-- of the mDNS TXT record and by GET /health, so a phone recognises the media center when its address
-- changes. Not a secret: it is announced to the whole local network.
CREATE TABLE daemon (
    id TEXT NOT NULL
);
INSERT INTO daemon (id) VALUES (lower(hex(randomblob(16))));
