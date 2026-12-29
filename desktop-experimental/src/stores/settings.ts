import type { AppSettings, Theme } from "@mlstudio/shared-types";
import { create } from "zustand";
import { ipc, toAppError } from "../ipc";

export const defaultSettings: AppSettings = {
  theme: "system",
  editorFontSize: 14,
  terminalFontSize: 13,
  restoreWindows: true,
};

type State = {
  settings: AppSettings;
  error: string | null;
  load: () => Promise<void>;
  save: (next: AppSettings) => Promise<boolean>;
  /** Used when another window changed the settings. */
  apply: (next: AppSettings) => void;
};

export const useSettings = create<State>((set) => ({
  settings: defaultSettings,
  error: null,
  load: async () => {
    try {
      set({ settings: await ipc.getSettings(), error: null });
    } catch (e) {
      set({ error: toAppError(e).message });
    }
  },
  save: async (next) => {
    try {
      set({ settings: await ipc.updateSettings(next), error: null });
      return true;
    } catch (e) {
      set({ error: toAppError(e).message });
      return false;
    }
  },
  apply: (next) => set({ settings: next }),
}));

/** The class on <html> for a theme choice; `system` follows the OS. */
export function resolveTheme(theme: Theme, prefersDark: boolean): "light" | "dark" {
  return theme === "system" ? (prefersDark ? "dark" : "light") : theme;
}
