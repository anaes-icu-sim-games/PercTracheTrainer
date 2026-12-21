-- PDT Trainer anonymous feedback. No names, logins or IP addresses are stored.
CREATE TABLE IF NOT EXISTS records (
    record_id    TEXT PRIMARY KEY,
    received_at  TEXT NOT NULL,
    kind         TEXT NOT NULL,
    session_code TEXT NOT NULL,
    game_version TEXT,
    platform     TEXT,
    client_time  TEXT,
    payload      TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_records_session ON records(session_code, received_at);
CREATE INDEX IF NOT EXISTS idx_records_kind ON records(kind);
