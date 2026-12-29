/** The last lines of what a change reported, kept short. */
export function appendLog(lines: string[], line: string, max = 200): string[] {
  const next = [...lines, line];
  return next.length > max ? next.slice(next.length - max) : next;
}

/** "name" or "name>=1": what may be added. Mirrors the host's check, so a typo is caught before it is sent. */
const REQUIREMENT =
  /^[A-Za-z0-9](?:[A-Za-z0-9._-]*[A-Za-z0-9])?(?:\[[A-Za-z0-9._, -]+\])?\s*(?:(?:===|==|~=|!=|<=|>=|<|>)\s*[A-Za-z0-9][A-Za-z0-9.*+!_-]*(?:\s*,\s*(?:===|==|~=|!=|<=|>=|<|>)\s*[A-Za-z0-9][A-Za-z0-9.*+!_-]*)*)?$/;

export function isRequirement(text: string): boolean {
  const t = text.trim();
  return t.length > 0 && t.length <= 200 && REQUIREMENT.test(t);
}

export const OPTIONAL_EXTRAS = ["torch", "torchvision", "scikit-learn", "scipy", "seaborn", "opencv-python-headless", "onnx"];
