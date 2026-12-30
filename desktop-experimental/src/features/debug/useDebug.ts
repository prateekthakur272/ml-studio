import { useMemo } from "react";
import { ipc } from "../../ipc";
import { createBreakpoints, parseBreakpoints } from "./breakpoints";
import { createDebugSession } from "./session";

/** A project's breakpoints (remembered in the project) and its debug session. */
export function useDebug(projectId: string, root: string) {
  return useMemo(() => {
    // Breakpoints belong to the project: they are kept in its folder, not in the web view's storage.
    const storage = {
      getItem: () => null,
      setItem: (_key: string, value: string) => {
        void ipc.projectStateSet(projectId, "breakpoints", value).catch(() => undefined);
      },
    };
    const breakpoints = createBreakpoints(projectId, storage);
    void ipc
      .projectStateGet(projectId, "breakpoints")
      .then((saved) => {
        if (saved) breakpoints.setState({ byPath: parseBreakpoints(saved) });
      })
      .catch(() => undefined);
    const session = createDebugSession({
      root,
      start: (script, args, onEvent) => ipc.debugStart(projectId, script, args, onEvent),
      send: (json) => ipc.debugSend(projectId, json),
      stop: (processId) => ipc.debugStop(projectId, processId),
      forget: () => ipc.debugForget(projectId),
      breakpoints: () => breakpoints.getState().byPath,
    });
    return { breakpoints, session };
  }, [projectId, root]);
}
