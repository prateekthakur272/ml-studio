//! What an agent can do, as a table: each tool is one command of the host. A tool that only reads is `Read`; one that
//! writes, runs code or starts work is `Act` and waits for the person. What would widen the sandbox (granting access,
//! trusting a manifest, choosing an interpreter, terminals, settings) is not in the table at all.

use serde_json::{json, Map, Value};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Class {
    Read,
    Act,
}

pub type MapFn = fn(Value) -> Result<Value, String>;

pub struct ToolDef {
    pub name: &'static str,
    pub class: Class,
    /// The host command that does the work.
    pub command: &'static str,
    pub description: &'static str,
    pub schema: Value,
    /// Arguments of the tool -> arguments of the command, when they differ.
    pub map: Option<MapFn>,
    /// The command streams (kernel output); the items are collected into the result.
    pub stream: bool,
}

fn text(description: &str) -> Value {
    json!({"type": "string", "description": description})
}
fn number(description: &str) -> Value {
    json!({"type": "integer", "description": description})
}
fn flag(description: &str) -> Value {
    json!({"type": "boolean", "description": description})
}
fn object(description: &str) -> Value {
    json!({"type": "object", "description": description})
}

const PROJECT: &str = "The project: the full path of its folder, as projects_list gives it.";

fn tool(
    name: &'static str,
    class: Class,
    command: &'static str,
    description: &'static str,
    properties: Vec<(&str, Value)>,
    required: &[&str],
) -> ToolDef {
    let properties: Map<String, Value> = properties
        .into_iter()
        .map(|(k, v)| (k.to_string(), v))
        .collect();
    ToolDef {
        name,
        class,
        command,
        description,
        schema: json!({
            "type": "object",
            "properties": properties,
            "required": required,
            "additionalProperties": false,
        }),
        map: None,
        stream: false,
    }
}

fn with_map(mut def: ToolDef, map: MapFn) -> ToolDef {
    def.map = Some(map);
    def
}

fn project() -> (&'static str, Value) {
    ("projectId", text(PROJECT))
}

fn path_in(description: &str) -> (&'static str, Value) {
    ("path", text(description))
}

fn only_object(args: Value) -> Result<Map<String, Value>, String> {
    match args {
        Value::Object(map) => Ok(map),
        _ => Err("The arguments must be an object.".into()),
    }
}

/// Moves the named keys of the arguments into one object under `key`.
fn wrap(args: Value, key: &str) -> Result<Value, String> {
    Ok(json!({ key: Value::Object(only_object(args)?) }))
}

fn search_args(args: Value) -> Result<Value, String> {
    let a = only_object(args)?;
    let get = |k: &str| a.get(k).cloned();
    Ok(json!({
        "projectId": get("projectId"),
        "query": {
            "pattern": get("pattern"),
            "regex": get("regex").unwrap_or(json!(false)),
            "caseSensitive": get("caseSensitive").unwrap_or(json!(false)),
            "wholeWord": get("wholeWord").unwrap_or(json!(false)),
        },
        "limit": get("limit").unwrap_or(json!(200)),
    }))
}

fn sample_args(args: Value) -> Result<Value, String> {
    let mut a = only_object(args)?;
    a.entry("split").or_insert(json!(""));
    a.entry("problemsOnly").or_insert(json!(false));
    a.entry("offset").or_insert(json!(0));
    a.entry("limit").or_insert(json!(50));
    Ok(Value::Object(a))
}

fn run_args(args: Value) -> Result<Value, String> {
    wrap(args, "start")
}

fn register_args(args: Value) -> Result<Value, String> {
    wrap(args, "request")
}

fn table_page_args(args: Value) -> Result<Value, String> {
    let mut a = only_object(args)?;
    let query = a.remove("query").unwrap_or_else(|| json!({}));
    let mut query = only_object(query)?;
    query.entry("offset").or_insert(json!(0));
    query.entry("limit").or_insert(json!(50));
    a.insert("query".into(), Value::Object(query));
    Ok(Value::Object(a))
}

/// The command name of a tool the server answers itself (no host command).
pub const LOCAL: &str = "";

const DOCS: &str = "https://github.com/prateekthakur272/ml-studio/blob/main";

