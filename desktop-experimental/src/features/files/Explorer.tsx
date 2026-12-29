import type { Change, Entry } from "@mlstudio/shared-types";
import { useEffect, useState } from "react";
import { ConfirmDialog, PromptDialog } from "../../components/Dialogs";
import { ipc, toAppError } from "../../ipc";
import { baseName, joinPath, parentOf, validName } from "../../lib/paths";
import { changeLetter } from "../git/useGit";
import { isBinaryTable, isTableFile } from "../tables/format";
import type { Tree } from "./tree";

type Props = {
  projectId: string;
  tree: Tree;
  activePath: string | null;
  byPath: Map<string, Change>;
  dirty: Set<string>;
  onOpen: (path: string) => void;
  /** Show a tabular file (CSV, Parquet...) in the data viewer instead of the text editor. */
  onOpenTable: (path: string) => void;
  /** A .ipynb file opens as a notebook. */
  onOpenNotebook: (path: string) => void;
  onRenamed: (from: string, to: string) => void;
  onRemoved: (path: string) => void;
};

type Pending =
  | { kind: "new"; dir: string; directory: boolean }
  | { kind: "rename"; entry: Entry }
  | { kind: "delete"; entry: Entry };

const COLOR: Record<Change, string> = {
  modified: "#c69026", added: "#2e9e57", deleted: "#c0352b", renamed: "#2e9e57", untracked: "#2e9e57", conflicted: "#c0352b", other: "var(--muted)",
};

