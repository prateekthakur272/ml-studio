export type LineChanges = {
  /** 1-based line numbers of the new text. */
  added: number[];
  modified: number[];
  /** Lines were removed just before this line (1-based; last line + 1 when removed at the end). */
  deleted: number[];
};

const MAX_MIDDLE = 3000;

/**
 * Which lines differ between the committed text and the editor's: for the change bars in the margin.
 * Common start and end are skipped first, so the usual small edit costs almost nothing; a middle too large
 * to compare line by line is shown as one modified block.
 */
export function diffLines(oldText: string, newText: string): LineChanges {
  const a = oldText === "" ? [] : oldText.split("\n");
  const b = newText === "" ? [] : newText.split("\n");
  let start = 0;
  while (start < a.length && start < b.length && a[start] === b[start]) start++;
  let endA = a.length;
  let endB = b.length;
  while (endA > start && endB > start && a[endA - 1] === b[endB - 1]) {
    endA--;
    endB--;
  }
  const out: LineChanges = { added: [], modified: [], deleted: [] };
  const oldMid = a.slice(start, endA);
  const newMid = b.slice(start, endB);
  if (oldMid.length === 0 && newMid.length === 0) return out;

  // Hunks as (oldCount, newCount, newStartIndex), found with a longest-common-subsequence table.
  const hunks: [number, number, number][] = [];
  if (oldMid.length > MAX_MIDDLE || newMid.length > MAX_MIDDLE) {
    hunks.push([oldMid.length, newMid.length, 0]);
  } else {
    const n = oldMid.length;
    const m = newMid.length;
    const table = Array.from({ length: n + 1 }, () => new Uint16Array(m + 1));
    for (let i = n - 1; i >= 0; i--)
      for (let j = m - 1; j >= 0; j--)
        table[i]![j] = oldMid[i] === newMid[j] ? table[i + 1]![j + 1]! + 1 : Math.max(table[i + 1]![j]!, table[i]![j + 1]!);
    let i = 0;
    let j = 0;
    let removed = 0;
    let inserted = 0;
    let hunkStart = 0;
    const flush = () => {
      if (removed || inserted) hunks.push([removed, inserted, hunkStart]);
      removed = inserted = 0;
    };
    while (i < n || j < m) {
      if (i < n && j < m && oldMid[i] === newMid[j]) {
        flush();
        i++;
        j++;
      } else {
        if (!removed && !inserted) hunkStart = j;
        if (j < m && (i >= n || table[i]![j + 1]! >= table[i + 1]![j]!)) {
          inserted++;
          j++;
        } else {
          removed++;
          i++;
        }
      }
    }
    flush();
  }
  for (const [removed, inserted, at] of hunks) {
    const first = start + at + 1; // 1-based line of the hunk in the new text
    const both = Math.min(removed, inserted);
    for (let k = 0; k < both; k++) out.modified.push(first + k);
    for (let k = both; k < inserted; k++) out.added.push(first + k);
    if (removed > inserted) out.deleted.push(first + inserted);
  }
  return out;
}
