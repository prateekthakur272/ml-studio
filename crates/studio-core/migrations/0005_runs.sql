-- Training, evaluation and conversion runs of a project: what was asked (config), how it went (status,
-- per-epoch metrics, log tail) and what it made (output). Rows outlive the process that did the work.
CREATE TABLE runs (
  id          TEXT PRIMARY KEY,
  project_id  TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  kind        TEXT NOT NULL,
  name        TEXT NOT NULL,
  status      TEXT NOT NULL,
  config      TEXT NOT NULL,
  metrics     TEXT NOT NULL DEFAULT '[]',
  details     TEXT NOT NULL DEFAULT '{}',
  log_tail    TEXT NOT NULL DEFAULT '',
  run_dir     TEXT NOT NULL,
  output      TEXT,
  error       TEXT,
  progress    REAL NOT NULL DEFAULT 0,
  resumed_from TEXT,
  created_at  INTEGER NOT NULL,
  finished_at INTEGER
);
CREATE INDEX runs_by_project ON runs (project_id, created_at DESC);
