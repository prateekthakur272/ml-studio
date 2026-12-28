import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const schemaVersion = 4;

/// One list of statements per schema version. Append only; never edit.
const _migrations = <List<String>>[
  [
    '''
    CREATE TABLE projects (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      root_path TEXT NOT NULL UNIQUE,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL,
      last_opened_at INTEGER NOT NULL,
      schema_version INTEGER NOT NULL
    )''',
    '''
    CREATE TABLE artifacts (
      id TEXT PRIMARY KEY,
      project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
      display_name TEXT NOT NULL,
      uri TEXT NOT NULL,
      format TEXT NOT NULL,
      artifact_kind TEXT NOT NULL,
      size_bytes INTEGER NOT NULL,
      checksum TEXT,
      created_at INTEGER NOT NULL,
      availability_status TEXT NOT NULL
    )''',
    '''
    CREATE TABLE tasks (
      id TEXT PRIMARY KEY,
      project_id TEXT REFERENCES projects(id) ON DELETE CASCADE,
      task_type TEXT NOT NULL,
      status TEXT NOT NULL,
      worker_id TEXT,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL,
      error_json TEXT
    )''',
    'CREATE INDEX artifacts_by_project ON artifacts(project_id)',
    'CREATE INDEX tasks_by_project ON tasks(project_id)',
    'CREATE INDEX tasks_by_status ON tasks(status)',
    'CREATE INDEX tasks_by_created ON tasks(created_at)',
  ],
  [
    '''
    CREATE TABLE models (
      id TEXT PRIMARY KEY,
      project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
      artifact_id TEXT NOT NULL REFERENCES artifacts(id) ON DELETE CASCADE,
      name TEXT NOT NULL,
      framework TEXT,
      framework_version TEXT,
      support_level TEXT NOT NULL,
      metadata_json TEXT NOT NULL,
      created_at INTEGER NOT NULL
    )''',
    'CREATE INDEX models_by_project ON models(project_id)',
    'CREATE UNIQUE INDEX artifacts_by_uri ON artifacts(project_id, uri)',
  ],
  [
    '''
    CREATE TABLE datasets (
      id TEXT PRIMARY KEY,
      project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
      name TEXT NOT NULL,
      path TEXT NOT NULL,
      format TEXT NOT NULL,
      task TEXT NOT NULL,
      sample_count INTEGER NOT NULL,
      class_count INTEGER NOT NULL,
      fingerprint TEXT NOT NULL,
      split_json TEXT,
      created_at INTEGER NOT NULL
    )''',
    'CREATE UNIQUE INDEX datasets_by_path ON datasets(project_id, path)',
  ],
  [
    '''
    CREATE TABLE evaluations (
      id TEXT PRIMARY KEY,
      project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
      model_name TEXT NOT NULL,
      dataset_id TEXT NOT NULL,
      dataset_name TEXT NOT NULL,
      task TEXT NOT NULL,
      split TEXT NOT NULL,
      status TEXT NOT NULL,
      result_path TEXT NOT NULL,
      metrics_json TEXT,
      error TEXT,
      created_at INTEGER NOT NULL
    )''',
    'CREATE INDEX evaluations_by_project ON evaluations(project_id)',
  ],
];

/// The app's own database: which projects it has opened. Everything about a
/// project (models, datasets, runs, tasks) is in the project's own database,
/// so it travels with the folder and survives losing this one.
///
/// Older versions kept project data here too; those tables remain and are
/// emptied into a project's database the first time the project is opened.

/// Opens the app's database. Queries run in a background isolate.
Future<Database> openMetadataDatabase(String path, {DatabaseFactory? factory}) {
  sqfliteFfiInit();
  return (factory ?? databaseFactoryFfi).openDatabase(
    path,
    options: OpenDatabaseOptions(
      version: schemaVersion,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, version) => _migrate(db, 0, version),
      onUpgrade: _migrate,
      // A database written by a newer release must not be modified.
      onDowngrade: (db, from, to) =>
          throw StateError('database version $from is newer than $to'),
    ),
  );
}

