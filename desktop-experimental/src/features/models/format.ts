export function formatSize(bytes: number): string {
  if (bytes < 1024) return `${bytes} B`;
  const units = ["KiB", "MiB", "GiB"];
  let value = bytes / 1024;
  let i = 0;
  while (value >= 1024 && i < units.length - 1) {
    value /= 1024;
    i++;
  }
  return `${value.toFixed(value < 10 ? 1 : 0)} ${units[i]}`;
}

/** 1234 -> "1,234"; 1_200_000 -> "1.2 M"; 3_400_000_000 -> "3.4 B". */
export function formatCount(n: number): string {
  if (n >= 1e9) return `${(n / 1e9).toFixed(n >= 1e10 ? 0 : 1)} B`;
  if (n >= 1e6) return `${(n / 1e6).toFixed(n >= 1e7 ? 0 : 1)} M`;
  return n.toLocaleString("en-US");
}

/** A shape as `[1, 3, "N", ?]`: a name is a dynamic size, null an unknown one. */
export function shapeText(shape: Array<number | string | null>): string {
  return `[${shape.map((d) => (d === null ? "?" : typeof d === "string" ? d : String(d))).join(", ")}]`;
}

/** A warning that says loading the file could run code: shown as a danger, not as a note. */
export const isDangerWarning = (warning: string) => /would run code|asks Python to run code/i.test(warning);
