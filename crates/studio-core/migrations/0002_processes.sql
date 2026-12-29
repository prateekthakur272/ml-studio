-- The process registry (supervisor::ProcessInfo as JSON, with the columns we query by).
CREATE TABLE processes (
  id          TEXT PRIMARY KEY,
  project_id  TEXT,
  job_id      TEXT,
  state       TEXT NOT NULL,
  created_at  INTEGER NOT NULL,
  info_json   TEXT NOT NULL
);
CREATE INDEX processes_project ON processes(project_id, created_at);
CREATE INDEX processes_state ON processes(state);
