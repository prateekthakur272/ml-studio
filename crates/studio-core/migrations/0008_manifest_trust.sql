-- A project's mlstudio.yaml can ask for things that run or expose something (a program as its Python,
-- network access, extra readable folders). What the person approved is a fingerprint of exactly those requests:
-- a file that asks for anything different is not approved.
CREATE TABLE manifest_trust (
  project_id  TEXT PRIMARY KEY REFERENCES projects(id) ON DELETE CASCADE,
  fingerprint TEXT NOT NULL,
  trusted_at  INTEGER NOT NULL
);
