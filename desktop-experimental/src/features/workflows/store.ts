import type { FileProblem, Listing, Workflow, WorkflowRun } from "@mlstudio/shared-types";
import { create, type StoreApi, type UseBoundStore } from "zustand";
import { toAppError } from "../../ipc";

export type WorkflowsApi = {
  list: () => Promise<Listing>;
  save: (workflow: Workflow) => Promise<void>;
  remove: (name: string) => Promise<void>;
  start: (name: string) => Promise<WorkflowRun>;
  cancel: (runId: string) => Promise<void>;
  runs: () => Promise<WorkflowRun[]>;
  run: (runId: string) => Promise<WorkflowRun>;
};

type State = {
  workflows: Workflow[];
  /** Workflow files that cannot be used, with the reason and the line. */
  problems: FileProblem[];
  runs: WorkflowRun[];
  selected: string | null;
  error: string | null;
  loaded: boolean;
  refresh: () => Promise<void>;
  select: (name: string | null) => void;
  save: (workflow: Workflow, replacing: string | null) => Promise<boolean>;
  remove: (name: string) => Promise<void>;
  start: (name: string) => Promise<void>;
  cancel: (runId: string) => Promise<void>;
  /** A workflow run changed on the host: fetch just that one. */
  changed: (runId: string) => Promise<void>;
  clearError: () => void;
};

export type WorkflowsStore = UseBoundStore<StoreApi<State>>;

const newestFirst = (a: WorkflowRun, b: WorkflowRun) => b.createdAt - a.createdAt || a.id.localeCompare(b.id);

export function createWorkflowsStore(api: WorkflowsApi): WorkflowsStore {
  return create<State>((set, get) => {
    const fail = (e: unknown) => set({ error: toAppError(e).message });
    return {
      workflows: [],
      problems: [],
      runs: [],
      selected: null,
      error: null,
      loaded: false,
      refresh: async () => {
        try {
          const [{ workflows, problems }, runs] = await Promise.all([api.list(), api.runs()]);
          set((s) => ({ workflows, problems, runs: runs.sort(newestFirst), loaded: true, error: null, selected: s.selected && workflows.some((w) => w.name === s.selected) ? s.selected : null }));
        } catch (e) {
          set({ loaded: true });
          fail(e);
        }
      },
      select: (selected) => set({ selected }),
      save: async (workflow, replacing) => {
        try {
          await api.save(workflow);
          // A renamed workflow is a new file: the old one is removed after the new one is safely written.
          if (replacing && replacing !== workflow.name) await api.remove(replacing);
          set({ selected: workflow.name });
          await get().refresh();
          return true;
        } catch (e) {
          fail(e);
          return false;
        }
      },
      remove: async (name) => {
        try {
          await api.remove(name);
          set((s) => ({ selected: s.selected === name ? null : s.selected }));
          await get().refresh();
        } catch (e) {
          fail(e);
        }
      },
      start: async (name) => {
        try {
          const run = await api.start(name);
          set((s) => ({ runs: [run, ...s.runs.filter((r) => r.id !== run.id)].sort(newestFirst), error: null }));
        } catch (e) {
          fail(e);
        }
      },
      cancel: async (runId) => {
        try {
          await api.cancel(runId);
        } catch (e) {
          fail(e);
        }
      },
      changed: async (runId) => {
        try {
          const run = await api.run(runId);
          set((s) => ({ runs: [run, ...s.runs.filter((r) => r.id !== run.id)].sort(newestFirst) }));
        } catch (e) {
          fail(e);
        }
      },
      clearError: () => set({ error: null }),
    };
  });
}
