import type { FileContent, KernelState } from "@mlstudio/shared-types";
import { create, type StoreApi, type UseBoundStore } from "zustand";
import { toAppError } from "../../ipc";
import { emptyNotebook, newCell, NotebookError, parseNotebook, serializeNotebook, type Cell, type Notebook } from "./model";
import { applyEvent, parseEvent, type RunningOutputs } from "./outputs";

export type NotebookApi = {
  read: (path: string) => Promise<FileContent>;
  save: (path: string, text: string, expectedModified: number | null) => Promise<number>;
  trusted: (path: string) => Promise<boolean>;
  trust: (path: string) => Promise<void>;
  execute: (path: string, code: string, onEvent: (json: string) => void) => Promise<void>;
  interrupt: (path: string) => Promise<KernelState>;
  restart: (path: string) => Promise<KernelState>;
  stop: (path: string) => Promise<KernelState>;
  kernelState: (path: string) => Promise<KernelState>;
};

type State = {
  path: string;
  notebook: Notebook | null;
  status: "loading" | "ready" | "error";
  error: string | null;
  /** The file's modification time when it was read or last saved. */
  modified: number;
  dirty: boolean;
  /** A save was refused because the file changed on disk since. */
  conflict: boolean;
  trusted: boolean;
  kernel: KernelState | null;
  selected: string | null;
  running: string | null;
  queue: string[];
  /** A message about the last run that did not start or was cut short (not trusted, kernel gone). */
  notice: string | null;
  load: () => Promise<void>;
  save: (force?: boolean) => Promise<boolean>;
  trust: () => Promise<void>;
  setSource: (id: string, source: string) => void;
  select: (id: string) => void;
  addCell: (afterId: string | null, type?: Cell["cell_type"]) => string;
  deleteCell: (id: string) => void;
  moveCell: (id: string, delta: -1 | 1) => void;
  setType: (id: string, type: Cell["cell_type"]) => void;
  clearOutputs: (id?: string) => void;
  /** Queues a cell to run; cells run one at a time, in the order asked. */
  run: (id: string) => void;
  /** Runs a cell and selects the next, adding one at the end if there is none. */
  runAndAdvance: (id: string) => void;
  runAll: () => void;
  interrupt: () => Promise<void>;
  restart: () => Promise<void>;
  refreshKernel: () => Promise<void>;
  dismissNotice: () => void;
};

export type NotebookStore = UseBoundStore<StoreApi<State>>;

const message = (e: unknown) => (e instanceof NotebookError ? e.message : toAppError(e).message);

