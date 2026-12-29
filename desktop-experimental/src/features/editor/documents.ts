import type { AppError, FileContent } from "@mlstudio/shared-types";
import { create, type StoreApi, type UseBoundStore } from "zustand";
import { toAppError } from "../../ipc";

export type Doc = {
  path: string;
  text: string;
  savedText: string;
  /** The file's modification time when it was read or last saved: sent back with a save. */
  modified: number;
  lineEnding: string;
  /** Set when the file on disk no longer matches what was opened. */
  conflict: "changed" | "deleted" | null;
};

export type DocumentsApi = {
  readFile: (path: string) => Promise<FileContent>;
  writeFile: (path: string, text: string, expectedModified: number | null) => Promise<number>;
};

type State = {
  docs: Record<string, Doc>;
  order: string[];
  active: string | null;
  error: AppError | null;
  open: (path: string) => Promise<void>;
  activate: (path: string) => void;
  setText: (path: string, text: string) => void;
  save: (path: string) => Promise<boolean>;
  /** Saves over whatever is on disk (after a conflict, when the person chose to). */
  overwrite: (path: string) => Promise<boolean>;
  reload: (path: string) => Promise<void>;
  close: (path: string) => void;
  /** Files changed on disk (by another program): refresh the open ones. */
  changedOnDisk: (paths: string[]) => Promise<void>;
  renamed: (from: string, to: string) => void;
  removed: (path: string) => void;
  clearError: () => void;
};

export type Documents = UseBoundStore<StoreApi<State>>;

export const isDirty = (d: Doc) => d.text !== d.savedText;

/** The open files of one project's editor. The host is passed in so it can be replaced in tests. */
export function createDocuments(api: DocumentsApi): Documents {
  const store = create<State>((set, get) => ({
    docs: {},
    order: [],
    active: null,
    error: null,

    open: async (path) => {
      if (get().docs[path]) {
        set({ active: path });
        return;
      }
      try {
        const file = await api.readFile(path);
        // Two quick opens of one file must not give two tabs.
        if (get().docs[path]) return;
        set((s) => ({
          docs: {
            ...s.docs,
            [path]: { path, text: file.text, savedText: file.text, modified: file.modified, lineEnding: file.lineEnding, conflict: null },
          },
          order: [...s.order, path],
          active: path,
          error: null,
        }));
      } catch (e) {
        set({ error: toAppError(e) });
      }
    },

    activate: (path) => get().docs[path] && set({ active: path }),

    setText: (path, text) =>
      set((s) => (s.docs[path] && s.docs[path].text !== text ? { docs: { ...s.docs, [path]: { ...s.docs[path], text } } } : s)),

    save: async (path) => saveWith(path, false),
    overwrite: async (path) => saveWith(path, true),

    reload: async (path) => {
      try {
        const file = await api.readFile(path);
        set((s) =>
          s.docs[path]
            ? {
                docs: {
                  ...s.docs,
                  [path]: { ...s.docs[path], text: file.text, savedText: file.text, modified: file.modified, lineEnding: file.lineEnding, conflict: null },
                },
              }
            : s,
        );
      } catch (e) {
        set({ error: toAppError(e) });
      }
    },

    close: (path) =>
      set((s) => {
        const { [path]: _gone, ...docs } = s.docs;
        const order = s.order.filter((p) => p !== path);
        const index = s.order.indexOf(path);
        const active = s.active === path ? (order[Math.min(index, order.length - 1)] ?? null) : s.active;
        return { docs, order, active };
      }),

    changedOnDisk: async (paths) => {
      for (const path of paths) {
        const doc = get().docs[path];
        if (!doc) continue;
        try {
          const file = await api.readFile(path);
          if (file.modified === doc.modified) continue; // our own save
          if (!isDirty(doc)) {
            // Nothing of the person's to lose: show what is on disk now.
            set((s) => ({
              docs: { ...s.docs, [path]: { ...doc, text: file.text, savedText: file.text, modified: file.modified, lineEnding: file.lineEnding, conflict: null } },
            }));
          } else {
            set((s) => ({ docs: { ...s.docs, [path]: { ...s.docs[path]!, conflict: "changed" } } }));
          }
        } catch (e) {
          const err = toAppError(e);
          if (err.code === "NOT_FOUND") set((s) => ({ docs: { ...s.docs, [path]: { ...s.docs[path]!, conflict: "deleted" } } }));
        }
      }
    },

    renamed: (from, to) =>
      set((s) => {
        const inside = (p: string) => p === from || p.startsWith(from + "/");
        const move = (p: string) => (inside(p) ? to + p.slice(from.length) : p);
        const docs: Record<string, Doc> = {};
        for (const [p, d] of Object.entries(s.docs)) docs[move(p)] = { ...d, path: move(p) };
        return { docs, order: s.order.map(move), active: s.active ? move(s.active) : null };
      }),

    removed: (path) => {
      for (const p of Object.keys(get().docs)) if (p === path || p.startsWith(path + "/")) get().close(p);
    },

    clearError: () => set({ error: null }),
  }));
  return store;

  async function saveWith(path: string, force: boolean): Promise<boolean> {
    const doc = store.getState().docs[path];
    if (!doc) return false;
    try {
      const text = doc.text;
      const modified = await api.writeFile(path, text, force ? null : doc.modified);
      store.setState((s) =>
        s.docs[path] ? { docs: { ...s.docs, [path]: { ...s.docs[path]!, savedText: text, modified, conflict: null } }, error: null } : s,
      );
      return true;
    } catch (e) {
      const err = toAppError(e);
      if (err.code === "CONFLICT") {
        store.setState((s) => ({ docs: { ...s.docs, [path]: { ...s.docs[path]!, conflict: "changed" } } }));
      } else {
        store.setState({ error: err });
      }
      return false;
    }
  }
}
