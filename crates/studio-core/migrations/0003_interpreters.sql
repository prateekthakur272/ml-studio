-- The Python interpreter a project uses (one per project).
CREATE TABLE project_interpreters (
  project_id  TEXT PRIMARY KEY REFERENCES projects(id) ON DELETE CASCADE,
  path        TEXT NOT NULL,
  kind        TEXT NOT NULL,
  selected_at INTEGER NOT NULL
);