/// What `help` points to: a topic, what the page covers, where it is. The pages are the repository's own, so the help
/// is never a second copy that can go stale.
pub const TOPICS: &[(&str, &str, &str)] = &[
    ("overview", "What ML Studio is and how it is built: the app, the Rust host and the Python runtime.", "docs/ARCHITECTURE.md"),
    ("user-manual", "How to do things in the app: projects, models, the playground, datasets, training, evaluation, workflows, notebooks, environment, agents.", "docs/user-manual.md"),
    ("features", "Every feature, screen by screen.", "docs/features.md"),
    ("project-file", "A project's folder and its files: the manifest (projectspec.json), dataset mounts, workflows, presets, and the settings a training or evaluation takes (`with`/`config` keys such as dataset, model, epochs, split).", "docs/project-file.md"),
    ("getting-started", "Running the app from source.", "docs/getting-started.md"),
    ("troubleshooting", "Logs, the data folder, and common problems.", "docs/troubleshooting.md"),
    ("tools", "The tools this server offers, with their input schemas (JSON).", "contracts/mcp/tools.json"),
    ("agents", "How the agent server works: what is read freely, what asks the person, what is never offered.", "crates/studio-mcp/README.md"),
    ("decisions", "Why things are the way they are, one numbered decision at a time.", "DECISIONS.md"),
];

/// The `help` answer: every topic, or one.
pub fn help(args: &Value) -> Value {
    let topic = args.get("topic").and_then(Value::as_str);
    let row = |(name, about, path): &(&str, &str, &str)| {
        json!({"topic": name, "about": about, "url": format!("{DOCS}/{path}"),
               "raw": format!("{}/{path}", DOCS.replace("github.com", "raw.githubusercontent.com").replace("/blob/", "/"))})
    };
    let chosen: Vec<Value> = TOPICS
        .iter()
        .filter(|t| topic.is_none_or(|w| t.0 == w))
        .map(row)
        .collect();
    if chosen.is_empty() {
        return json!({"error": format!("There is no topic {}.", topic.unwrap_or("")),
                      "topics": TOPICS.iter().map(|t| t.0).collect::<Vec<_>>()});
    }
    json!({
        "note": "These are ML Studio's own pages on GitHub. Fetch the url (or raw, for plain text) to read one. Start with project-file for what a run's settings take, and user-manual for how the app is used.",
        "pages": chosen,
    })
}

