-- Datasets are not part of a project: they stay where they are and are mounted by path, read-only. A mount gives a
-- dataset a name in this project (the name workflows and runs use), on this computer. A project file can declare the
-- names; each computer mounts them where it keeps the data.
CREATE TABLE dataset_mounts (
  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  name       TEXT NOT NULL,
  path       TEXT NOT NULL,
  mounted_at INTEGER NOT NULL,
  PRIMARY KEY (project_id, name)
);
