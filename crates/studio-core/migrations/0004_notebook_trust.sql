-- A notebook runs code, so it is trusted explicitly. What was trusted is the file's content (its hash):
-- if another program changes the file, it is no longer trusted.
CREATE TABLE notebook_trust (
  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  path       TEXT NOT NULL,
  sha256     TEXT NOT NULL,
  trusted_at INTEGER NOT NULL,
  PRIMARY KEY (project_id, path)
);
