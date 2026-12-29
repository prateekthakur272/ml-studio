import type { ServerEvent } from "@mlstudio/shared-types";
import { create, type StoreApi, type UseBoundStore } from "zustand";
import { DapClient } from "./dap";

export type DebugDeps = {
  /** The project's folder, to turn the debugger's absolute paths into project paths. */
  root: string;
  /** Starts the program under the debugger; returns the program's process id. */
  start: (script: string, args: string[], onEvent: (e: ServerEvent) => void) => Promise<string>;
  send: (json: string) => Promise<void>;
  stop: (processId: string | null) => Promise<void>;
  forget: () => Promise<void>;
  breakpoints: () => Record<string, number[]>;
};

export type Frame = { id: number; name: string; line: number; column: number; path: string | null; sourceName: string };
export type Scope = { name: string; variablesReference: number };
export type Variable = { name: string; value: string; type?: string; variablesReference: number };
export type Watch = { expression: string; result?: string; error?: string };
export type OutputLine = { kind: "stdout" | "stderr" | "console" | "result"; text: string };
export type DebugStatus = "idle" | "starting" | "running" | "stopped" | "ended";

type State = {
  status: DebugStatus;
  script: string | null;
  error: string | null;
  exitCode: number | null;
  stopReason: string | null;
  frames: Frame[];
  selectedFrame: number | null;
  scopes: Scope[];
  children: Record<number, Variable[]>;
  watches: Watch[];
  output: OutputLine[];
  /** Where the program is stopped, in the project: for the editor's highlight. */
  location: { path: string; line: number } | null;
  start: (script: string, args?: string[]) => Promise<void>;
  resume: () => Promise<void>;
  stepOver: () => Promise<void>;
  stepInto: () => Promise<void>;
  stepOut: () => Promise<void>;
  pause: () => Promise<void>;
  stop: () => Promise<void>;
  selectFrame: (id: number) => Promise<void>;
  expand: (reference: number) => Promise<void>;
  addWatch: (expression: string) => Promise<void>;
  removeWatch: (index: number) => void;
  /** Evaluates in the selected frame (the debug console). */
  evaluate: (expression: string) => Promise<void>;
  /** A breakpoint was set or removed in this file: tell the debugger if a session is running. */
  syncBreakpoints: (path: string) => Promise<void>;
  clearOutput: () => void;
};

export type DebugSession = UseBoundStore<StoreApi<State>>;

const MAX_OUTPUT = 5000;
const message = (e: unknown) => String((e as { message?: string })?.message ?? e);

