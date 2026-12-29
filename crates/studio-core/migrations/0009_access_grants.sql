-- Files and folders outside a project that the person allowed it to read (a model in Downloads, a dataset on another
-- disk). The project's services run in a sandbox that cannot read the home folder except what is listed here, in the
-- project's own folder and in its manifest.
CREATE TABLE access_grants (
  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  path       TEXT NOT NULL,
  granted_at INTEGER NOT NULL,
  PRIMARY KEY (project_id, path)
);
