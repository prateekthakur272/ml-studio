-- One go at a workflow: the definition as it was when started (it may be edited later), and the state of
-- each step (status, the run it started, its output). The runs themselves are in `runs`.
CREATE TABLE workflow_runs (
  id            TEXT PRIMARY KEY,
  project_id    TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  workflow_name TEXT NOT NULL,
  status        TEXT NOT NULL,
  definition    TEXT NOT NULL,
  state         TEXT NOT NULL,
  created_at    INTEGER NOT NULL,
  finished_at   INTEGER
);
CREATE INDEX workflow_runs_by_project ON workflow_runs (project_id, created_at DESC);
