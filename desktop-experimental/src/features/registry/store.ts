import type { ModelVersion, RegisterModel, Verdict } from "@mlstudio/shared-types";
import { create, type StoreApi, type UseBoundStore } from "zustand";
import { toAppError } from "../../ipc";

export type RegistryApi = {
  list: () => Promise<ModelVersion[]>;
  register: (request: Omit<RegisterModel, "projectId">) => Promise<ModelVersion>;
  setStage: (id: string, stage: string) => Promise<ModelVersion>;
  update: (id: string, tags: string[], notes: string) => Promise<ModelVersion>;
  remove: (id: string) => Promise<void>;
  verify: (id: string) => Promise<Verdict>;
  filePath: (id: string) => Promise<string>;
};

export type Check = "checking" | Verdict;

type State = {
  models: ModelVersion[];
  checks: Record<string, Check>;
  error: string | null;
  loaded: boolean;
  /** The version registered last, to show it. */
  lastRegistered: string | null;
  refresh: () => Promise<void>;
  register: (request: Omit<RegisterModel, "projectId">) => Promise<ModelVersion | null>;
  setStage: (id: string, stage: string) => Promise<void>;
  update: (id: string, tags: string[], notes: string) => Promise<boolean>;
  remove: (id: string) => Promise<void>;
  verify: (id: string) => Promise<void>;
  filePath: (id: string) => Promise<string | null>;
  clearError: () => void;
};

export type RegistryStore = UseBoundStore<StoreApi<State>>;

export type ModelGroup = { name: string; versions: ModelVersion[]; production: ModelVersion | null };

/** Versions grouped by model name, names in alphabetical order, the newest version first. */
export function groupByName(models: ModelVersion[]): ModelGroup[] {
  const byName = new Map<string, ModelVersion[]>();
  for (const m of models) byName.set(m.name, [...(byName.get(m.name) ?? []), m]);
  return [...byName]
    .sort(([a], [b]) => a.localeCompare(b, undefined, { sensitivity: "base" }))
    .map(([name, versions]) => {
      const sorted = [...versions].sort((a, b) => b.version - a.version);
      return { name, versions: sorted, production: sorted.find((v) => v.stage === "production") ?? null };
    });
}

/** A registry name from a run's name: only the characters a model name allows. */
export function suggestName(runName: string): string {
  const cleaned = runName.replace(/[^A-Za-z0-9 _-]+/g, "-").replace(/\s+/g, " ").trim().slice(0, 60).trim();
  return cleaned || "model";
}

export function createRegistryStore(api: RegistryApi): RegistryStore {
  return create<State>((set, get) => {
    const fail = (e: unknown) => set({ error: toAppError(e).message });
    const put = (m: ModelVersion) => set((s) => ({ models: s.models.map((x) => (x.id === m.id ? m : x)) }));
    return {
      models: [],
      checks: {},
      error: null,
      loaded: false,
      lastRegistered: null,
      refresh: async () => {
        try {
          set({ models: await api.list(), loaded: true, error: null });
        } catch (e) {
          set({ loaded: true });
          fail(e);
        }
      },
      register: async (request) => {
        try {
          const made = await api.register(request);
          await get().refresh();
          set({ lastRegistered: made.id });
          return made;
        } catch (e) {
          fail(e);
          return null;
        }
      },
      // A stage change can archive another version of the name, so the whole list is read again.
      setStage: async (id, stage) => {
        try {
          await api.setStage(id, stage);
          await get().refresh();
        } catch (e) {
          fail(e);
        }
      },
      update: async (id, tags, notes) => {
        try {
          put(await api.update(id, tags, notes));
          return true;
        } catch (e) {
          fail(e);
          return false;
        }
      },
      remove: async (id) => {
        try {
          await api.remove(id);
        } catch (e) {
          fail(e);
        }
        await get().refresh();
      },
      verify: async (id) => {
        set((s) => ({ checks: { ...s.checks, [id]: "checking" } }));
        try {
          const verdict = await api.verify(id);
          set((s) => ({ checks: { ...s.checks, [id]: verdict } }));
        } catch (e) {
          set((s) => {
            const { [id]: _gone, ...rest } = s.checks;
            return { checks: rest };
          });
          fail(e);
        }
      },
      filePath: async (id) => {
        try {
          return await api.filePath(id);
        } catch (e) {
          fail(e);
          return null;
        }
      },
      clearError: () => set({ error: null }),
    };
  });
}
