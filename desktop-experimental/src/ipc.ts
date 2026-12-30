// The only place the UI talks to Rust. Every command is typed with the types
// generated from the Rust structs; errors always come out as `AppError`.
import type {
  AccessGrant,
  MountInfo,
  ConfigPreset,
  ConfigListing,
  Problem,
  ArtifactEntry,
  ArtifactList,
  DatasetSummary,
  EvaluationReport,
  InferenceResult,
  SampleDetail,
  SamplePage,
  AppError,
  AppSettings,
  ArtifactSummary,
  Diagnostic,
  Entry,
  EnvState,
  FileContent,
  GitStatus,
  Interpreter,
  KernelState,
  LspStarted,
  PlaygroundRun,
  ProcessInfo,
  Project,
  ResourceReport,
  Listing,
  ManifestStatus,
  ModelOverview,
  ModelVersion,
  RegisterModel,
  Run,
  StartRun,
  TensorPreview,
  Verdict,
  Workflow,
  WorkflowRun,
  SearchResult,
  ServerEvent,
  TableDescription,
  TablePage,
  TableProfile,
  TableQuery,
  TerminalEvent,
  TextQuery,
  WorkerStatus,
} from "@mlstudio/shared-types";
import { Channel, invoke as tauriInvoke } from "@tauri-apps/api/core";
import { isMountRequest, pathsOfError } from "./features/access/prompt";
import { listen, type UnlistenFn } from "@tauri-apps/api/event";

/** Whatever was thrown, as an AppError the UI can show. */
export function toAppError(thrown: unknown): AppError {
  if (typeof thrown === "object" && thrown !== null && "code" in thrown && "message" in thrown) {
    const e = thrown as AppError;
    return { code: e.code, message: String(e.message), details: e.details ?? null };
  }
  return {
    code: "INTERNAL",
    message: "Something went wrong.",
    details: typeof thrown === "string" ? thrown : thrown instanceof Error ? thrown.message : null,
  };
}

/** Set once by the window: asks the person whether a project may read some paths. */
let askForAccess: ((projectId: string, paths: string[], mount: boolean) => Promise<boolean>) | null = null;
export function setAccessAsker(asker: typeof askForAccess) {
  askForAccess = asker;
}

/** The project an action is for, wherever the caller put its id. */
function projectOf(args?: Record<string, unknown>): string | null {
  const direct = args?.projectId;
  if (typeof direct === "string") return direct;
  for (const nested of [args?.start, args?.request]) {
    const id = (nested as { projectId?: unknown } | undefined)?.projectId;
    if (typeof id === "string") return id;
  }
  return null;
}

/**
 * The one way to reach the host: every command goes by name through `host_call`, and the ones that stream (a channel
 * in their arguments) through `host_stream`. The commands and their rules are the host library's (`studio-host`),
 * the same ones the Flutter app calls. Only opening another window is the shell's own.
 */
async function invoke<T>(command: string, args?: Record<string, unknown>): Promise<T> {
  if (command === "open_project_window") return tauriInvoke<T>(command, args);
  const plain: Record<string, unknown> = {};
  let channel: Channel<unknown> | null = null;
  for (const [name, value] of Object.entries(args ?? {})) {
    if (value instanceof Channel) channel = value;
    else plain[name] = value;
  }
  return channel
    ? tauriInvoke<T>("host_stream", { command, args: plain, channel })
    : tauriInvoke<T>("host_call", { command, args: plain });
}

async function call<T>(command: string, args?: Record<string, unknown>): Promise<T> {
  for (let attempt = 0; ; attempt++) {
    try {
      return await invoke<T>(command, args);
    } catch (thrown) {
      const error = toAppError(thrown);
      // The project may not read something this action needs: ask, and if it is allowed, do the action again.
      const paths = error.code === "NEEDS_ACCESS" ? pathsOfError(error.details) : null;
      const projectId = projectOf(args);
      const mount = isMountRequest(error.details);
      if (paths && projectId && askForAccess && attempt < 2 && (await askForAccess(projectId, paths, mount))) {
        try {
          // A dataset is mounted; any other file is allowed.
          for (const path of paths) await invoke(mount ? "dataset_mount" : "access_grant", { projectId, path });
        } catch (granting) {
          throw toAppError(granting);
        }
        continue;
      }
      throw error;
    }
  }
}

