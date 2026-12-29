import type { Run, StartRun } from "@mlstudio/shared-types";
import { create, type StoreApi, type UseBoundStore } from "zustand";
import { toAppError } from "../../ipc";

export type RunsApi = {
  list: () => Promise<Run[]>;
  get: (runId: string) => Promise<Run>;
  start: (start: Omit<StartRun, "projectId">) => Promise<Run>;
  resume: (runId: string) => Promise<Run>;
  cancel: (runId: string) => Promise<void>;
  remove: (runId: string) => Promise<void>;
};

type State = {
  runs: Run[];
  selected: string | null;
  /** Runs drawn together in the charts (the selected one is always drawn). */
  compared: string[];
  error: string | null;
  loaded: boolean;
  refresh: () => Promise<void>;
  /** A run changed on the host: fetch just that one. */
  changed: (runId: string) => Promise<void>;
  select: (runId: string | null) => void;
  toggleCompare: (runId: string) => void;
  start: (start: Omit<StartRun, "projectId">) => Promise<Run | null>;
  resume: (runId: string) => Promise<void>;
  cancel: (runId: string) => Promise<void>;
  remove: (runId: string) => Promise<void>;
  clearError: () => void;
};

export type RunsStore = UseBoundStore<StoreApi<State>>;

const newestFirst = (a: Run, b: Run) => b.createdAt - a.createdAt || a.id.localeCompare(b.id);

/** The experiment list of one project. Answers to the host go through `api`, so tests need no window. */
export function createRunsStore(api: RunsApi): RunsStore {
  return create<State>((set, get) => {
    const put = (run: Run) =>
      set((s) => ({ runs: [...s.runs.filter((r) => r.id !== run.id), run].sort(newestFirst) }));
    const fail = (e: unknown) => set({ error: toAppError(e).message });
    return {
      runs: [],
      selected: null,
      compared: [],
      error: null,
      loaded: false,
      refresh: async () => {
        try {
          const runs = (await api.list()).sort(newestFirst);
          set((s) => ({ runs, loaded: true, error: null, selected: s.selected && runs.some((r) => r.id === s.selected) ? s.selected : null }));
        } catch (e) {
          set({ loaded: true });
          fail(e);
        }
      },
      changed: async (runId) => {
        try {
          put(await api.get(runId));
        } catch (e) {
          // Deleted meanwhile: drop it from the list instead of showing an error.
          if (toAppError(e).code === "NOT_FOUND") {
            set((s) => ({ runs: s.runs.filter((r) => r.id !== runId), compared: s.compared.filter((c) => c !== runId), selected: s.selected === runId ? null : s.selected }));
          } else fail(e);
        }
      },
      select: (selected) => set({ selected }),
      toggleCompare: (runId) =>
        set((s) => ({ compared: s.compared.includes(runId) ? s.compared.filter((c) => c !== runId) : [...s.compared, runId] })),
      start: async (start) => {
        try {
          const run = await api.start(start);
          put(run);
          set({ selected: run.id, error: null });
          return run;
        } catch (e) {
          fail(e);
          return null;
        }
      },
      resume: async (runId) => {
        try {
          const run = await api.resume(runId);
          put(run);
          set({ selected: run.id, error: null });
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
      remove: async (runId) => {
        try {
          await api.remove(runId);
          set((s) => ({ runs: s.runs.filter((r) => r.id !== runId), compared: s.compared.filter((c) => c !== runId), selected: s.selected === runId ? null : s.selected }));
        } catch (e) {
          fail(e);
        }
      },
      clearError: () => set({ error: null }),
    };
  });
}
