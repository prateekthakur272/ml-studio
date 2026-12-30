import { create } from "zustand";

type Storage = { getItem: (k: string) => string | null; setItem: (k: string, v: string) => void };

type State = {
  /** Lines (1-based, sorted) with a breakpoint, by project-relative path. */
  byPath: Record<string, number[]>;
  toggle: (path: string, line: number) => void;
  /** After text is inserted or removed above, breakpoints below move with it: set them as they are now. */
  set: (path: string, lines: number[]) => void;
  moved: (from: string, to: string) => void;
  removed: (path: string) => void;
};

/** The breakpoints in a saved document; anything that is not a list of positive whole line numbers is dropped. */
export function parseBreakpoints(text: string | null): Record<string, number[]> {
  const found: Record<string, number[]> = {};
  try {
    const parsed = JSON.parse(text ?? "{}");
    if (parsed && typeof parsed === "object") {
      for (const [path, lines] of Object.entries(parsed)) {
        if (Array.isArray(lines)) found[path] = lines.filter((n): n is number => Number.isInteger(n) && n > 0).sort((a, b) => a - b);
      }
    }
  } catch {
    return {};
  }
  return found;
}

/** A project's breakpoints. Where they are kept is the caller's `storage` (the app keeps them in the project's folder). */
export function createBreakpoints(projectId: string, storage: Storage | null) {
  const key = `mlstudio.breakpoints.${projectId}`;
  const initial = parseBreakpoints(storage?.getItem(key) ?? null);
  const store = create<State>((set, get) => {
    const save = () => {
      try {
        storage?.setItem(key, JSON.stringify(get().byPath));
      } catch {
        /* a full or blocked store: breakpoints just are not remembered */
      }
    };
    const put = (byPath: Record<string, number[]>) => {
      set({ byPath: Object.fromEntries(Object.entries(byPath).filter(([, l]) => l.length > 0)) });
      save();
    };
    return {
      byPath: initial,
      toggle: (path, line) => {
        const lines = get().byPath[path] ?? [];
        put({ ...get().byPath, [path]: lines.includes(line) ? lines.filter((l) => l !== line) : [...lines, line].sort((a, b) => a - b) });
      },
      set: (path, lines) => put({ ...get().byPath, [path]: [...new Set(lines)].filter((l) => l > 0).sort((a, b) => a - b) }),
      moved: (from, to) => {
        const next: Record<string, number[]> = {};
        for (const [p, l] of Object.entries(get().byPath)) next[p === from || p.startsWith(from + "/") ? to + p.slice(from.length) : p] = l;
        put(next);
      },
      removed: (path) => put(Object.fromEntries(Object.entries(get().byPath).filter(([p]) => p !== path && !p.startsWith(path + "/")))),
    };
  });
  return store;
}

export type Breakpoints = ReturnType<typeof createBreakpoints>;
