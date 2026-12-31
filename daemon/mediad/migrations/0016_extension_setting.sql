-- The values the user gave to the settings of an extension (#461). A setting without a row has the
-- default of the manifest. The same for every profile, and in clear: the manifest refuses a setting
-- that names a secret (ADR 0006, section 5). Deleted with the extension.
CREATE TABLE extension_setting (
    extension_id TEXT NOT NULL REFERENCES extension (id) ON DELETE CASCADE,
    setting_id TEXT NOT NULL, -- the `id` of the setting in the manifest
    value TEXT NOT NULL, -- JSON: a text or a number
    PRIMARY KEY (extension_id, setting_id)
);
