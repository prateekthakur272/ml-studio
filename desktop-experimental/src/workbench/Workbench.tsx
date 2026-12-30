import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { Panel, PanelGroup as Group, PanelResizeHandle as Separator, type ImperativePanelHandle } from "react-resizable-panels";
import { ipc, on, toAppError } from "../ipc";
import type { Project } from "@mlstudio/shared-types";
import { EditorArea } from "../features/editor/EditorArea";
import { useEditorProject } from "../features/editor/useEditorProject";
import { Explorer } from "../features/files/Explorer";
import { NotebookView, useNotebookStore } from "../features/notebooks/NotebookView";
import { DataView } from "../features/tables/DataView";
import { createTableView } from "../features/tables/tableView";
import { ChangesPanel } from "../features/git/ChangesPanel";
import { useGit } from "../features/git/useGit";
import { DebugPanel } from "../features/debug/DebugPanel";
import { useDebug } from "../features/debug/useDebug";
import { QuickOpen } from "../features/search/QuickOpen";
import { SearchPanel } from "../features/search/SearchPanel";
import { useSettings } from "../stores/settings";
import { useIsDark } from "./useIsDark";
import { ModelViewer } from "../features/models/ModelViewer";
import { InterpreterDialog } from "../features/python/InterpreterDialog";
import { PackagesPanel } from "../features/python/PackagesPanel";
import { usePython } from "../features/python/usePython";
import { ExperimentsView } from "../features/runs/ExperimentsView";
import { createRunsStore } from "../features/runs/store";
import { ResourcePanel } from "../features/resources/ResourcePanel";
import { WorkflowsView } from "../features/workflows/WorkflowsView";
import { createWorkflowsStore } from "../features/workflows/store";
import { RegistryView } from "../features/registry/RegistryView";
import { createRegistryStore, suggestName } from "../features/registry/store";
import { DatasetsView } from "../features/datasets/DatasetsView";
import { PermissionsDialog } from "../features/access/PermissionsDialog";
import { SandboxStatus } from "../features/access/SandboxStatus";
import { ManifestNotice } from "../features/project/ManifestNotice";
import { PlaygroundPanel } from "../features/playground/PlaygroundPanel";
import { ProcessList } from "../features/processes/ProcessList";
import { TerminalPanel } from "../features/terminal/TerminalPanel";
import { defaultLayout, parseLayout, type Layout } from "./layout";

