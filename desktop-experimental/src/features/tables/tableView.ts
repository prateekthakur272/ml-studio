import type { TableDescription, TableFilter, TablePage, TableProfile, TableQuery, TableSort } from "@mlstudio/shared-types";
import { create, type StoreApi, type UseBoundStore } from "zustand";
import { toAppError } from "../../ipc";

export const BLOCK = 200;

export type TableApi = {
  describe: (path: string) => Promise<TableDescription>;
  page: (path: string, query: TableQuery) => Promise<TablePage>;
  profile: (path: string, columns?: string[]) => Promise<TableProfile>;
};

export type Row = unknown[];

type State = {
  path: string | null;
  description: TableDescription | null;
  error: string | null;
  sort: TableSort | null;
  search: string;
  filters: TableFilter[];
  /** Rows that match the search and filters. */
  total: number;
  /** Rows loaded so far, in blocks of BLOCK rows, by block number. */
  blocks: Record<number, Row[]>;
  loading: boolean;
  profile: TableProfile | null;
  profiling: boolean;
  open: (path: string) => Promise<void>;
  /** Click on a column header: ascending, then descending, then not sorted. */
  cycleSort: (column: string) => void;
  setSearch: (text: string) => void;
  addFilter: (filter: TableFilter) => void;
  removeFilter: (index: number) => void;
  clearFilters: () => void;
  /** Makes sure the rows from `first` to `last` (inclusive) are loaded or on their way. */
  ensureRows: (first: number, last: number) => void;
  loadProfile: () => Promise<void>;
  close: () => void;
};

export type TableView = UseBoundStore<StoreApi<State>>;

export const rowAt = (blocks: Record<number, Row[]>, index: number): Row | undefined => blocks[Math.floor(index / BLOCK)]?.[index % BLOCK];

/** What the viewer is looking at: one table file, queried page by page. Only blocks near the window are held. */
export function createTableView(api: TableApi): TableView {
  // Answers to an older question (another sort, another file) are dropped.
  let generation = 0;
  const requested = new Set<number>();

  const store: TableView = create<State>((set, get) => {
    const query = (offset: number, limit: number): TableQuery => {
      const s = get();
      return { offset, limit, sort: s.sort ?? undefined, search: s.search || undefined, filters: s.filters };
    };

    const loadBlock = async (block: number) => {
      const path = get().path;
      if (!path || requested.has(block)) return;
      requested.add(block);
      const mine = generation;
      try {
        const page = await api.page(path, query(block * BLOCK, BLOCK));
        if (mine !== generation) return;
        set((s) => ({ blocks: { ...s.blocks, [block]: page.rows }, total: page.total, loading: false, error: null }));
      } catch (e) {
        if (mine !== generation) return;
        requested.delete(block);
        set({ error: toAppError(e).message, loading: false });
      }
    };

    /** The question changed: forget what was loaded and ask for the first rows again. */
    const restart = () => {
      generation++;
      requested.clear();
      set({ blocks: {}, loading: true, error: null });
      void loadBlock(0);
    };

    return {
      path: null, description: null, error: null, sort: null, search: "", filters: [], total: 0, blocks: {},
      loading: false, profile: null, profiling: false,

      open: async (path) => {
        generation++;
        requested.clear();
        set({ path, description: null, error: null, sort: null, search: "", filters: [], total: 0, blocks: {}, loading: true, profile: null });
        const mine = generation;
        try {
          const description = await api.describe(path);
          if (mine !== generation) return;
          set({ description, total: description.rowCount });
          await loadBlock(0);
        } catch (e) {
          if (mine !== generation) return;
          set({ error: toAppError(e).message, loading: false });
        }
      },

      cycleSort: (column) => {
        const current = get().sort;
        const next: TableSort | null = current?.column !== column ? { column, descending: false } : !current.descending ? { column, descending: true } : null;
        set({ sort: next });
        restart();
      },
      setSearch: (text) => {
        if (text === get().search) return;
        set({ search: text });
        restart();
      },
      addFilter: (filter) => {
        set((s) => ({ filters: [...s.filters, filter] }));
        restart();
      },
      removeFilter: (index) => {
        set((s) => ({ filters: s.filters.filter((_, i) => i !== index) }));
        restart();
      },
      clearFilters: () => {
        if (get().filters.length === 0 && !get().search) return;
        set({ filters: [], search: "" });
        restart();
      },

      ensureRows: (first, last) => {
        const total = get().total;
        if (!get().path || total === 0) return;
        const from = Math.floor(Math.max(0, first) / BLOCK);
        const to = Math.floor(Math.min(total - 1, last) / BLOCK);
        for (let b = from; b <= to; b++) if (!get().blocks[b]) void loadBlock(b);
      },

      loadProfile: async () => {
        const path = get().path;
        if (!path || get().profiling) return;
        set({ profiling: true });
        const mine = generation;
        try {
          const profile = await api.profile(path);
          if (mine === generation) set({ profile, profiling: false });
        } catch (e) {
          if (mine === generation) set({ error: toAppError(e).message, profiling: false });
        }
      },

      close: () => {
        generation++;
        requested.clear();
        set({ path: null, description: null, blocks: {}, total: 0, profile: null, error: null, loading: false });
      },
    };
  });
  return store;
}
