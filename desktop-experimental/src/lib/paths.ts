// Project-relative paths use "/" on every system (the host guarantees it).

export const joinPath = (dir: string, name: string) => (dir ? `${dir}/${name}` : name);

export const baseName = (path: string) => path.slice(path.lastIndexOf("/") + 1);

export const parentOf = (path: string) => (path.includes("/") ? path.slice(0, path.lastIndexOf("/")) : "");

/** Every folder above a path, outermost first: "a/b/c.py" gives ["", "a", "a/b"]. */
export function ancestorsOf(path: string): string[] {
  const parts = path.split("/").slice(0, -1);
  return ["", ...parts.map((_, i) => parts.slice(0, i + 1).join("/"))];
}

const LANGUAGES: Record<string, string> = {
  py: "python", pyi: "python", ipynb: "json", json: "json", jsonc: "json", md: "markdown", markdown: "markdown",
  yaml: "yaml", yml: "yaml", toml: "ini", ini: "ini", cfg: "ini", txt: "plaintext", sh: "shell", bash: "shell", zsh: "shell",
  js: "javascript", mjs: "javascript", ts: "typescript", tsx: "typescript", jsx: "javascript", html: "html", css: "css",
  rs: "rust", go: "go", c: "c", h: "c", cpp: "cpp", hpp: "cpp", java: "java", sql: "sql", xml: "xml", csv: "plaintext",
  proto: "protobuf", dockerfile: "dockerfile",
};

export function languageOf(path: string): string {
  const name = baseName(path).toLowerCase();
  if (name === "dockerfile") return "dockerfile";
  if (name === "makefile") return "plaintext";
  const dot = name.lastIndexOf(".");
  return dot > 0 || (dot === 0 && name.length > 1) ? (LANGUAGES[name.slice(dot + 1)] ?? "plaintext") : "plaintext";
}

/** A name for a new file or folder: one segment, nothing that could climb or hide a separator. */
export function validName(name: string): string | null {
  const n = name.trim();
  if (!n) return "Type a name.";
  if (n === "." || n === "..") return "That is not a valid name.";
  if (/[\\/\0]/.test(n)) return "A name cannot contain / or \\.";
  if (n.length > 200) return "That name is too long.";
  return null;
}
