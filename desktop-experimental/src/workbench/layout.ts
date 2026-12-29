// The workbench's own saved state. The backend stores it as opaque JSON, so
// reading must tolerate missing, old or broken data.
export type Layout = {
  showLeft: boolean;
  showBottom: boolean;
  leftSize: number; // percent of the width
  bottomSize: number; // percent of the height
};

export const defaultLayout: Layout = { showLeft: true, showBottom: true, leftSize: 20, bottomSize: 28 };

const clamp = (n: unknown, min: number, max: number, fallback: number) =>
  typeof n === "number" && Number.isFinite(n) ? Math.min(max, Math.max(min, n)) : fallback;

export function parseLayout(json: string | null): Layout {
  if (!json) return defaultLayout;
  try {
    const raw = JSON.parse(json) as Record<string, unknown>;
    return {
      showLeft: typeof raw.showLeft === "boolean" ? raw.showLeft : defaultLayout.showLeft,
      showBottom: typeof raw.showBottom === "boolean" ? raw.showBottom : defaultLayout.showBottom,
      leftSize: clamp(raw.leftSize, 10, 50, defaultLayout.leftSize),
      bottomSize: clamp(raw.bottomSize, 10, 70, defaultLayout.bottomSize),
    };
  } catch {
    return defaultLayout;
  }
}