export function createDebugSession(deps: DebugDeps): DebugSession {
  let dap: DapClient | null = null;
  let processId: string | null = null;
  let threadId: number | null = null;

  const store: DebugSession = create<State>((set, get) => {
    const append = (line: OutputLine) => set((s) => ({ output: [...s.output, line].slice(-MAX_OUTPUT) }));
    const relative = (absolute: string | undefined) => {
      if (!absolute) return null;
      const base = deps.root.replace(/\\/g, "/").replace(/\/+$/, "") + "/";
      const path = absolute.replace(/\\/g, "/");
      return path.startsWith(base) ? path.slice(base.length) : null;
    };
    const absolute = (path: string) => `${deps.root.replace(/\/+$/, "")}/${path}`;

    const finish = (exitCode: number | null = null) => {
      if (get().status === "ended" || get().status === "idle") return;
      dap?.close();
      dap = null;
      threadId = null;
      set((s) => ({ status: "ended", exitCode: exitCode ?? s.exitCode, frames: [], scopes: [], children: {}, location: null, selectedFrame: null }));
      void deps.forget().catch(() => {});
    };

    const loadVariables = async (reference: number) => {
      if (!dap || get().children[reference]) return;
      const body = await dap.request<{ variables: Variable[] }>("variables", { variablesReference: reference });
      set((s) => ({ children: { ...s.children, [reference]: body.variables } }));
    };

    const loadFrame = async (frameId: number) => {
      if (!dap) return;
      set({ selectedFrame: frameId, children: {}, scopes: [] });
      const { scopes } = await dap.request<{ scopes: Scope[] }>("scopes", { frameId });
      set({ scopes });
      if (scopes[0]) await loadVariables(scopes[0].variablesReference);
      await refreshWatches();
      const frame = get().frames.find((f) => f.id === frameId);
      set({ location: frame?.path ? { path: frame.path, line: frame.line } : null });
    };

    const refreshWatches = async () => {
      const frameId = get().selectedFrame;
      if (!dap || frameId === null) return;
      const results = await Promise.all(
        get().watches.map(async (w) => {
          try {
            const r = await dap!.request<{ result: string }>("evaluate", { expression: w.expression, frameId, context: "watch" });
            return { expression: w.expression, result: r.result };
          } catch (e) {
            return { expression: w.expression, error: message(e) };
          }
        }),
      );
      set({ watches: results });
    };

    const onStopped = async (body: { reason?: string; threadId?: number }) => {
      if (!dap) return;
      try {
        threadId = body.threadId ?? threadId ?? (await dap.request<{ threads: { id: number }[] }>("threads")).threads[0]?.id ?? null;
        set({ status: "stopped", stopReason: body.reason ?? null });
        if (threadId === null) return;
        const { stackFrames } = await dap.request<{ stackFrames: any[] }>("stackTrace", { threadId, levels: 50 });
        const frames: Frame[] = stackFrames.map((f) => ({
          id: f.id, name: f.name, line: f.line, column: f.column, path: relative(f.source?.path), sourceName: f.source?.name ?? "",
        }));
        set({ frames });
        // The first frame in the project, else the top one.
        const first = frames.find((f) => f.path) ?? frames[0];
        if (first) await loadFrame(first.id);
      } catch (e) {
        set({ error: message(e) });
      }
    };

    const run = async (command: string, extra: object = {}) => {
      if (!dap || threadId === null) return;
      try {
        set({ status: "running", frames: [], scopes: [], children: {}, location: null, stopReason: null, selectedFrame: null });
        await dap.request(command, { threadId, ...extra });
      } catch (e) {
        set({ error: message(e) });
      }
    };

    return {
      status: "idle", script: null, error: null, exitCode: null, stopReason: null, frames: [], selectedFrame: null,
      scopes: [], children: {}, watches: [], output: [], location: null,

      start: async (script, args = []) => {
        if (get().status === "starting" || get().status === "running" || get().status === "stopped") return;
        set({ status: "starting", script, error: null, exitCode: null, output: [], frames: [], scopes: [], children: {}, location: null });
        const client = new DapClient({ send: deps.send });
        dap = client;
        client.on("stopped", (b) => void onStopped(b));
        client.on("continued", () => set({ status: "running" }));
        client.on("terminated", () => finish());
        client.on("exited", (b) => set({ exitCode: b.exitCode ?? null }));
        client.on("output", (b) => {
          // Our own copy of the program's output comes from the host: only adapter messages are shown from here.
          if (b.category === "console" || b.category === "important") append({ kind: "console", text: String(b.output ?? "") });
        });
        try {
          processId = await deps.start(script, args, (event) => {
            if (event.kind === "message") client.receive(event.json);
            else if (event.kind === "output") append({ kind: event.stderr ? "stderr" : "stdout", text: event.text });
            else finish(event.code);
          });
          await client.request("initialize", { clientID: "mlstudio", clientName: "ML Studio", adapterID: "python", pathFormat: "path", linesStartAt1: true, columnsStartAt1: true });
          // The adapter says it is ready for breakpoints (`initialized`) only after attach has begun.
          const ready = client.once("initialized");
          const attached = client.begin("attach", { justMyCode: true });
          await ready;
          for (const [path, lines] of Object.entries(deps.breakpoints())) {
            await client.request("setBreakpoints", { source: { path: absolute(path) }, breakpoints: lines.map((line) => ({ line })) });
          }
          await client.request("configurationDone");
          await attached.answer;
          if (get().status === "starting") set({ status: "running" });
        } catch (e) {
          set({ error: message(e) });
          await deps.stop(processId).catch(() => {});
          processId = null;
          finish();
        }
      },

      resume: () => run("continue"),
      stepOver: () => run("next"),
      stepInto: () => run("stepIn"),
      stepOut: () => run("stepOut"),
      pause: async () => {
        if (dap && threadId !== null) await dap.request("pause", { threadId }).catch((e) => set({ error: message(e) }));
      },

      stop: async () => {
        const client = dap;
        if (client && get().status !== "ended") {
          await Promise.race([client.request("disconnect", { terminateDebuggee: true }).catch(() => {}), new Promise((r) => setTimeout(r, 1500))]);
        }
        await deps.stop(processId).catch(() => {});
        processId = null;
        finish();
      },

      selectFrame: async (id) => {
        try {
          await loadFrame(id);
        } catch (e) {
          set({ error: message(e) });
        }
      },

      expand: async (reference) => {
        try {
          await loadVariables(reference);
        } catch (e) {
          set({ error: message(e) });
        }
      },

      addWatch: async (expression) => {
        const text = expression.trim();
        if (!text || get().watches.some((w) => w.expression === text)) return;
        set((s) => ({ watches: [...s.watches, { expression: text }] }));
        await refreshWatches();
      },
      removeWatch: (index) => set((s) => ({ watches: s.watches.filter((_, i) => i !== index) })),

      evaluate: async (expression) => {
        const frameId = get().selectedFrame;
        append({ kind: "console", text: `> ${expression}\n` });
        if (!dap || frameId === null) {
          append({ kind: "stderr", text: "The program is not stopped: there is nothing to evaluate in.\n" });
          return;
        }
        try {
          const r = await dap.request<{ result: string }>("evaluate", { expression, frameId, context: "repl" });
          append({ kind: "result", text: `${r.result}\n` });
        } catch (e) {
          append({ kind: "stderr", text: `${message(e)}\n` });
        }
      },

      syncBreakpoints: async (path) => {
        if (!dap || !(get().status === "running" || get().status === "stopped")) return;
        const lines = deps.breakpoints()[path] ?? [];
        try {
          await dap.request("setBreakpoints", { source: { path: absolute(path) }, breakpoints: lines.map((line) => ({ line })) });
        } catch (e) {
          set({ error: message(e) });
        }
      },

      clearOutput: () => set({ output: [] }),
    };
  });
  return store;
}
