import type { EnvFinished } from "@mlstudio/shared-types";
import { useEffect, useState } from "react";
import { ipc, on, toAppError } from "../../ipc";
import { LanguageClient, type LspState } from "./languageClient";

export type LanguageServerModel = { client: LanguageClient | null; state: LspState; failure: string | null; retry: () => void };

/**
 * The project's language server, started when a Python file is first opened, started again when the
 * project's packages change (the server read the old ones), stopped when the editor goes away.
 */
export function useLanguageServer(projectId: string, wanted: boolean): LanguageServerModel {
  const [client, setClient] = useState<LanguageClient | null>(null);
  const [state, setState] = useState<LspState>("idle");
  const [failure, setFailure] = useState<string | null>(null);
  const [attempt, setAttempt] = useState(0);

  useEffect(() => {
    if (!wanted) return;
    const made = new LanguageClient({
      start: (onEvent) => ipc.lspStart(projectId, onEvent),
      send: (json) => ipc.lspSend(projectId, json),
      stop: () => ipc.lspStop(projectId),
    });
    made.onState((s) => {
      setState(s);
      setFailure(made.failure);
    });
    setClient(made);
    void made.start().catch((e) => setFailure(toAppError(e).message));
    return () => {
      void made.dispose();
      setClient((c) => (c === made ? null : c));
    };
  }, [projectId, wanted, attempt]);

  useEffect(() => {
    // New packages (or a new interpreter): the server must read them again.
    const stop = on<EnvFinished>("env://finished", (f) => {
      if (f.projectId === projectId && f.state) setAttempt((n) => n + 1);
    });
    return () => void stop.then((s) => s());
  }, [projectId]);

  return { client, state, failure, retry: () => setAttempt((n) => n + 1) };
}