export function Explorer({ projectId, tree, activePath, byPath, dirty, onOpen, onOpenTable, onOpenNotebook, onRenamed, onRemoved }: Props) {
  const children = tree((s) => s.children);
  const expanded = tree((s) => s.expanded);
  const error = tree((s) => s.error);
  const [pending, setPending] = useState<Pending | null>(null);
  const [failure, setFailure] = useState<string | null>(null);
  const [menu, setMenu] = useState<{ x: number; y: number; entry: Entry | null } | null>(null);

  useEffect(() => {
    if (!children[""]) void tree.getState().load("");
  }, [tree, children]);

  useEffect(() => {
    if (activePath) void tree.getState().reveal(activePath);
  }, [tree, activePath]);

  useEffect(() => {
    if (!menu) return;
    const close = () => setMenu(null);
    window.addEventListener("click", close);
    window.addEventListener("keydown", close);
    return () => {
      window.removeEventListener("click", close);
      window.removeEventListener("keydown", close);
    };
  }, [menu]);

  const attempt = async (work: () => Promise<void>) => {
    setFailure(null);
    try {
      await work();
    } catch (e) {
      setFailure(toAppError(e).message);
    }
  };

  const openFile = (path: string) => (path.endsWith(".ipynb") ? onOpenNotebook(path) : isBinaryTable(path) ? onOpenTable(path) : onOpen(path));

  const folderOf = (entry: Entry | null) => (entry === null ? "" : entry.kind === "dir" ? entry.path : parentOf(entry.path));

  const row = (entry: Entry, depth: number) => {
    const isDir = entry.kind === "dir";
    const open = !!expanded[entry.path];
    const change = byPath.get(entry.path);
    return (
      <li key={entry.path}>
        <div
          role="treeitem"
          aria-expanded={isDir ? open : undefined}
          aria-selected={entry.path === activePath}
          tabIndex={0}
          className="flex cursor-pointer items-center gap-1 pr-2 hover:bg-black/5"
          style={{ paddingLeft: 8 + depth * 14, background: entry.path === activePath ? "color-mix(in srgb, var(--accent) 18%, transparent)" : undefined }}
          onClick={() => (isDir ? void tree.getState().toggle(entry.path) : openFile(entry.path))}
          onKeyDown={(e) => {
            if (e.key === "Enter") isDir ? void tree.getState().toggle(entry.path) : openFile(entry.path);
            if (e.key === "F2") setPending({ kind: "rename", entry });
            if (e.key === "Delete") setPending({ kind: "delete", entry });
          }}
          onContextMenu={(e) => {
            e.preventDefault();
            // The menu for this item, not the one for the empty area behind it.
            e.stopPropagation();
            setMenu({ x: e.clientX, y: e.clientY, entry });
          }}
        >
          <span className="muted w-3 text-xs">{isDir ? (open ? "▾" : "▸") : ""}</span>
          <span className="truncate" style={{ color: change ? COLOR[change] : isDir && dirty.has(entry.path) ? COLOR.modified : undefined }}>{entry.name}</span>
          {change && <span className="ml-auto text-xs" style={{ color: COLOR[change] }} title={change}>{changeLetter(change)}</span>}
        </div>
        {isDir && open && (
          <ul role="group">{(children[entry.path] ?? []).map((c) => row(c, depth + 1))}</ul>
        )}
      </li>
    );
  };

  return (
    <div className="flex h-full flex-col" onContextMenu={(e) => { e.preventDefault(); setMenu({ x: e.clientX, y: e.clientY, entry: null }); }}>
      <div className="flex items-center justify-between border-b px-2 py-1" style={{ borderColor: "var(--line)" }}>
        <span className="font-medium">Files</span>
        <span className="flex gap-1">
          <button className="btn" aria-label="New file" title="New file" onClick={() => setPending({ kind: "new", dir: folderOf(null), directory: false })}>+ File</button>
          <button className="btn" aria-label="New folder" title="New folder" onClick={() => setPending({ kind: "new", dir: folderOf(null), directory: true })}>+ Folder</button>
        </span>
      </div>
      {(failure || error) && <div role="alert" className="px-2 py-1 text-xs" style={{ color: "var(--danger)" }}>{failure ?? error}</div>}
      <ul role="tree" aria-label="Project files" className="min-h-0 flex-1 overflow-auto py-1">
        {(children[""] ?? []).map((e) => row(e, 0))}
        {children[""]?.length === 0 && <li className="muted px-3 py-2">This project folder is empty.</li>}
      </ul>

      {menu && (
        <ul role="menu" className="fixed z-50 min-w-40 rounded border py-1 shadow" style={{ left: menu.x, top: menu.y, background: "var(--bg)", borderColor: "var(--line)" }}>
          <li><button role="menuitem" className="w-full px-3 py-1 text-left hover:bg-black/5" onClick={() => setPending({ kind: "new", dir: folderOf(menu.entry), directory: false })}>New file…</button></li>
          <li><button role="menuitem" className="w-full px-3 py-1 text-left hover:bg-black/5" onClick={() => setPending({ kind: "new", dir: folderOf(menu.entry), directory: true })}>New folder…</button></li>
          {menu.entry && menu.entry.kind !== "dir" && isTableFile(menu.entry.path) && (
            <li><button role="menuitem" className="w-full px-3 py-1 text-left hover:bg-black/5" onClick={() => onOpenTable(menu.entry!.path)}>Open as table</button></li>
          )}
          {menu.entry && (
            <>
              <li><button role="menuitem" className="w-full px-3 py-1 text-left hover:bg-black/5" onClick={() => setPending({ kind: "rename", entry: menu.entry! })}>Rename…</button></li>
              <li><button role="menuitem" className="w-full px-3 py-1 text-left hover:bg-black/5" style={{ color: "var(--danger)" }} onClick={() => setPending({ kind: "delete", entry: menu.entry! })}>Delete…</button></li>
            </>
          )}
        </ul>
      )}

      {pending?.kind === "new" && (
        <PromptDialog
          title={pending.directory ? "New folder" : "New file"}
          label={`Name (in ${pending.dir || "the project folder"})`}
          action="Create"
          validate={validName}
          onCancel={() => setPending(null)}
          onSubmit={(name) => {
            const target = joinPath(pending.dir, name);
            setPending(null);
            void attempt(async () => {
              await ipc.createEntry(projectId, target, pending.directory);
              await tree.getState().load(pending.dir);
              if (pending.dir) await tree.getState().reveal(target);
              if (!pending.directory) openFile(target);
            });
          }}
        />
      )}
      {pending?.kind === "rename" && (
        <PromptDialog
          title="Rename"
          label="New name"
          initial={pending.entry.name}
          action="Rename"
          validate={validName}
          onCancel={() => setPending(null)}
          onSubmit={(name) => {
            const from = pending.entry.path;
            const to = joinPath(parentOf(from), name);
            setPending(null);
            if (to === from) return;
            void attempt(async () => {
              await ipc.renameEntry(projectId, from, to);
              onRenamed(from, to);
              await tree.getState().load(parentOf(from));
            });
          }}
        />
      )}
      {pending?.kind === "delete" && (
        <ConfirmDialog
          title="Delete"
          danger
          message={`Delete “${baseName(pending.entry.path)}”${pending.entry.kind === "dir" ? " and everything in it" : ""}? This cannot be undone.`}
          action="Delete"
          onCancel={() => setPending(null)}
          onConfirm={() => {
            const path = pending.entry.path;
            setPending(null);
            void attempt(async () => {
              await ipc.deleteEntry(projectId, path);
              onRemoved(path);
              await tree.getState().load(parentOf(path));
            });
          }}
        />
      )}
    </div>
  );
}
