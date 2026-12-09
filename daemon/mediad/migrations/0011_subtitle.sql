-- External subtitle files (#375): a `.srt`, `.vtt` or `.ass` file next to a video, found by the index.
-- Only the path is stored; its language and flags are read from the file name when the API answers
-- (docs/daemon/subtitles.md). Deleted with their video.
CREATE TABLE subtitle (
    id INTEGER PRIMARY KEY,
    media_id INTEGER NOT NULL REFERENCES media (id) ON DELETE CASCADE,
    path TEXT NOT NULL, -- inside the source of the video, as a scan returns it
    UNIQUE (media_id, path)
);
