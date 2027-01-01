-- SmartBall Play backend v3 (docs/spec/backend.md §4). Portable SQL (SQLite now, Postgres later):
-- TEXT ids, ISO-8601 UTC timestamps as TEXT ("2026-11-09T03:04:05.123456Z", sorts as text),
-- booleans as INTEGER 0/1, JSON as TEXT.

CREATE TABLE owner (
  device_id     TEXT PRIMARY KEY,
  created_at    TEXT NOT NULL,
  last_seen_at  TEXT NOT NULL,
  ai_quota_day  INTEGER            -- per-device daily AI limit override; NULL = server default
);

CREATE TABLE profile (
  id          TEXT PRIMARY KEY,
  device_id   TEXT NOT NULL REFERENCES owner(device_id),
  nickname    TEXT NOT NULL,
  color       TEXT,
  created_at  TEXT NOT NULL,
  deleted_at  TEXT
);
CREATE INDEX profile_device ON profile(device_id);

CREATE TABLE ball (
  id            TEXT PRIMARY KEY,
  device_id     TEXT NOT NULL REFERENCES owner(device_id),
  chip_id       TEXT NOT NULL,
  ble_name      TEXT,
  nickname      TEXT,
  fw_version    TEXT,
  last_battery  INTEGER,
  created_at    TEXT NOT NULL,
  last_seen_at  TEXT NOT NULL,
  UNIQUE (device_id, chip_id)
);

CREATE TABLE catalog_game (
  id               TEXT PRIMARY KEY,   -- rule id
  rule_json        TEXT NOT NULL,
  version          INTEGER NOT NULL,
  sort             INTEGER NOT NULL,
  published        INTEGER NOT NULL DEFAULT 1,
  min_app_version  TEXT,
  updated_at       TEXT NOT NULL
);

CREATE TABLE my_game (
  id                  TEXT PRIMARY KEY,
  device_id           TEXT NOT NULL REFERENCES owner(device_id),
  rule_json           TEXT NOT NULL,
  rule_hash           TEXT NOT NULL,
  title               TEXT NOT NULL,
  game_type           TEXT NOT NULL,
  request_text        TEXT,
  source              TEXT NOT NULL,
  favorite            INTEGER NOT NULL DEFAULT 0,
  created_by_profile  TEXT,
  created_at          TEXT NOT NULL,
  deleted_at          TEXT,
  UNIQUE (device_id, rule_hash)
);

CREATE TABLE session (
  id           TEXT PRIMARY KEY,       -- app-made UUID (idempotency key)
  device_id    TEXT NOT NULL REFERENCES owner(device_id),
  game_ref     TEXT,
  title        TEXT,
  game_type    TEXT NOT NULL,
  mode         TEXT,
  rounds       INTEGER,
  started_at   TEXT,
  ended_at     TEXT,
  played_at    TEXT NOT NULL,          -- ended_at, else started_at, else server receive time
  ball_ids     TEXT,                   -- JSON array
  app_version  TEXT,
  created_at   TEXT NOT NULL
);
CREATE INDEX session_device_played ON session(device_id, played_at);

CREATE TABLE session_player (
  session_id        TEXT NOT NULL REFERENCES session(id),
  slot              INTEGER NOT NULL,
  profile_id        TEXT,
  name              TEXT,
  score             REAL,
  result            TEXT NOT NULL,
  metric_key        TEXT,
  metric_value      REAL,
  metric_unit       TEXT,
  higher_is_better  INTEGER,
  new_best          INTEGER NOT NULL DEFAULT 0,  -- stored so a re-send returns the same answer
  previous_best     REAL,
  PRIMARY KEY (session_id, slot)
);
CREATE INDEX session_player_profile ON session_player(profile_id);

CREATE TABLE best (
  profile_id        TEXT NOT NULL REFERENCES profile(id),
  game_type         TEXT NOT NULL,
  metric_key        TEXT NOT NULL,
  value             REAL NOT NULL,
  unit              TEXT,
  higher_is_better  INTEGER NOT NULL,
  session_id        TEXT NOT NULL,
  at                TEXT NOT NULL,
  PRIMARY KEY (profile_id, game_type, metric_key)
);

CREATE TABLE ai_request (
  id                TEXT PRIMARY KEY,
  device_id         TEXT NOT NULL REFERENCES owner(device_id),
  profile_id        TEXT,
  kind              TEXT NOT NULL,     -- generate | edit
  request_text      TEXT,              -- cleared after 30 days
  result_game_type  TEXT,
  source            TEXT,              -- llm | ai | fallback | offline | quota
  tokens_in         INTEGER,
  tokens_out        INTEGER,
  ms                INTEGER,
  created_at        TEXT NOT NULL
);
CREATE INDEX ai_request_device_created ON ai_request(device_id, created_at);
CREATE INDEX ai_request_created ON ai_request(created_at);