Future<void> _migrate(Database db, int from, int to) async {
  for (var version = from; version < to; version++) {
    for (final statement in _migrations[version]) {
      await db.execute(statement);
    }
  }
}

const projectSchemaVersion = 2;

/// One list of statements per schema version of a project's database.
const _projectMigrations = <List<String>>[
  [
    '''
    CREATE TABLE artifacts (
      id TEXT PRIMARY KEY,
      project_id TEXT NOT NULL,
      display_name TEXT NOT NULL,
      uri TEXT NOT NULL,
      format TEXT NOT NULL,
      artifact_kind TEXT NOT NULL,
      size_bytes INTEGER NOT NULL,
      checksum TEXT,
      created_at INTEGER NOT NULL,
      availability_status TEXT NOT NULL
    )''',
    '''
    CREATE TABLE models (
      id TEXT PRIMARY KEY,
      project_id TEXT NOT NULL,
      artifact_id TEXT NOT NULL REFERENCES artifacts(id) ON DELETE CASCADE,
      name TEXT NOT NULL,
      framework TEXT,
      framework_version TEXT,
      support_level TEXT NOT NULL,
      metadata_json TEXT NOT NULL,
      created_at INTEGER NOT NULL
    )''',
    '''
    CREATE TABLE tasks (
      id TEXT PRIMARY KEY,
      project_id TEXT,
      task_type TEXT NOT NULL,
      status TEXT NOT NULL,
      worker_id TEXT,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL,
      error_json TEXT
    )''',
    '''
    CREATE TABLE datasets (
      id TEXT PRIMARY KEY,
      project_id TEXT NOT NULL,
      name TEXT NOT NULL,
      path TEXT NOT NULL,
      format TEXT NOT NULL,
      task TEXT NOT NULL,
      sample_count INTEGER NOT NULL,
      class_count INTEGER NOT NULL,
      fingerprint TEXT NOT NULL,
      split_json TEXT,
      created_at INTEGER NOT NULL
    )''',
    '''
    CREATE TABLE evaluations (
      id TEXT PRIMARY KEY,
      project_id TEXT NOT NULL,
      model_name TEXT NOT NULL,
      dataset_id TEXT NOT NULL,
      dataset_name TEXT NOT NULL,
      task TEXT NOT NULL,
      split TEXT NOT NULL,
      status TEXT NOT NULL,
      result_path TEXT NOT NULL,
      metrics_json TEXT,
      error TEXT,
      created_at INTEGER NOT NULL
    )''',
    'CREATE UNIQUE INDEX artifacts_by_uri ON artifacts(uri)',
    'CREATE UNIQUE INDEX datasets_by_path ON datasets(path)',
  ],
  [
    '''
    CREATE TABLE training_runs (
      id TEXT PRIMARY KEY,
      project_id TEXT NOT NULL,
      name TEXT NOT NULL,
      architecture TEXT NOT NULL,
      dataset_id TEXT NOT NULL,
      dataset_name TEXT NOT NULL,
      status TEXT NOT NULL,
      run_dir TEXT NOT NULL,
      config_json TEXT NOT NULL,
      epochs INTEGER NOT NULL,
      best_epoch INTEGER,
      best_val_acc REAL,
      model_name TEXT,
      error TEXT,
      created_at INTEGER NOT NULL
    )''',
  ],
];

/// Opens a project's database, at `<folder>/.mlstudio/project.db`.
Future<Database> openProjectDatabase(String path, {DatabaseFactory? factory}) {
  sqfliteFfiInit();
  return (factory ?? databaseFactoryFfi).openDatabase(
    path,
    options: OpenDatabaseOptions(
      version: projectSchemaVersion,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, version) async {
        for (var v = 0; v < version; v++) {
          for (final statement in _projectMigrations[v]) {
            await db.execute(statement);
          }
        }
      },
      onUpgrade: (db, from, to) async {
        for (var v = from; v < to; v++) {
          for (final statement in _projectMigrations[v]) {
            await db.execute(statement);
          }
        }
      },
      // A project written by a newer release must not be modified.
      onDowngrade: (db, from, to) =>
          throw StateError('project database version $from is newer than $to'),
    ),
  );
}
