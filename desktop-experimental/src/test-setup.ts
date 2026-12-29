import "@testing-library/jest-dom/vitest";

// jsdom has no ResizeObserver: a stub that never reports, so components that watch their size still mount.
class StubResizeObserver {
  observe() {}
  unobserve() {}
  disconnect() {}
}
globalThis.ResizeObserver ??= StubResizeObserver as unknown as typeof ResizeObserver;
