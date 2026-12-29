CREATE TABLE projects (
  id              TEXT PRIMARY KEY,
  name            TEXT NOT NULL,
  root_path       TEXT NOT NULL UNIQUE,
  created_at      INTEGER NOT NULL,
  last_opened_at  INTEGER,
  settings_json   TEXT NOT NULL DEFAULT '{}'
);

CREATE TABLE workspaces (
  project_id  TEXT PRIMARY KEY REFERENCES projects(id) ON DELETE CASCADE,
  layout_json TEXT NOT NULL,
  updated_at  INTEGER NOT NULL
);

CREATE TABLE settings (
  key        TEXT PRIMARY KEY,
  value_json TEXT NOT NULL
);
