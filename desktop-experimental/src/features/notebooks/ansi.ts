// The colours a terminal-style traceback or progress output uses, as segments to draw (never as HTML).

export type Segment = { text: string; color?: string; background?: string; bold?: boolean; underline?: boolean };

const COLORS = ["#000000", "#cd3131", "#0dbc79", "#e5e510", "#2472c8", "#bc3fbc", "#11a8cd", "#e5e5e5"];
const BRIGHT = ["#666666", "#f14c4c", "#23d18b", "#f5f543", "#3b8eea", "#d670d6", "#29b8db", "#ffffff"];

// eslint-disable-next-line no-control-regex
const ESCAPE = /\u001b\[([0-9;]*)m/g;
// eslint-disable-next-line no-control-regex
const OTHER = /\u001b\[[0-9;?]*[A-Za-ln-z]|\u001b\][^\u0007]*\u0007/g;

export function parseAnsi(input: string): Segment[] {
  const text = input.replace(OTHER, "");
  const segments: Segment[] = [];
  let style: Omit<Segment, "text"> = {};
  let last = 0;
  const push = (end: number) => {
    if (end > last) segments.push({ text: text.slice(last, end), ...style });
  };
  for (const m of text.matchAll(ESCAPE)) {
    push(m.index!);
    last = m.index! + m[0].length;
    const codes = m[1] === "" ? [0] : m[1]!.split(";").map(Number);
    for (let i = 0; i < codes.length; i++) {
      const c = codes[i]!;
      if (c === 0) style = {};
      else if (c === 1) style = { ...style, bold: true };
      else if (c === 4) style = { ...style, underline: true };
      else if (c === 22) style = { ...style, bold: false };
      else if (c === 24) style = { ...style, underline: false };
      else if (c >= 30 && c <= 37) style = { ...style, color: COLORS[c - 30] };
      else if (c >= 90 && c <= 97) style = { ...style, color: BRIGHT[c - 90] };
      else if (c >= 40 && c <= 47) style = { ...style, background: COLORS[c - 40] };
      else if (c >= 100 && c <= 107) style = { ...style, background: BRIGHT[c - 100] };
      else if (c === 39) style = { ...style, color: undefined };
      else if (c === 49) style = { ...style, background: undefined };
      else if ((c === 38 || c === 48) && codes[i + 1] === 5) {
        const color = palette(codes[i + 2] ?? 0);
        style = c === 38 ? { ...style, color } : { ...style, background: color };
        i += 2;
      } else if ((c === 38 || c === 48) && codes[i + 1] === 2) {
        const color = `rgb(${codes[i + 2] ?? 0},${codes[i + 3] ?? 0},${codes[i + 4] ?? 0})`;
        style = c === 38 ? { ...style, color } : { ...style, background: color };
        i += 4;
      }
    }
  }
  push(text.length);
  return segments;
}

function palette(n: number): string {
  if (n < 8) return COLORS[n]!;
  if (n < 16) return BRIGHT[n - 8]!;
  if (n < 232) {
    const k = n - 16;
    const level = (v: number) => (v === 0 ? 0 : 55 + v * 40);
    return `rgb(${level(Math.floor(k / 36))},${level(Math.floor(k / 6) % 6)},${level(k % 6)})`;
  }
  const g = 8 + (n - 232) * 10;
  return `rgb(${g},${g},${g})`;
}

/** The text without any colour codes (for copying, or for a cell's accessible name). */
export const stripAnsi = (s: string) => parseAnsi(s).map((x) => x.text).join("");
