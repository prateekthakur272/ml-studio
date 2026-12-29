import { create } from "zustand";

type Pending = { projectId: string; paths: string[]; mount: boolean; resolve: (allowed: boolean) => void };

type State = {
  /** The question on screen, if any; others wait their turn. */
  current: Pending | null;
  queue: Pending[];
  ask: (projectId: string, paths: string[], mount?: boolean) => Promise<boolean>;
  answer: (allowed: boolean) => void;
};

/** A question the host raised: this project may not read these paths yet. The answer goes back to the call that
 *  was refused, which then tries again (or fails with the refusal). */
export const useAccessPrompt = create<State>((set, get) => ({
  current: null,
  queue: [],
  ask: (projectId, paths, mount = false) =>
    new Promise<boolean>((resolve) => {
      const item = { projectId, paths, mount, resolve };
      set((s) => (s.current ? { queue: [...s.queue, item] } : { current: item }));
    }),
  answer: (allowed) => {
    const { current, queue } = get();
    current?.resolve(allowed);
    set({ current: queue[0] ?? null, queue: queue.slice(1) });
  },
}));

/** The paths a NEEDS_ACCESS error carries in its details, or null. */
export function pathsOfError(details: string | null | undefined): string[] | null {
  if (!details) return null;
  try {
    const parsed = JSON.parse(details) as { paths?: unknown };
    const paths = Array.isArray(parsed.paths) ? parsed.paths.filter((p): p is string => typeof p === "string") : [];
    return paths.length > 0 ? paths : null;
  } catch {
    return null;
  }
}

/** Whether a NEEDS_ACCESS refusal is about datasets, which are mounted, and not about other files, which are allowed. */
export function isMountRequest(details: string | null | undefined): boolean {
  if (!details) return false;
  try {
    return (JSON.parse(details) as { mount?: unknown }).mount === true;
  } catch {
    return false;
  }
}
