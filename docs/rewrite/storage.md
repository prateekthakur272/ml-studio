# Storage

## Where things live

- **App database** (`<app data>/studio.db`, SQLite via SQLx, WAL): the project list, window/workspace
  state, app settings, plugin metadata, process and job history across projects.
- **Project data** (`<project>/.mlstudio/`): `project.db` (SQLite: models, datasets, runs, tasks,
  notebooks metadata; moves with the project, D-041), `python/` (uv project + `.venv`), `sandbox.json`,
  `logs/`, `artifacts/`, `checkpoints/`, `tmp/` (Arrow/mmap exchange files), `mlruns/` (MLflow).
- **DuckDB / Parquet:** query engine for datasets and metric analysis, run inside the dataset worker
  on project files; metrics are also appended to Parquet per run for fast comparison.

All access goes through repository traits (`ProjectStore`, `JobStore`, `ArtifactStore`), so
PostgreSQL and S3-compatible storage can replace the SQLite/filesystem implementations later.
Migrations are numbered SQL files run by SQLx at start; a failed migration stops the app with a
message, never silently continues.

## Schema proposal (app database)

```sql
CREATE TABLE projects (id TEXT PRIMARY KEY, name TEXT NOT NULL, root_path TEXT NOT NULL UNIQUE,
  created_at INTEGER NOT NULL, last_opened_at INTEGER, settings_json TEXT NOT NULL DEFAULT '{}');
CREATE TABLE workspaces (id TEXT PRIMARY KEY, project_id TEXT REFERENCES projects(id) ON DELETE CASCADE,
  window_state_json TEXT NOT NULL, layout_json TEXT NOT NULL, updated_at INTEGER NOT NULL);
CREATE TABLE settings (key TEXT PRIMARY KEY, value_json TEXT NOT NULL);
CREATE TABLE interpreters (id TEXT PRIMARY KEY, project_id TEXT REFERENCES projects(id) ON DELETE CASCADE,
  kind TEXT NOT NULL,            -- uv | venv | conda | system | custom | remote
  path TEXT NOT NULL, version TEXT, probed_at INTEGER, selected INTEGER NOT NULL DEFAULT 0);
CREATE TABLE processes (id TEXT PRIMARY KEY, parent_id TEXT, pid INTEGER, type TEXT NOT NULL,
  command TEXT NOT NULL, args_json TEXT NOT NULL, cwd TEXT, env_profile TEXT,
  project_id TEXT, job_id TEXT, backend TEXT NOT NULL DEFAULT 'local',
  status TEXT NOT NULL, exit_code INTEGER, created_at INTEGER NOT NULL,
  started_at INTEGER, exited_at INTEGER, log_path TEXT);
CREATE INDEX processes_project ON processes(project_id, created_at);
CREATE TABLE jobs (id TEXT PRIMARY KEY, project_id TEXT NOT NULL, kind TEXT NOT NULL,
  config_json TEXT NOT NULL, status TEXT NOT NULL, progress REAL, error TEXT,
  created_at INTEGER NOT NULL, started_at INTEGER, finished_at INTEGER,
  parent_job_id TEXT, process_id TEXT REFERENCES processes(id));
CREATE TABLE plugins (id TEXT PRIMARY KEY, version TEXT NOT NULL, manifest_json TEXT NOT NULL,
  granted_json TEXT NOT NULL DEFAULT '[]', enabled INTEGER NOT NULL DEFAULT 1);
```

## Project database

A project's own records are in the app database (`runs`, `workflow_runs`, `model_versions`, `manifest_trust`, `access_grants`,
`dataset_mounts`, `notebook_trust`; migrations 0001 to 0010 in `crates/studio-core`). Secrets are never stored in either
database (OS credential store).
