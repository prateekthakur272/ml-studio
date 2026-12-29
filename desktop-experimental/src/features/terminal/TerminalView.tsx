import { FitAddon } from "@xterm/addon-fit";
import { Terminal } from "@xterm/xterm";
import "@xterm/xterm/css/xterm.css";
import { useEffect, useRef } from "react";
import { ipc } from "../../ipc";
import { decodeBase64 } from "./bytes";

type Props = {
  projectId: string;
  fontSize: number;
  visible: boolean;
  /** Called once with the process id when the shell has started. */
  onStarted: (id: string) => void;
  onExit: (code: number | null) => void;
};

/** One shell. The terminal stays mounted (hidden) while its tab is in the background. */
export function TerminalView({ projectId, fontSize, visible, onStarted, onExit }: Props) {
  const host = useRef<HTMLDivElement>(null);
  const term = useRef<Terminal>(null);
  const fit = useRef<FitAddon>(null);
  const process = useRef<string | null>(null);

  useEffect(() => {
    const terminal = new Terminal({ fontSize, cursorBlink: true, scrollback: 5000, convertEol: false });
    const addon = new FitAddon();
    terminal.loadAddon(addon);
    terminal.open(host.current!);
    term.current = terminal;
    fit.current = addon;
    addon.fit();

    let disposed = false;
    const output = (e: import("@mlstudio/shared-types").TerminalEvent) => {
      if (e.kind === "data") terminal.write(decodeBase64(e.data));
      else if (e.kind === "skipped") terminal.write(`\r\n[output skipped: the terminal fell behind]\r\n`);
      else onExit(e.code);
    };
    ipc
      .openTerminal(projectId, terminal.rows, terminal.cols, output)
      .then((id) => {
        process.current = id;
        if (disposed) void ipc.stopProcess(id).catch(() => {});
        else onStarted(id);
      })
      .catch((e: { message?: string }) => terminal.write(`\r\nCould not start a shell: ${e.message ?? e}\r\n`));

    const typing = terminal.onData((data) => {
      if (process.current) void ipc.terminalInput(process.current, data).catch(() => {});
    });
    const resizing = terminal.onResize(({ rows, cols }) => {
      if (process.current) void ipc.terminalResize(process.current, rows, cols).catch(() => {});
    });
    const observer = new ResizeObserver(() => {
      if (host.current && host.current.offsetParent !== null) addon.fit();
    });
    observer.observe(host.current!);
    return () => {
      disposed = true;
      typing.dispose();
      resizing.dispose();
      observer.disconnect();
      terminal.dispose();
      // A shell exists for its tab: closing the tab ends it. Long jobs are not shells.
      if (process.current) void ipc.stopProcess(process.current).catch(() => {});
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [projectId]);

  useEffect(() => {
    if (term.current) term.current.options.fontSize = fontSize;
    if (visible) fit.current?.fit();
  }, [fontSize, visible]);

  return <div ref={host} className="h-full w-full" style={{ display: visible ? "block" : "none", padding: 4 }} />;
}
