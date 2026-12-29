import type { Entry } from "@mlstudio/shared-types";
import { create, type StoreApi, type UseBoundStore } from "zustand";
import { toAppError } from "../../ipc";
import { ancestorsOf, parentOf } from "../../lib/paths";

export type TreeApi = { listDir: (path: string) => Promise<Entry[]> };

type State = {
  /** The contents of each folder that has been read, by folder path ("" is the project). */
  children: Record<string, Entry[]>;
  expanded: Record<string, true>;
  loading: Record<string, true>;
  error: string | null;
  /** Reads a folder (again, if already read). */
  load: (dir: string) => Promise<void>;
  toggle: (dir: string) => Promise<void>;
  /** Opens every folder above `path`, so the file shows in the tree. */
  reveal: (path: string) => Promise<void>;
  /** Files changed on disk: read again the folders that are showing. */
  refreshFor: (paths: string[]) => Promise<void>;
};

export type Tree = UseBoundStore<StoreApi<State>>;

export function createTree(api: TreeApi): Tree {
  const store: Tree = create<State>((set, get) => ({
    children: {},
    expanded: {},
    loading: {},
    error: null,

    load: async (dir) => {
      set((s) => ({ loading: { ...s.loading, [dir]: true } }));
      try {
        const entries = await api.listDir(dir);
        set((s) => ({ children: { ...s.children, [dir]: entries }, error: null }));
      } catch (e) {
        const err = toAppError(e);
        // A folder that has gone is simply not shown any more.
        if (err.code === "NOT_FOUND") {
          set((s) => {
            const { [dir]: _a, ...children } = s.children;
            const { [dir]: _b, ...expanded } = s.expanded;
            return { children, expanded };
          });
        } else {
          set({ error: err.message });
        }
      } finally {
        set((s) => {
          const { [dir]: _l, ...loading } = s.loading;
          return { loading };
        });
      }
    },

    toggle: async (dir) => {
      if (get().expanded[dir]) {
        set((s) => {
          const { [dir]: _x, ...expanded } = s.expanded;
          return { expanded };
        });
        return;
      }
      set((s) => ({ expanded: { ...s.expanded, [dir]: true } }));
      if (!get().children[dir]) await get().load(dir);
    },

    reveal: async (path) => {
      for (const dir of ancestorsOf(path)) {
        if (dir === "") {
          if (!get().children[""]) await get().load("");
          continue;
        }
        set((s) => ({ expanded: { ...s.expanded, [dir]: true } }));
        if (!get().children[dir]) await get().load(dir);
      }
    },

    refreshFor: async (paths) => {
      const dirs = new Set<string>();
      for (const p of paths) {
        // A changed file changes its folder's listing (size, new, gone); a changed folder, its parent's.
        for (const d of [parentOf(p), p]) if (get().children[d]) dirs.add(d);
      }
      await Promise.all([...dirs].map((d) => get().load(d)));
    },
  }));
  return store;
}
