import type { EnvFinished, EnvProgress, EnvState, Interpreter } from "@mlstudio/shared-types";
import { useCallback, useEffect, useState } from "react";
import { ipc, on, toAppError, type EnvChange } from "../../ipc";
import { appendLog } from "./envLog";

export type PythonModel = {
  interpreter: Interpreter | null;
  env: EnvState | null;
  busy: boolean;
  log: string[];
  error: string | null;
  run: (change: EnvChange) => Promise<void>;
  cancel: () => void;
  refresh: () => Promise<void>;
  clearError: () => void;
};

/** The project's interpreter and environment, kept in step with what the host reports. */
export function usePython(projectId: string): PythonModel {
  const [interpreter, setInterpreter] = useState<Interpreter | null>(null);
  const [env, setEnv] = useState<EnvState | null>(null);
  const [busy, setBusy] = useState(false);
  const [log, setLog] = useState<string[]>([]);
  const [error, setError] = useState<string | null>(null);

  const refresh = useCallback(async () => {
    try {
      const [chosen, state] = await Promise.all([ipc.getInterpreter(projectId), ipc.envState(projectId)]);
      setInterpreter(chosen);
      setEnv(state);
    } catch (e) {
      setError(toAppError(e).message);
    }
  }, [projectId]);

  useEffect(() => {
    void refresh();
    const stops = [
      on<EnvProgress>("env://progress", (p) => {
        if (p.projectId === projectId) setLog((l) => appendLog(l, p.line));
      }),
      on<EnvFinished>("env://finished", (f) => {
        if (f.projectId !== projectId) return;
        setBusy(false);
        if (f.error) setError(f.error);
        if (f.cancelled) setLog((l) => appendLog(l, "Cancelled."));
        if (f.state) setEnv(f.state);
        void refresh();
      }),
    ];
    return () => stops.forEach((s) => void s.then((stop) => stop()));
  }, [projectId, refresh]);

  const run = useCallback(
    async (change: EnvChange) => {
      setError(null);
      setLog([]);
      setBusy(true);
      try {
        await ipc.envRun(projectId, change);
      } catch (e) {
        setBusy(false);
        setError(toAppError(e).message);
      }
    },
    [projectId],
  );

  return {
    interpreter,
    env,
    busy,
    log,
    error,
    run,
    cancel: () => void ipc.envCancel(projectId).catch(() => {}),
    refresh,
    clearError: () => setError(null),
  };
}