/** One open notebook: its cells, what is running, and its kernel. The host is passed in so tests can replace it. */
export function createNotebookStore(path: string, api: NotebookApi): NotebookStore {
  let wholeRun = false; // "run all": an error stops the rest
  const store: NotebookStore = create<State>((set, get) => {
    const edit = (id: string, change: (c: Cell) => Cell) =>
      set((s) =>
        s.notebook ? { notebook: { ...s.notebook, cells: s.notebook.cells.map((c) => (c.id === id ? change(c) : c)) }, dirty: true } : s,
      );
    const find = (id: string) => get().notebook?.cells.find((c) => c.id === id);

    const runCell = async (id: string): Promise<"ok" | "error" | "aborted" | "dead"> => {
      const cell = find(id);
      if (!cell) return "aborted";
      let outputs: RunningOutputs = { outputs: [], clearOnNext: false };
      let result: "ok" | "error" | "aborted" | "dead" = "ok";
      set({ running: id, notice: null });
      edit(id, (c) => ({ ...c, outputs: [], execution_count: null }));
      try {
        await api.execute(path, cell.source, (json) => {
          const event = parseEvent(json);
          if (!event) return;
          if (event.type === "done") {
            result = event.status;
            edit(id, (c) => ({ ...c, execution_count: event.execution_count ?? c.execution_count }));
            return;
          }
          if (event.type === "input") {
            edit(id, (c) => ({ ...c, execution_count: event.execution_count }));
            return;
          }
          const next = applyEvent(outputs, event);
          if (next !== outputs) {
            outputs = next;
            edit(id, (c) => ({ ...c, outputs: next.outputs }));
          }
        });
      } catch (e) {
        result = "dead";
        set({ notice: message(e) });
      }
      return result;
    };

    let pumping = false;
    const pump = async () => {
      if (pumping) return;
      pumping = true;
      try {
        while (get().queue.length > 0) {
          const [id, ...rest] = get().queue;
          set({ queue: rest });
          const cell = find(id!);
          if (!cell || cell.cell_type !== "code") continue;
          const result = await runCell(id!);
          if (result !== "ok" && wholeRun) set({ queue: [] });
          if (result === "dead") set({ queue: [] });
        }
      } finally {
        pumping = false;
        wholeRun = false;
        set({ running: null });
        void get().refreshKernel();
      }
    };

    const enqueue = (ids: string[]) => {
      if (!get().trusted) {
        set({ notice: "This notebook is not trusted, so it cannot run code. Trust it first." });
        return;
      }
      set((s) => ({ queue: [...s.queue, ...ids.filter((i) => !s.queue.includes(i) && i !== s.running)] }));
      void pump();
    };

    return {
      path, notebook: null, status: "loading", error: null, modified: 0, dirty: false, conflict: false, trusted: false, kernel: null,
      selected: null, running: null, queue: [], notice: null,

      load: async () => {
        set({ status: "loading", error: null });
        try {
          const file = await api.read(path);
          const notebook = file.text.trim() === "" ? emptyNotebook() : parseNotebook(file.text);
          const trusted = await api.trusted(path).catch(() => false);
          set({ notebook, modified: file.modified, dirty: false, conflict: false, trusted, status: "ready", selected: notebook.cells[0]?.id ?? null, queue: [], running: null });
          void get().refreshKernel();
        } catch (e) {
          set({ status: "error", error: message(e) });
        }
      },

      save: async (force = false) => {
        const nb = get().notebook;
        if (!nb) return false;
        const text = serializeNotebook(nb);
        try {
          const modified = await api.save(path, text, force ? null : get().modified);
          // Edits made while the save was going are still unsaved.
          set((s) => ({ modified, dirty: s.notebook === nb ? false : s.dirty, conflict: false }));
          return true;
        } catch (e) {
          const err = toAppError(e);
          if (err.code === "CONFLICT") set({ conflict: true });
          else set({ error: err.message });
          return false;
        }
      },

      trust: async () => {
        // What is trusted is what is on disk: save what is on screen first.
        if (get().dirty && !(await get().save())) return;
        try {
          await api.trust(path);
          set({ trusted: true, notice: null });
        } catch (e) {
          set({ notice: message(e) });
        }
      },

      setSource: (id, source) => edit(id, (c) => (c.source === source ? c : { ...c, source })),
      select: (id) => set({ selected: id }),

      addCell: (afterId, type = "code") => {
        const cell = newCell(type);
        set((s) => {
          if (!s.notebook) return s;
          const at = afterId === null ? 0 : s.notebook.cells.findIndex((c) => c.id === afterId) + 1;
          const cells = [...s.notebook.cells];
          cells.splice(at, 0, cell);
          return { notebook: { ...s.notebook, cells }, selected: cell.id, dirty: true };
        });
        return cell.id;
      },

      deleteCell: (id) =>
        set((s) => {
          if (!s.notebook) return s;
          const at = s.notebook.cells.findIndex((c) => c.id === id);
          if (at < 0) return s;
          let cells = s.notebook.cells.filter((c) => c.id !== id);
          // A notebook always has a cell to type in.
          if (cells.length === 0) cells = [newCell("code")];
          const selected = s.selected === id ? cells[Math.min(at, cells.length - 1)]!.id : s.selected;
          return { notebook: { ...s.notebook, cells }, selected, queue: s.queue.filter((q) => q !== id), dirty: true };
        }),

      moveCell: (id, delta) =>
        set((s) => {
          if (!s.notebook) return s;
          const cells = [...s.notebook.cells];
          const at = cells.findIndex((c) => c.id === id);
          const to = at + delta;
          if (at < 0 || to < 0 || to >= cells.length) return s;
          [cells[at], cells[to]] = [cells[to]!, cells[at]!];
          return { notebook: { ...s.notebook, cells }, dirty: true };
        }),

      setType: (id, type) => edit(id, (c) => (c.cell_type === type ? c : { ...c, cell_type: type, outputs: [], execution_count: null })),

      clearOutputs: (id) =>
        set((s) =>
          s.notebook
            ? { notebook: { ...s.notebook, cells: s.notebook.cells.map((c) => (id === undefined || c.id === id ? { ...c, outputs: [], execution_count: null } : c)) }, dirty: true }
            : s,
        ),

      run: (id) => enqueue([id]),

      runAndAdvance: (id) => {
        const nb = get().notebook;
        if (!nb) return;
        const at = nb.cells.findIndex((c) => c.id === id);
        if (nb.cells[at]?.cell_type === "code") get().run(id);
        const next = nb.cells[at + 1];
        set({ selected: next ? next.id : get().addCell(id) });
      },

      runAll: () => {
        wholeRun = true;
        enqueue((get().notebook?.cells ?? []).filter((c) => c.cell_type === "code").map((c) => c.id));
      },

      interrupt: async () => {
        // Nothing waiting runs after an interruption.
        set({ queue: [] });
        try {
          set({ kernel: await api.interrupt(path) });
        } catch (e) {
          set({ notice: message(e) });
        }
      },

      restart: async () => {
        set({ queue: [] });
        try {
          set({ kernel: await api.restart(path), notice: null });
        } catch (e) {
          set({ notice: message(e) });
        }
      },

      refreshKernel: async () => {
        try {
          set({ kernel: await api.kernelState(path) });
        } catch {
          /* no kernel yet, or no Python: the toolbar shows it as not started */
        }
      },

      dismissNotice: () => set({ notice: null }),
    };
  });
  return store;
}