export function Workbench({ projectId }: { projectId: string }) {
  const [project, setProject] = useState<Project | null>(null);
  const [layout, setLayout] = useState<Layout>(defaultLayout);
  const [ready, setReady] = useState(false);
  const [failure, setFailure] = useState<string | null>(null);
  const [bottomTab, setBottomTab] = useState<"terminal" | "processes" | "resources" | "packages" | "models" | "playground" | "debug">("terminal");
  const [choosing, setChoosing] = useState(false);
  const [permissions, setPermissions] = useState(false);
  const python = usePython(projectId);
  const editor = useEditorProject(projectId);
  const git = useGit(projectId, editor.changedAt);
  const editorFontSize = useSettings((s) => s.settings.editorFontSize);
  const dark = useIsDark();
  const [leftTab, setLeftTab] = useState<"files" | "search" | "changes">("files");
  const [searchFocus, setSearchFocus] = useState(0);
  const [quickOpen, setQuickOpen] = useState(false);
  const active = editor.docs((s) => s.active);
  const table = useMemo(
    () =>
      createTableView({
        describe: (p) => ipc.tableDescribe(projectId, p),
        page: (p, q) => ipc.tablePage(projectId, p, q),
        profile: (p, c) => ipc.tableProfile(projectId, p, c),
      }),
    [projectId],
  );
  const [center, setCenter] = useState<"editor" | "data" | "notebook" | "experiments" | "workflows" | "registry" | "datasets">("editor");
  const runs = useMemo(
    () =>
      createRunsStore({
        list: () => ipc.runList(projectId),
        get: (id) => ipc.runGet(id),
        start: (s) => ipc.runStart({ ...s, projectId }),
        resume: (id) => ipc.runResume(id),
        cancel: (id) => ipc.runCancel(id),
        remove: (id) => ipc.runDelete(id),
      }),
    [projectId],
  );
  useEffect(() => {
    void runs.getState().refresh();
    const stop = on<{ runId: string; projectId: string }>("runs://changed", (e) => {
      if (e.projectId === projectId) void runs.getState().changed(e.runId);
    });
    return () => void stop.then((off) => off());
  }, [runs, projectId]);
  const workflows = useMemo(
    () =>
      createWorkflowsStore({
        list: () => ipc.workflowList(projectId),
        save: (w) => ipc.workflowSave(projectId, w),
        remove: (n) => ipc.workflowDelete(projectId, n),
        start: (n) => ipc.workflowStart(projectId, n),
        cancel: (id) => ipc.workflowCancel(id),
        runs: () => ipc.workflowRuns(projectId),
        run: (id) => ipc.workflowRunGet(id),
      }),
    [projectId],
  );
  useEffect(() => {
    void workflows.getState().refresh();
    const stop = on<{ workflowRunId: string; projectId: string }>("workflows://changed", (e) => {
      if (e.projectId === projectId) void workflows.getState().changed(e.workflowRunId);
    });
    return () => void stop.then((off) => off());
  }, [workflows, projectId]);
  const registry = useMemo(
    () =>
      createRegistryStore({
        list: () => ipc.modelList(projectId),
        register: (r) => ipc.modelRegister({ ...r, projectId }),
        setStage: (id, stage) => ipc.modelSetStage(id, stage),
        update: (id, tags, notes) => ipc.modelUpdate(id, tags, notes),
        remove: (id) => ipc.modelDelete(id),
        verify: (id) => ipc.modelVerify(id),
        filePath: (id) => ipc.modelFilePath(id),
      }),
    [projectId],
  );
  useEffect(() => void registry.getState().refresh(), [registry]);
  const allRuns = runs((s) => s.runs);
  const registerRun = async (run: { id: string; name: string }) => {
    const made = await registry.getState().register({ name: suggestName(run.name), runId: run.id, tags: [], notes: "" });
    if (made) setCenter("registry");
  };
  const modelApi = useMemo(
    () => ({
      overview: (path: string) => ipc.modelOverview(projectId, path),
      tensor: (path: string, name: string) => ipc.modelTensor(projectId, path, name),
      start: (kind: "convert" | "load", source: string, shape: number[] | null) =>
        ipc.runStart({ projectId, kind, name: `${kind === "convert" ? "Convert" : "Load"} ${source.split("/").pop() ?? source}`.slice(0, 120), config: { source, consent: true, ...(shape ? { input_shape: shape } : {}) } }),
      makeRunnable: (source: string, o: { architecture: string | null; classNames: string[] | null; imageSize: number }) =>
        ipc.runStart({
          projectId,
          kind: "weights",
          name: `Make runnable ${source.split("/").pop() ?? source}`.slice(0, 120),
          config: { source, image_size: o.imageSize, ...(o.architecture ? { architecture: o.architecture } : {}), ...(o.classNames ? { class_names: o.classNames } : {}) },
        }),
    }),
    [projectId],
  );
  const datasetsApi = useMemo(
    () => ({
      describe: (path: string) => ipc.datasetDescribe(projectId, path),
      samples: (path: string, f: { split: string; classIndex: number | null; problemsOnly: boolean }, offset: number, limit: number) =>
        ipc.datasetSamples(projectId, path, f.split, f.classIndex, f.problemsOnly, offset, limit),
      sample: (path: string, id: number, maxSide: number) => ipc.datasetSample(projectId, path, id, maxSide),
      mounts: () => ipc.datasetMounts(projectId),
      mount: (path: string, name?: string) => ipc.datasetMount(projectId, path, name),
      unmount: (name: string) => ipc.datasetUnmount(projectId, name),
      folders: {
        list: () => ipc.directoryMounts(projectId),
        mount: (path: string, name?: string) => ipc.directoryMount(projectId, path, name),
        unmount: (name: string) => ipc.directoryUnmount(projectId, name),
      },
    }),
    [projectId],
  );
  const playgroundApi = useMemo(
    () => ({
      describe: (path: string) => ipc.playgroundDescribe(projectId, path),
      run: (path: string, image: string, options: Record<string, unknown>) => ipc.playgroundRun(projectId, path, image, options),
      runData: (path: string, mode: string, options: Record<string, unknown>) => ipc.playgroundRunData(projectId, path, mode, options),
    }),
    [projectId],
  );
  const [datasetNames, setDatasetNames] = useState<string[]>([]);
  const refreshDatasetNames = useCallback(() => {
    void ipc.datasetMounts(projectId).then((m) => setDatasetNames(m.map((x) => x.name)), () => {});
  }, [projectId]);
  useEffect(() => refreshDatasetNames(), [refreshDatasetNames, editor.changedAt]);
  const readManifest = useCallback(() => ipc.projectManifest(projectId), [projectId]);
  const readResources = useCallback(() => ipc.resourceSnapshot(projectId), [projectId]);
  const [notebookPath, setNotebookPath] = useState<string | null>(null);
  const notebook = useNotebookStore(projectId, notebookPath);
  const openNotebook = (path: string) => {
    setCenter("notebook");
    setNotebookPath(path);
  };
  const openTable = (path: string) => {
    setCenter("data");
    void table.getState().open(path);
  };
  const debug = useDebug(projectId, project?.rootPath ?? "");
  const breakpoints = debug.breakpoints((s) => s.byPath);
  const debugLocation = debug.session((s) => s.location);
  const debugStatus = debug.session((s) => s.status);

  // The debugger stopped somewhere in the project: show that file and line.
  useEffect(() => {
    if (debugLocation) void editor.openAt(debugLocation.path, debugLocation.line, 1);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [debugLocation?.path, debugLocation?.line]);

  const toggleBreakpoint = (path: string, line: number) => {
    debug.breakpoints.getState().toggle(path, line);
    void debug.session.getState().syncBreakpoints(path);
  };
  const startDebugging = async (path: string) => {
    // What runs is what is on screen: unsaved edits are saved first.
    if (!(await editor.docs.getState().save(path))) return;
    setBottomTab("debug");
    if (!layout.showBottom) change({ showBottom: true });
    await debug.session.getState().start(path);
  };

  // Keyboard: Ctrl/Cmd+P find a file, +Shift+F search, +S save, +W close the tab.
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (!(e.ctrlKey || e.metaKey) || e.altKey) return;
      const key = e.key.toLowerCase();
      if (key === "p" && !e.shiftKey) (e.preventDefault(), setQuickOpen(true));
      else if (key === "f" && e.shiftKey) {
        e.preventDefault();
        setLeftTab("search");
        setSearchFocus((n) => n + 1);
        if (!layout.showLeft) change({ showLeft: true });
      } else if (key === "s" && !e.shiftKey) {
        e.preventDefault();
        const path = editor.docs.getState().active;
        if (path) void editor.docs.getState().save(path);
      } else if (key === "w" && !e.shiftKey) {
        const path = editor.docs.getState().active;
        if (path) {
          e.preventDefault();
          document.dispatchEvent(new CustomEvent("mlstudio:close-tab", { detail: path }));
        }
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [editor.docs, layout.showLeft]);
  const timer = useRef<ReturnType<typeof setTimeout>>(undefined);
  const bottom = useRef<ImperativePanelHandle>(null);

  // The bottom panel is collapsed, not unmounted: its shells keep running.
  useEffect(() => {
    if (layout.showBottom) bottom.current?.expand();
    else bottom.current?.collapse();
  }, [layout.showBottom, ready]);

  useEffect(() => {
    (async () => {
      try {
        const projects = await ipc.listProjects();
        const found = projects.find((p) => p.id === projectId) ?? null;
        if (!found) throw { code: "NOT_FOUND", message: "This project is no longer in the list." };
        setProject(found);
        setLayout(parseLayout(await ipc.loadWorkspace(projectId)));
        setReady(true);
      } catch (e) {
        setFailure(toAppError(e).message);
      }
    })();
  }, [projectId]);

  // Layout changes are saved a moment after the last one, not on every drag step.
  const change = (next: Partial<Layout>) => {
    setLayout((current) => {
      const merged = { ...current, ...next };
      clearTimeout(timer.current);
      timer.current = setTimeout(() => void ipc.saveWorkspace(projectId, JSON.stringify(merged)).catch(() => {}), 400);
      return merged;
    });
  };
  useEffect(() => () => clearTimeout(timer.current), []);

  if (failure) return <div role="alert" className="p-6" style={{ color: "var(--danger)" }}>{failure}</div>;
  if (!ready || !project) return <div className="p-6 muted">Opening…</div>;

  return (
    <div className="flex h-full flex-col" data-testid="workbench">
      <div className="flex min-h-0 flex-1">
        <nav aria-label="Activity bar" className="flex w-11 flex-col items-center gap-2 border-r py-2"
             style={{ borderColor: "var(--line)", background: "var(--panel)" }}>
          <button className="btn" title="Toggle the explorer" aria-pressed={layout.showLeft}
                  onClick={() => change({ showLeft: !layout.showLeft })}>▤</button>
          <button className="btn" title="Toggle the bottom panel" aria-pressed={layout.showBottom}
                  onClick={() => change({ showBottom: !layout.showBottom })}>▭</button>
        </nav>
        <Group direction="horizontal" className="min-w-0 flex-1">
          {layout.showLeft && (
            <>
              <Panel id="left" defaultSize={layout.leftSize} minSize={10} maxSize={50}
                     onResize={(size) => change({ leftSize: size })}>
                <aside className="flex h-full flex-col" style={{ background: "var(--panel)" }}>
                  <div className="flex gap-1 border-b px-2 py-1" style={{ borderColor: "var(--line)" }}>
                    <button className="btn" aria-pressed={leftTab === "files"} onClick={() => setLeftTab("files")}>Files</button>
                    <button className="btn" aria-pressed={leftTab === "search"} onClick={() => setLeftTab("search")}>Search</button>
                    <button className="btn" aria-pressed={leftTab === "changes"} onClick={() => setLeftTab("changes")}>Changes{git.status?.files.length ? ` (${git.status.files.length})` : ""}</button>
                    <span className="muted ml-auto truncate px-1" title={project.rootPath}>{project.name}</span>
                  </div>
                  <div className="min-h-0 flex-1">
                    <div className="h-full" style={{ display: leftTab === "files" ? "block" : "none" }}>
                      <Explorer
                        projectId={projectId}
                        tree={editor.tree}
                        activePath={active}
                        byPath={git.byPath}
                        dirty={git.dirty}
                        onOpen={(p) => void editor.openAt(p)}
                        onOpenTable={openTable}
                        onOpenNotebook={openNotebook}
                        onRenamed={(from, to) => { editor.docs.getState().renamed(from, to); debug.breakpoints.getState().moved(from, to); }}
                        onRemoved={(p) => { editor.docs.getState().removed(p); debug.breakpoints.getState().removed(p); }}
                      />
                    </div>
                    {leftTab === "changes" && <ChangesPanel projectId={projectId} git={git} onOpen={(p) => void editor.openAt(p)} />}
                    {leftTab === "search" && (
                      <SearchPanel projectId={projectId} focusKey={searchFocus} onOpen={(p, line, col) => void editor.openAt(p, line, col)} />
                    )}
                  </div>
                </aside>
              </Panel>
              <Separator className="w-px" style={{ background: "var(--line)" }} />
            </>
          )}
          <Panel id="main" minSize={30}>
            <Group direction="vertical">
              <Panel id="editor" minSize={20}>
                <div className="flex h-full flex-col">
                  <ManifestNotice read={readManifest} refreshKey={editor.changedAt} onApprove={(fp) => ipc.manifestTrust(projectId, fp)}
                                  onOpen={(line, column) => { setCenter("editor"); void editor.openAt("projectspec.json", line ?? 1, column ?? 1); }} />
                  <div className="flex gap-1 border-b px-2 py-1" style={{ borderColor: "var(--line)", background: "var(--panel)" }}>
                    <button className="btn" aria-pressed={center === "editor"} onClick={() => setCenter("editor")}>Editor</button>
                    <button className="btn" aria-pressed={center === "data"} onClick={() => setCenter("data")}>Data</button>
                    <button className="btn" aria-pressed={center === "notebook"} onClick={() => setCenter("notebook")}>Notebook</button>
                    <button className="btn" aria-pressed={center === "experiments"} onClick={() => setCenter("experiments")}>Experiments</button>
                    <button className="btn" aria-pressed={center === "workflows"} onClick={() => setCenter("workflows")}>Workflows</button>
                    <button className="btn" aria-pressed={center === "datasets"} onClick={() => setCenter("datasets")}>Datasets</button>
                    <button className="btn" aria-pressed={center === "registry"} onClick={() => setCenter("registry")}>Registry</button>
                  </div>
                  <div className="min-h-0 flex-1">
                    <div className="h-full" style={{ display: center === "data" ? "block" : "none" }}>
                      <DataView view={table} onOpenFile={openTable} />
                    </div>
                    <div className="h-full" style={{ display: center === "datasets" ? "block" : "none" }}>
                      <DatasetsView api={datasetsApi} onMountsChanged={refreshDatasetNames} />
                    </div>
                    <div className="h-full" style={{ display: center === "registry" ? "block" : "none" }}>
                      <RegistryView store={registry} runs={allRuns} />
                    </div>
                    <div className="h-full" style={{ display: center === "workflows" ? "block" : "none" }}>
                      <WorkflowsView store={workflows} datasetNames={datasetNames} />
                    </div>
                    <div className="h-full" style={{ display: center === "experiments" ? "block" : "none" }}>
                      <ExperimentsView store={runs} datasetNames={datasetNames} onRegister={(r) => void registerRun(r)} loadReport={ipc.evaluationReport} />
                    </div>
                    <div className="h-full" style={{ display: center === "notebook" ? "block" : "none" }}>
                      <NotebookView store={notebook} />
                    </div>
                    <div className="h-full" style={{ display: center === "editor" ? "block" : "none" }}>
                <EditorArea
                  projectId={projectId} docs={editor.docs} dark={dark} fontSize={editorFontSize} reveal={editor.reveal}
                  changedAt={editor.changedAt} breakpoints={breakpoints} debugLocation={debugLocation}
                  debugging={debugStatus === "starting" || debugStatus === "running" || debugStatus === "stopped"}
                  onToggleBreakpoint={toggleBreakpoint} onDebug={(p) => void startDebugging(p)}
                  onOpenFile={(p, line, col) => void editor.openAt(p, line, col)}
                />
                    </div>
                  </div>
                </div>
              </Panel>
              <>
                  <Separator className="h-px" style={{ background: "var(--line)" }} />
                  <Panel id="bottom" ref={bottom} collapsible collapsedSize={0} defaultSize={layout.showBottom ? layout.bottomSize : 0} minSize={10} maxSize={70}
                         onResize={(size) => size > 0 && change({ bottomSize: size })}>
                    <div className="flex h-full flex-col">
                      <div className="flex gap-2 border-b px-2 py-1" style={{ borderColor: "var(--line)" }}>
                        {(["terminal", "processes", "resources", "packages", "models", "playground", "debug"] as const).map((t) => (
                          <button key={t} className="btn" aria-pressed={bottomTab === t} onClick={() => setBottomTab(t)}>
                            {t === "terminal" ? "Terminal" : t === "processes" ? "Processes" : t === "resources" ? "Resources" : t === "packages" ? "Packages" : t === "models" ? "Models" : t === "playground" ? "Playground" : "Debug"}
                          </button>
                        ))}
                      </div>
                      <div className="min-h-0 flex-1">
                        {/* the terminals stay mounted so their shells and scrollback survive tab switches */}
                        <div className="h-full" style={{ display: bottomTab === "terminal" ? "block" : "none" }}>
                          <TerminalPanel projectId={projectId} />
                        </div>
                        {bottomTab === "processes" && <ProcessList projectId={projectId} />}
                        {bottomTab === "resources" && <ResourcePanel read={readResources} />}
                        {bottomTab === "packages" && <PackagesPanel python={python} />}
                        {bottomTab === "models" && <ModelViewer api={modelApi} onStarted={(run) => { void runs.getState().changed(run.id); runs.getState().select(run.id); setCenter("experiments"); }} />}
                        {bottomTab === "playground" && <PlaygroundPanel api={playgroundApi} />}
                        {bottomTab === "debug" && debug && <DebugPanel session={debug.session} />}
                      </div>
                    </div>
                  </Panel>
                </>
            </Group>
          </Panel>
        </Group>
      </div>
      <footer className="flex h-6 items-center justify-between border-t px-3 text-xs muted"
              style={{ borderColor: "var(--line)", background: "var(--panel)" }}>
        <span title={git.unavailable ?? undefined}>
          {git.status
            ? `⎇ ${git.status.branch ?? (git.status.detached ? "detached HEAD" : "no commits yet")}${git.status.ahead ? ` ↑${git.status.ahead}` : ""}${git.status.behind ? ` ↓${git.status.behind}` : ""}${git.status.files.length ? ` · ${git.status.files.length} changed` : ""}`
            : project.name}
        </span>
        <span className="flex items-center gap-3">
        <SandboxStatus read={() => ipc.listServices()} />
        <button className="underline" title="What this project may read outside its folder" onClick={() => setPermissions(true)}>Permissions</button>
        <button
          className="underline"
          title={python.interpreter?.path ?? "Choose the Python this project uses"}
          onClick={() => setChoosing(true)}
        >
          {python.interpreter ? python.interpreter.label : "No Python selected"}
        </button>
        </span>
      </footer>
      {permissions && (
        <PermissionsDialog
          api={{ list: () => ipc.accessList(projectId), revoke: (path) => ipc.accessRevoke(projectId, path) }}
          onClose={() => setPermissions(false)}
        />
      )}
      {quickOpen && <QuickOpen projectId={projectId} onOpen={(p) => void editor.openAt(p)} onClose={() => setQuickOpen(false)} />}
      {choosing && (
        <InterpreterDialog
          projectId={projectId}
          current={python.interpreter}
          onClose={() => setChoosing(false)}
          onChosen={() => void python.refresh()}
        />
      )}
    </div>
  );
}
