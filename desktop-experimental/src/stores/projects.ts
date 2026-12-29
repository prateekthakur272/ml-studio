import type { AppError, Project } from "@mlstudio/shared-types";
import { create } from "zustand";
import { ipc, toAppError } from "../ipc";

type State = {
  projects: Project[];
  loaded: boolean;
  error: AppError | null;
  refresh: () => Promise<void>;
  /** Run an action that changes projects; keeps the error for the screen. */
  attempt: <T>(action: () => Promise<T>) => Promise<T | undefined>;
  clearError: () => void;
};

export const useProjects = create<State>((set, get) => ({
  projects: [],
  loaded: false,
  error: null,
  refresh: async () => {
    try {
      set({ projects: await ipc.listProjects(), loaded: true });
    } catch (e) {
      set({ error: toAppError(e), loaded: true });
    }
  },
  attempt: async (action) => {
    set({ error: null });
    try {
      const result = await action();
      await get().refresh();
      return result;
    } catch (e) {
      set({ error: toAppError(e) });
      return undefined;
    }
  },
  clearError: () => set({ error: null }),
}));