export const ipc = {
  listProjects: () => call<Project[]>("list_projects"),
  /** Makes the folder `<location>/<name>`, starts the project in it and lists it. */
  createProject: (name: string, location: string) => call<Project>("create_project", { name, location }),
  /** The folder creating this project would make, or why it cannot be made. */
  projectFolderPreview: (name: string, location: string) => call<string>("project_folder_preview", { name, location }),
  openProject: (rootPath: string) => call<Project>("open_project", { rootPath }),
  renameProject: (id: string, name: string) => call<Project>("rename_project", { id, name }),
  removeProject: (id: string) => call<void>("remove_project", { id }),
  openProjectWindow: (id: string) => call<Project>("open_project_window", { id }),
  getSettings: () => call<AppSettings>("get_settings"),
  updateSettings: (settings: AppSettings) => call<AppSettings>("update_settings", { settings }),
  loadWorkspace: (projectId: string) => call<string | null>("load_workspace", { projectId }),
  /** A small piece of UI state the project remembers by name (kept in the project's folder). */
  projectStateGet: (projectId: string, key: string) => call<string | null>("project_state_get", { projectId, key }),
  projectStateSet: (projectId: string, key: string, valueJson: string) =>
    call<void>("project_state_set", { projectId, key, valueJson }),
  saveWorkspace: (projectId: string, layout: string) => call<void>("save_workspace", { projectId, layout }),

  /** Starts the user's shell in the project folder; output arrives on `onEvent`. */
  openTerminal: (projectId: string, rows: number, cols: number, onEvent: (e: TerminalEvent) => void) => {
    const output = new Channel<TerminalEvent>();
    output.onmessage = onEvent;
    return call<string>("open_terminal", { projectId, rows, cols, output });
  },
  attachTerminal: (id: string, onEvent: (e: TerminalEvent) => void) => {
    const output = new Channel<TerminalEvent>();
    output.onmessage = onEvent;
    return call<void>("attach_terminal", { id, output });
  },
  terminalInput: (id: string, data: string) => call<void>("terminal_input", { id, data }),
  terminalResize: (id: string, rows: number, cols: number) => call<void>("terminal_resize", { id, rows, cols }),
  listProcesses: (projectId: string) => call<ProcessInfo[]>("list_processes", { projectId }),
  processHistory: (projectId: string, limit?: number) => call<ProcessInfo[]>("process_history", { projectId, limit }),
  stopProcess: (id: string) => call<void>("stop_process", { id }),
  killProcess: (id: string) => call<void>("kill_process", { id }),

  // Python
  discoverInterpreters: (projectId: string) => call<Interpreter[]>("discover_interpreters", { projectId }),
  getInterpreter: (projectId: string) => call<Interpreter | null>("get_interpreter", { projectId }),
  selectInterpreter: (projectId: string, path: string, kind: string) =>
    call<Interpreter>("select_interpreter", { projectId, path, kind }),
  envState: (projectId: string) => call<EnvState>("env_state", { projectId }),
  /** Starts a change in the background; progress and the end arrive as events. */
  envRun: (projectId: string, change: EnvChange) => call<void>("env_run", { projectId, change }),
  envCancel: (projectId: string) => call<void>("env_cancel", { projectId }),

  // Services (Python workers on the project's interpreter)
  inspectArtifact: (projectId: string, path: string) => call<ArtifactSummary>("inspect_artifact", { projectId, path }),
  listServices: () => call<WorkerStatus[]>("list_services"),

  // Files (every path is relative to the project folder)
  listDir: (projectId: string, path: string) => call<Entry[]>("list_dir", { projectId, path }),
  readFile: (projectId: string, path: string) => call<FileContent>("read_file", { projectId, path }),
  /** Returns the file's new modification time. `expectedModified` null overwrites without checking. */
  writeFile: (projectId: string, path: string, text: string, expectedModified: number | null) =>
    call<number>("write_file", { projectId, path, text, expectedModified }),
  createEntry: (projectId: string, path: string, directory: boolean) => call<void>("create_entry", { projectId, path, directory }),
  renameEntry: (projectId: string, from: string, to: string) => call<void>("rename_entry", { projectId, from, to }),
  deleteEntry: (projectId: string, path: string) => call<void>("delete_entry", { projectId, path }),
  quickOpen: (projectId: string, query: string, limit?: number) => call<string[]>("quick_open", { projectId, query, limit }),
  searchText: (projectId: string, query: TextQuery, limit?: number) => call<SearchResult>("search_text", { projectId, query, limit }),
  cancelSearch: (projectId: string) => call<void>("cancel_search", { projectId }),
  watchProject: (projectId: string) => call<void>("watch_project", { projectId }),
  unwatchProject: (projectId: string) => call<void>("unwatch_project", { projectId }),
  gitStatus: (projectId: string) => call<GitStatus>("git_status", { projectId }),
  gitHeadText: (projectId: string, path: string) => call<string | null>("git_head_text", { projectId, path }),
  lintFile: (projectId: string, path: string, text: string) => call<Diagnostic[]>("lint_file", { projectId, path, text }),
  formatFile: (projectId: string, path: string, text: string) => call<string>("format_file", { projectId, path, text }),

  // Tables (CSV, Parquet, JSON, Arrow...), read in place: a page of rows at a time
  tableDescribe: (projectId: string, path: string) => call<TableDescription>("table_describe", { projectId, path }),
  tablePage: (projectId: string, path: string, query: TableQuery) => call<TablePage>("table_page", { projectId, path, query }),
  tableProfile: (projectId: string, path: string, columns?: string[]) => call<TableProfile>("table_profile", { projectId, path, columns }),

  // Notebooks: the file is read with `readFile`; saving and running go through these (a notebook must be trusted to run)
  notebookTrusted: (projectId: string, path: string) => call<boolean>("notebook_trusted", { projectId, path }),
  notebookTrust: (projectId: string, path: string) => call<void>("notebook_trust", { projectId, path }),
  notebookSave: (projectId: string, path: string, text: string, expectedModified: number | null) =>
    call<number>("notebook_save", { projectId, path, text, expectedModified }),
  notebookStart: (projectId: string, path: string) => call<KernelState>("notebook_start", { projectId, path }),
  /** Runs code; each event of the kernel's output arrives as JSON text on `onEvent`. Resolves when the cell has finished. */
  notebookExecute: (projectId: string, path: string, code: string, onEvent: (json: string) => void) => {
    const events = new Channel<string>();
    events.onmessage = onEvent;
    return call<void>("notebook_execute", { projectId, path, code, events });
  },
  notebookInterrupt: (projectId: string, path: string) => call<KernelState>("notebook_interrupt", { projectId, path }),
  notebookRestart: (projectId: string, path: string) => call<KernelState>("notebook_restart", { projectId, path }),
  notebookStop: (projectId: string, path: string) => call<KernelState>("notebook_stop", { projectId, path }),
  notebookKernelState: (projectId: string, path: string) => call<KernelState>("notebook_kernel_state", { projectId, path }),

  // Runs: training and evaluation, recorded per project. Changes arrive as the `runs://changed` event.
  runStart: (start: StartRun) => call<Run>("run_start", { start }),
  runResume: (runId: string) => call<Run>("run_resume", { runId }),
  runCancel: (runId: string) => call<void>("run_cancel", { runId }),
  runList: (projectId: string) => call<Run[]>("run_list", { projectId }),
  runGet: (runId: string) => call<Run>("run_get", { runId }),
  runDelete: (runId: string) => call<void>("run_delete", { runId }),
  resourceSnapshot: (projectId: string) => call<ResourceReport>("resource_snapshot", { projectId }),

  // Workflows: saved chains of runs; progress arrives as the `workflows://changed` event
  workflowList: (projectId: string) => call<Listing>("workflow_list", { projectId }),
  projectManifest: (projectId: string) => call<ManifestStatus>("project_manifest", { projectId }),
  /** Approves what the manifest asks for, as shown (the fingerprint). Refused if the file changed since. */
  manifestTrust: (projectId: string, fingerprint: string) => call<void>("manifest_trust", { projectId, fingerprint }),
  manifestRevoke: (projectId: string) => call<void>("manifest_revoke", { projectId }),
  workflowSave: (projectId: string, workflow: Workflow) => call<void>("workflow_save", { projectId, workflow }),
  workflowDelete: (projectId: string, name: string) => call<void>("workflow_delete", { projectId, name }),
  workflowStart: (projectId: string, name: string) => call<WorkflowRun>("workflow_start", { projectId, name }),
  workflowCancel: (workflowRunId: string) => call<void>("workflow_cancel", { workflowRunId }),
  workflowRuns: (projectId: string) => call<WorkflowRun[]>("workflow_runs", { projectId }),
  workflowRunGet: (workflowRunId: string) => call<WorkflowRun>("workflow_run_get", { workflowRunId }),

  // Permissions to read outside the project (a model in Downloads, a dataset elsewhere)
  accessList: (projectId: string) => call<AccessGrant[]>("access_list", { projectId }),
  accessRevoke: (projectId: string, path: string) => call<void>("access_revoke", { projectId, path }),

  // Model registry: numbered copies of models with stage, tags and notes
  modelRegister: (request: RegisterModel) => call<ModelVersion>("model_register", { request }),
  modelList: (projectId: string) => call<ModelVersion[]>("model_list", { projectId }),
  modelSetStage: (id: string, stage: string) => call<ModelVersion>("model_set_stage", { id, stage }),
  modelUpdate: (id: string, tags: string[], notes: string) => call<ModelVersion>("model_update", { id, tags, notes }),
  modelDelete: (id: string) => call<void>("model_delete", { id }),
  modelVerify: (id: string) => call<Verdict>("model_verify", { id }),
  modelFilePath: (id: string) => call<string>("model_file_path", { id }),

  evaluationReport: (runId: string) => call<EvaluationReport>("evaluation_report", { runId }),

  // Datasets: mounted by path, never copied
  datasetMounts: (projectId: string) => call<MountInfo[]>("dataset_mounts", { projectId }),
  datasetMount: (projectId: string, path: string, name?: string) => call<MountInfo>("dataset_mount", { projectId, path, name: name ?? null }),
  configList: (projectId: string, kind?: "train" | "evaluate" | "convert") => call<ConfigListing>("config_list", { projectId, kind: kind ?? null }),
  configSave: (projectId: string, kind: "train" | "evaluate" | "convert", name: string, description: string, config: Record<string, unknown>) =>
    call<ConfigPreset>("config_save", { projectId, kind, name, description, config }),
  configDelete: (projectId: string, kind: "train" | "evaluate" | "convert", name: string) => call<null>("config_delete", { projectId, kind, name }),
  projectCheck: (projectId: string) => call<Problem[]>("project_check", { projectId }),
  artifactList: (projectId: string) => call<ArtifactList>("artifact_list", { projectId }),
  artifactAdd: (projectId: string, kind: "models" | "weights", path: string) => call<ArtifactEntry>("artifact_add", { projectId, kind, path }),
  artifactRemove: (projectId: string, path: string) => call<null>("artifact_remove", { projectId, path }),
  artifactDelete: (projectId: string, path: string) => call<null>("artifact_delete", { projectId, path }),
  artifactRename: (projectId: string, path: string, name: string) => call<ArtifactEntry>("artifact_rename", { projectId, path, name }),
  directoryMounts: (projectId: string) => call<MountInfo[]>("directory_mounts", { projectId }),
  directoryMount: (projectId: string, path: string, name?: string) => call<MountInfo>("directory_mount", { projectId, path, name: name ?? null }),
  directoryUnmount: (projectId: string, name: string) => call<void>("directory_unmount", { projectId, name }),
  datasetUnmount: (projectId: string, name: string) => call<void>("dataset_unmount", { projectId, name }),

  // Image datasets, read where they are
  datasetDescribe: (projectId: string, path: string) => call<DatasetSummary>("dataset_describe", { projectId, path }),
  datasetSamples: (projectId: string, path: string, split: string, classIndex: number | null, problemsOnly: boolean, offset: number, limit: number) =>
    call<SamplePage>("dataset_samples", { projectId, path, split, classIndex, problemsOnly, offset, limit }),
  datasetSample: (projectId: string, path: string, sampleId: number, maxSide: number) =>
    call<SampleDetail>("dataset_sample", { projectId, path, sampleId, maxSide }),

  // Model viewer: what is inside a model file of any format; nothing in it is run
  modelOverview: (projectId: string, path: string) => call<ModelOverview>("model_overview", { projectId, path }),
  modelTensor: (projectId: string, path: string, name: string) => call<TensorPreview>("model_tensor", { projectId, path, name }),

  // Playground: describe a model, run it on one image
  playgroundDescribe: (projectId: string, path: string) => call<Record<string, unknown>>("playground_describe", { projectId, path }),
  playgroundRunData: (projectId: string, path: string, mode: string, options: Record<string, unknown>) =>
    call<InferenceResult>("playground_run_data", { projectId, path, mode, options }),
  playgroundRun: (projectId: string, path: string, imagePath: string, options: Record<string, unknown>) =>
    call<PlaygroundRun>("playground_run", { projectId, path, imagePath, options }),

  // Git (staging and committing)
  gitStage: (projectId: string, path: string) => call<void>("git_stage", { projectId, path }),
  gitUnstage: (projectId: string, path: string) => call<void>("git_unstage", { projectId, path }),
  gitCommit: (projectId: string, message: string) => call<string>("git_commit", { projectId, message }),

  // Language server (basedpyright): JSON-RPC messages as text, in and out
  lspStart: (projectId: string, onEvent: (e: ServerEvent) => void) => {
    const events = new Channel<ServerEvent>();
    events.onmessage = onEvent;
    return call<LspStarted>("lsp_start", { projectId, events });
  },
  lspSend: (projectId: string, message: string) => call<void>("lsp_send", { projectId, message }),
  lspStop: (projectId: string) => call<void>("lsp_stop", { projectId }),

  // Debugger (debugpy): DAP messages as text, program output as events. Returns the program's process id.
  debugStart: (projectId: string, script: string, args: string[], onEvent: (e: ServerEvent) => void) => {
    const events = new Channel<ServerEvent>();
    events.onmessage = onEvent;
    return call<string>("debug_start", { projectId, script, args, events });
  },
  debugSend: (projectId: string, message: string) => call<void>("debug_send", { projectId, message }),
  debugStop: (projectId: string, processId: string | null) => call<void>("debug_stop", { projectId, processId }),
  debugForget: (projectId: string) => call<void>("debug_forget", { projectId }),
};

export type EnvChange =
  | { kind: "create"; extras: string[] }
  | { kind: "add"; requirements: string[] }
  | { kind: "remove"; names: string[] };

export type Ipc = typeof ipc;

/** Events from the host: `projects://changed`, `settings://changed`. */
export function on<T = unknown>(event: string, handler: (payload: T) => void): Promise<UnlistenFn> {
  return listen<T>(event, (e) => handler(e.payload));
}