/// Every tool. Names are what an agent sees; they do not change once published.
pub fn all() -> Vec<ToolDef> {
    use Class::{Act, Read};
    let mut streaming = tool(
        "notebook_execute",
        Act,
        "notebook_execute",
        "Runs code in the notebook's kernel (start it first with notebook_start) and returns what it printed and made. The code runs in the project's own sandboxed environment, with no network unless the project's approved manifest allows it.",
        vec![project(), path_in("The notebook, a path from the project folder."), ("code", text("The Python code of one cell."))],
        &["projectId", "path", "code"],
    );
    streaming.stream = true;
    vec![
        tool("help", Read, LOCAL, "Where to read how ML Studio works and how to use it: links to its documentation on GitHub (user manual, project file and run settings, features). Call it first when unsure how something is done.", vec![("topic", text("One topic, for example project-file or user-manual; leave out for all of them."))], &[]),
        tool("projects_list", Read, "list_projects", "The projects ML Studio knows. Their id is their folder's full path; every other tool takes it as projectId.", vec![], &[]),
        tool("project_check", Read, "project_check", "What is wrong with the project's records: runs, models and files that cannot be read. Empty means nothing.", vec![project()], &["projectId"]),
        tool("project_manifest", Read, "project_manifest", "The project's manifest (projectspec.json): what it asks for and whether the person approved it.", vec![project()], &["projectId"]),
        tool("environment_info", Read, "env_state", "The project's Python environment: its interpreter and installed packages.", vec![project()], &["projectId"]),
        tool("runtime_info", Read, "runtime_info", "What the app's runtime offers (formats it reads, providers it runs models on).", vec![("projectId", text(PROJECT))], &[]),
        tool("resources_snapshot", Read, "resource_snapshot", "The machine's load now: CPU, memory, GPUs, the disk the project is on, and the project's own processes.", vec![project()], &["projectId"]),
        tool("processes_list", Read, "list_processes", "The processes the project has running.", vec![project()], &["projectId"]),
        tool("files_list", Read, "list_dir", "The entries of a folder of the project ('' for its root).", vec![project(), path_in("A folder, a path from the project folder.")], &["projectId", "path"]),
        tool("files_read", Read, "read_file", "A text file of the project. Large files are cut and say so.", vec![project(), path_in("A file, a path from the project folder.")], &["projectId", "path"]),
        with_map(tool("files_search", Read, "search_text", "Finds text in the project's files.", vec![project(), ("pattern", text("What to find.")), ("regex", flag("The pattern is a regular expression.")), ("caseSensitive", flag("Match case.")), ("wholeWord", flag("Whole words only.")), ("limit", number("Most matches to return (default 200)."))], &["projectId", "pattern"]), search_args),
        tool("git_status", Read, "git_status", "The project's git status: changed files and the branch.", vec![project()], &["projectId"]),
        tool("datasets_list", Read, "dataset_mounts", "The datasets mounted in the project, by name and path.", vec![project()], &["projectId"]),
        tool("dataset_describe", Read, "dataset_describe", "What a dataset is: its format and task, classes with counts per split, and problems found (duplicates, missing labels, odd sizes).", vec![project(), path_in("The dataset's folder, as datasets_list gives it.")], &["projectId", "path"]),
        with_map(tool("dataset_samples", Read, "dataset_samples", "A page of a dataset's samples with their labels and problems.", vec![project(), path_in("The dataset's folder."), ("split", text("train, val, test, or empty for all.")), ("classIndex", number("Only this class.")), ("problemsOnly", flag("Only samples with a problem.")), ("offset", number("First sample (default 0).")), ("limit", number("How many (default 50)."))], &["projectId", "path"]), sample_args),
        tool("model_inspect", Read, "inspect_artifact", "Reads a model or weights file: format, size, inputs and outputs, parameters.", vec![project(), path_in("A model file, a path from the project folder.")], &["projectId", "path"]),
        tool("model_overview", Read, "model_overview", "A model's structure summarised: operators, parameters, its largest tensors.", vec![project(), path_in("A model file.")], &["projectId", "path"]),
        tool("model_graph", Read, "model_graph", "A model's graph: nodes, their operators and connections.", vec![project(), path_in("A model file.")], &["projectId", "path"]),
        tool("tensor_stats", Read, "tensor_stats", "Statistics of one weight tensor of a model: shape, min, max, mean, spread, zeros.", vec![project(), path_in("A model file."), ("tensorName", text("The tensor's name, as model_overview lists it."))], &["projectId", "path", "tensorName"]),
        tool("registry_list", Read, "model_list", "The project's model registry: versions, stages and notes.", vec![project()], &["projectId"]),
        tool("runs_list", Read, "run_list", "The project's training and evaluation runs, newest first, with status and progress.", vec![project()], &["projectId"]),
        tool("run_get", Read, "run_get", "One run: its settings, status, progress, metrics so far and the end of its log. Poll this while a run goes.", vec![("runId", text("The run's id, as runs_list gives it."))], &["runId"]),
        tool("evaluation_report", Read, "evaluation_report", "A finished evaluation's report: scores, per-class results and its worst samples.", vec![("runId", text("An evaluation run's id."))], &["runId"]),
        tool("tables_describe", Read, "table_describe", "A table file (CSV, Parquet, JSON lines): its columns and size.", vec![project(), path_in("The file.")], &["projectId", "path"]),
        with_map(tool("tables_page", Read, "table_page", "A page of rows of a table file, with sorting, search and filters.", vec![project(), path_in("The file."), ("query", object("{offset, limit, sort:{column,descending}, search, filters:[{column, op, value}]}; op is eq, ne, lt, le, gt, ge, contains, startswith, isnull or notnull."))], &["projectId", "path"]), table_page_args),
        tool("tables_profile", Read, "table_profile", "Statistics of a table's columns: types, missing values, ranges, most common values.", vec![project(), path_in("The file."), ("columns", json!({"type": "array", "items": {"type": "string"}, "description": "Only these columns."}))], &["projectId", "path"]),
        tool("workflows_list", Read, "workflow_list", "The project's saved workflows (chains of runs).", vec![project()], &["projectId"]),
        tool("files_write", Act, "write_file", "Writes a text file of the project (a script, a config, notes). The file is replaced whole.", vec![project(), path_in("A path from the project folder."), ("text", text("The new content.")), ("expectedModified", number("The file's modified time as files_read gave it; the write is refused if it changed since."))], &["projectId", "path", "text"]),
        tool("files_create", Act, "create_entry", "Makes an empty file or a folder in the project.", vec![project(), path_in("A path from the project folder."), ("directory", flag("Make a folder."))], &["projectId", "path", "directory"]),
        tool("files_rename", Act, "rename_entry", "Moves or renames a file or folder inside the project.", vec![project(), ("from", text("The path now.")), ("to", text("The new path."))], &["projectId", "from", "to"]),
        tool("files_delete", Act, "delete_entry", "Deletes a file or folder of the project.", vec![project(), path_in("A path from the project folder.")], &["projectId", "path"]),
        with_map(tool("run_start", Act, "run_start", "Starts a training or an evaluation as the person would from the New run dialog. Returns the run at once; follow it with run_get. The project's approved manifest and the sandbox still decide what the run may touch.", vec![project(), ("kind", text("train or evaluate.")), ("name", text("A name for the run.")), ("config", object("What the task takes: dataset, model, epochs and so on. Paths are full paths."))], &["projectId", "kind", "name", "config"]), run_args),
        tool("run_cancel", Act, "run_cancel", "Stops a running run.", vec![("runId", text("The run's id."))], &["runId"]),
        tool("run_resume", Act, "run_resume", "Continues a stopped training from its last checkpoint, as a new run.", vec![("runId", text("The stopped run's id."))], &["runId"]),
        tool("workflow_start", Act, "workflow_start", "Starts a saved workflow.", vec![project(), ("name", text("The workflow's name."))], &["projectId", "name"]),
        tool("playground_run", Act, "playground_run", "Runs a model on one picture and returns what it found.", vec![project(), path_in("A model file."), ("imagePath", text("A picture, a full path the project may read.")), ("options", object("Run options: confidence, provider and so on; {} for the defaults."))], &["projectId", "path", "imagePath", "options"]),
        tool("notebook_start", Act, "notebook_start", "Starts the kernel of a notebook in the project's environment.", vec![project(), path_in("The notebook, a path from the project folder.")], &["projectId", "path"]),
        streaming,
        tool("dataset_mount", Act, "dataset_mount", "Mounts a dataset folder into the project (it is read where it is, not copied).", vec![project(), path_in("The dataset folder's full path."), ("name", text("A label for it."))], &["projectId", "path"]),
        with_map(tool("registry_register", Act, "model_register", "Adds a model to the registry, from a file or from a finished training.", vec![project(), ("name", text("The model's name.")), ("path", text("A model file's full path.")), ("runId", text("Or the training run that made it.")), ("tags", json!({"type": "array", "items": {"type": "string"}})), ("notes", text("Notes."))], &["projectId", "name"]), register_args),
        tool("registry_set_stage", Act, "model_set_stage", "Moves a registered model version to a stage (for example staging or production).", vec![("id", text("The version's id, as registry_list gives it.")), ("stage", text("The stage."))], &["id", "stage"]),
    ]
}

pub fn find(name: &str) -> Option<ToolDef> {
    all().into_iter().find(|t| t.name == name)
}

/// The `tools/list` answer.
pub fn list() -> Value {
    let tools: Vec<Value> = all()
        .into_iter()
        .map(|t| {
            let hint = match t.class {
                Class::Read => "Reads only.",
                Class::Act => {
                    "Changes something or starts work: the person is asked in the app first."
                }
            };
            json!({
                "name": t.name,
                "description": format!("{} {hint}", t.description),
                "inputSchema": t.schema,
                "annotations": {
                    "readOnlyHint": t.class == Class::Read,
                    "openWorldHint": false,
                },
            })
        })
        .collect();
    json!({ "tools": tools })
}
