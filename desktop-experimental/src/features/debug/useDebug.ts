import { useMemo } from "react";
import { ipc } from "../../ipc";
import { createBreakpoints } from "./breakpoints";
import { createDebugSession } from "./session";

/** A project's breakpoints (remembered) and its debug session. */
export function useDebug(projectId: string, root: string) {
  return useMemo(() => {
    const storage = typeof localStorage === "undefined" ? null : localStorage;
    const breakpoints = createBreakpoints(projectId, storage);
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
