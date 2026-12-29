-- The model registry: one row per registered version of a named model. The file itself is a copy in the
-- project's registry folder; sha256 says what was registered.
CREATE TABLE model_versions (
  id            TEXT PRIMARY KEY,
  project_id    TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  name          TEXT NOT NULL,
  version       INTEGER NOT NULL,
  file_name     TEXT NOT NULL,
  sha256        TEXT NOT NULL,
  size_bytes    INTEGER NOT NULL,
  stage         TEXT NOT NULL DEFAULT 'none',
  tags          TEXT NOT NULL DEFAULT '[]',
  notes         TEXT NOT NULL DEFAULT '',
  source_run_id TEXT,
  metrics       TEXT NOT NULL DEFAULT '{}',
  created_at    INTEGER NOT NULL,
  UNIQUE (project_id, name, version)
);
CREATE INDEX model_versions_by_project ON model_versions (project_id, name, version DESC);

-- The last number given to each name: a number is never given twice, even after its version was deleted.
CREATE TABLE model_counters (
  project_id   TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  name         TEXT NOT NULL,
  last_version INTEGER NOT NULL,
  PRIMARY KEY (project_id, name)
);
