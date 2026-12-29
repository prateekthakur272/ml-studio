import type { Diagnostic } from "@mlstudio/shared-types";
import { useEffect, useState } from "react";
import { ipc, toAppError } from "../../ipc";
import { languageOf } from "../../lib/paths";

/**
 * Ruff's findings for the open file, a moment after the text stops changing. Unsaved text is checked
 * too. If Ruff is not available the reason is kept (once) instead of failing on every keystroke.
 */
export function useDiagnostics(projectId: string, path: string | null, text: string, delayMs = 700) {
  const [diagnostics, setDiagnostics] = useState<Diagnostic[]>([]);
  const [unavailable, setUnavailable] = useState<string | null>(null);

  useEffect(() => {
    if (path === null || languageOf(path) !== "python" || unavailable) {
      setDiagnostics([]);
      return;
    }
    let current = true;
    const timer = setTimeout(() => {
      ipc
        .lintFile(projectId, path, text)
        .then((found) => current && setDiagnostics(found))
        .catch((e) => {
          if (!current) return;
          const err = toAppError(e);
          setDiagnostics([]);
          if (err.code === "TOOL_MISSING") setUnavailable(err.message);
        });
    }, delayMs);
    return () => {
      current = false;
      clearTimeout(timer);
    };
  }, [projectId, path, text, delayMs, unavailable]);

  return { diagnostics, unavailable, retry: () => setUnavailable(null) };
}
