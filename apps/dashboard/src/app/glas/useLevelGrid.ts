/**
 * [fork] The cards of a page in columns that end on one line (lib/levelGrid.ts; Jannick, 30.12.2026). The hook measures the
 * cards, decides which column each stands in and places the cells; the order in the document stays the page's. What a card
 * can give is marked in its own markup, on one element:
 *
 *   data-level="rows" data-level-least="3"   a list of as many rows as fit (its children), each up to 14 px higher
 *       data-level-rest="50"                 a line this high right after it says how many are left (components/glas/LevelRest)
 *   data-level="spread"                      rows up to 14 px higher (or `data-level-more`), none left out
 *   data-level="area" data-level-more="40" data-level-less="60"   a chart or a picture, so much higher or lower
 *
 * A row with `data-level-keep` always stays, at its own height. The hook writes `--g-give` there (px per row, or for the area) and, for a list, `data-g-rows`; styles/glas/level.css turns
 * them into height; `data-g-full` marks a card with a row of its own. No card gets a fixed height, so its cell still tells the ResizeObserver when its content changes.
 * Below `from` (window), in one column and in edit mode the grid is a plain one again.
 */
import { useLayoutEffect, useRef, type RefObject } from 'react';
import { LEVEL_GAP, levelColumns, levelPair, levelPlace, levelShape, levelUnits } from '../../lib/levelGrid';
import type { HeightRange, LevelResult } from '../../lib/levelGrid';

/** How much higher a row may be: more and the list looks stretched. */
const SPREAD = 14;
/** Narrower, the energy figures and the security rows no longer fit on their line. */
const NARROWEST = 290;
/** While a page loads its cards still grow: only after this many ms they keep their columns, else what came first would
 *  decide where they stand and the order would be another one each time. */
const LOADING = 2000;
/** The fewest rows of a list where a page has too few cards to end on a line otherwise. */
const FEWEST = 2;

export interface LevelGridOptions {
  /** Columns a card takes of `columns` (4: a full row). */
  span?: (id: string, columns: number) => number;
  /** Short cards that stand side by side in one column where the page is wide enough for four. */
  half?: (id: string) => boolean;
  /** The wide cards of a block stand under the narrow ones. */
  wideBelow?: boolean;
  /** At most so many columns. */
  most?: number;
  /** The narrowest column where there are more than two. */
  narrowest?: number;
  /** From this window width on the page has two columns. */
  from?: number;
  /** A page that can have few cards (app `OverviewGrid.sparse`): do they not end on a line, its lists show two rows at
   *  least, and does that not do either, the first of these that helps takes a row for itself. */
  sparse?: readonly string[];
}

/** How a page with few cards ends on a line: lists down to `FEWEST` rows, one card with a row for itself. */
interface Sparse {
  few: boolean;
  alone: string | null;
}
const USUAL: Sparse = { few: false, alone: null };

interface Measured {
  /** Its height without what it was given. */
  own: number;
  heights: HeightRange[];
  /** Rows a list shows at each of `heights`; empty without a list. */
  rows: number[];
  /** how many of `heights` come before the fewest rows the list usually shows */
  under: number;
}

const marked = (cell: HTMLElement) => cell.querySelector<HTMLElement>('[data-level]');
const rowsOf = (mark: HTMLElement) => Array.from(mark.children).filter((row) => !row.hasAttribute('data-level-keep'));
const px = (value: string) => parseFloat(value) || 0;
const idOf = (cell: HTMLElement) => cell.dataset.section ?? '';

/** What a card of this height can be, from its own height, its mark and its rows' own heights. */
export function levelHeights(own: number, kind: string | undefined, rows: readonly number[], least: number, less = 0, more = 0, rest = 0): Omit<Measured, 'own' | 'under'> {
  if (kind === 'area') return { heights: [[own - less, own + more]], rows: [] };
  if (kind === 'spread') return { heights: [[own, own + (more || SPREAD) * rows.length]], rows: [] };
  if (kind !== 'rows' || rows.length === 0) return { heights: [[own, own]], rows: [] };
  const few = Math.min(Math.max(1, least), rows.length);
  const heights: HeightRange[] = [], counts: number[] = [];
  let low = own - rows.slice(few).reduce((a, b) => a + b, 0);
  for (let n = few; n <= rows.length; n++) {
    if (n > few) low += rows[n - 1]!;
    // the line for the rest never stands for a single row
    if (rest && n === rows.length - 1) continue;
    const from = n < rows.length ? low + rest : low;
    heights.push([from, from + SPREAD * n]);
    counts.push(n);
  }
  return { heights, rows: counts };
}

class LevelLayout {
  private readonly ro = new ResizeObserver((entries) => this.changed(entries));
  private readonly mo = new MutationObserver((records) => {
    // a list that is opened by its last line
    for (const { type, target } of records) if (type === 'attributes') this.known.delete((target as HTMLElement).closest<HTMLElement>('.overview-grid__cell')!);
    this.watch();
    this.layout();
  });
  /** per card and width */
  private readonly known = new WeakMap<HTMLElement, Map<number, Measured>>();
  private readonly rowHeights = new WeakMap<Element, { width: number; height: number }>();
  private before: { columns: number; at: Map<string, number>; sparse: Sparse } | null = null;
  private readonly since = performance.now();
  private frame = 0;
  private width = -1;

  constructor(
    private readonly grid: HTMLElement,
    private readonly wide: MediaQueryList,
    private readonly options: () => LevelGridOptions,
  ) {
    this.wide.addEventListener('change', this.again);
    this.watch();
    this.layout();
  }

  private readonly again = () => {
    this.watch();
    this.layout();
  };

  private cells(): HTMLElement[] {
    return Array.from(this.grid.children) as HTMLElement[];
  }

  private watch(): void {
    this.ro.disconnect();
    this.mo.disconnect();
    this.ro.observe(this.grid);
    this.mo.observe(this.grid, { childList: true });
    for (const cell of this.cells()) {
      this.ro.observe(cell);
      const list = marked(cell);
      if (list && list.dataset.level !== 'area') this.mo.observe(list, { childList: true, attributes: true, attributeFilter: ['data-level-least'] });
    }
  }

  /** Called before the paint, so there is no frame where a grown card covers the next one. */
  private changed(entries: ResizeObserverEntry[]): void {
    const shown = new Map(this.cells().map((cell) => [cell, getComputedStyle(cell).height]));
    this.grid.style.overflow = 'clip'; // as in `layout`
    this.unpin();
    for (const { target } of entries) if (target !== this.grid) this.remeasure(target as HTMLElement);
    this.layout(shown, entries.some(({ target }) => target === this.grid));
  }

  // ---- measuring ----

  private rows(mark: HTMLElement, width: number): number[] {
    const give = px(mark.style.getPropertyValue('--g-give'));
    return rowsOf(mark).map((row) => {
      const now = (row as HTMLElement).offsetHeight;
      const kept = this.rowHeights.get(row);
      const same = kept?.width === width ? kept : null;
      if (now === 0) return same?.height ?? 0;
      const height = now - give;
      if (same && Math.abs(same.height - height) < 1.5) return same.height;
      this.rowHeights.set(row, { width, height });
      return height;
    });
  }

  /** The card at the width it has now. `last`: what it was, kept where only the rounding differs. */
  private read(cell: HTMLElement, width: number, last?: Measured): Measured {
    const mark = marked(cell), kind = mark?.dataset.level;
    if (mark && kind !== 'area' && rowsOf(mark).some((row) => this.rowHeights.get(row)?.width !== width)) {
      // rows that were never measured at this width: all of them once, and without what they were given. Heights come in whole
      // px, so with a part of one each of twenty rows would be a little off, and the columns some px apart (a scroll bar that goes)
      delete mark.dataset.gRows;
      mark.style.removeProperty('--g-give');
    }
    const rows = mark && kind !== 'area' ? this.rows(mark, width) : [];
    const shown = mark?.dataset.gRows ? Number(mark.dataset.gRows) : rows.length;
    const give = mark ? px(mark.style.getPropertyValue('--g-give')) : 0;
    let own = cell.scrollHeight - give * (kind === 'area' ? 1 : Math.min(shown, rows.length));
    own += rows.slice(shown).reduce((a, b) => a + b, 0);
    const rest = px(mark?.dataset.levelRest ?? '');
    if (mark?.dataset.gRows) own -= rest;
    if (last && Math.abs(last.own - own) < 1.5) own = last.own;
    const number = (name: string) => px(mark?.getAttribute(name) ?? '');
    const least = number('data-level-least');
    const can = levelHeights(own, kind, rows, this.options().sparse ? Math.min(least, FEWEST) : least, number('data-level-less'), number('data-level-more'), rest);
    return { own, ...can, under: can.rows.filter((n) => n < Math.min(least, rows.length)).length };
  }

  private remeasure(cell: HTMLElement): void {
    const all = this.known.get(cell);
    const width = cell.offsetWidth;
    const last = all?.get(width);
    if (!all || cell.offsetHeight === 0) return;
    const now = this.read(cell, width, last);
    if (!last || last.own !== now.own || last.heights.length !== now.heights.length) all.clear();
    all.set(width, now);
  }

  private size(cell: HTMLElement, width: string, full: boolean): void {
    if (cell.style.width !== width) cell.style.width = width;
    // a card can look different with the row for itself (the camera with its events beside it)
    if (cell.hasAttribute('data-g-full') !== full) cell.toggleAttribute('data-g-full', full);
  }

  private measure(cell: HTMLElement): Measured {
    const wide = cell.offsetWidth;
    let all = this.known.get(cell);
    if (!all) this.known.set(cell, (all = new Map()));
    let own = all.get(wide);
    if (!own) all.set(wide, (own = this.read(cell, wide)));
    return own;
  }

  // ---- placing ----

  private solve(cells: HTMLElement[], columns: number, total: number, sparse: Sparse = USUAL, apart: ReadonlySet<number> = new Set()): Solved {
    const { span = () => 1, half, wideBelow } = this.options();
    const ids = cells.map(idOf);
    const halves = half && levelColumns(total, NARROWEST) === 4 ? ids.map((id) => half(id) && id !== sparse.alone) : ids.map(() => false);
    const units = levelUnits(halves, apart);
    const spans = units.map((u) => (ids[u[0]!] === sparse.alone ? columns : Math.max(1, span(ids[u[0]!]!, columns))));
    const shape = levelShape(spans, columns);
    const measured: Measured[] = [];
    const heights: HeightRange[][] = [];
    // all widths first, then all heights: one layout instead of one per card
    for (const [k, unit] of units.entries()) {
      const { span: wide, columns: of } = shape[k]!;
      for (const i of unit) this.size(cells[i]!, cellWidth(wide, of, unit.length), wide === of);
    }
    for (const [k, unit] of units.entries()) {
      const { span: wide, columns: of } = shape[k]!;
      const each = unit.map((i) => (measured[i] = this.measure(cells[i]!)));
      const ranges = each.map((m): HeightRange[] => (wide === of ? [[m.own, m.own]] : sparse.few ? m.heights : m.heights.slice(m.under)));
      const both = ranges.length === 1 ? ranges[0]! : levelPair(ranges[0]!, ranges[1]!);
      if (!both) return this.solve(cells, columns, total, sparse, new Set([...apart, unit[0]!]));
      heights.push(both);
    }
    const settled = performance.now() - this.since > LOADING;
    const kept = settled && this.before?.columns === columns && this.before.at.size === units.length ? units.map((u) => this.before!.at.get(ids[u[0]!]!) ?? -1) : null;
    const at = levelPlace(units.map((_, k) => ({ span: spans[k]!, heights: heights[k]! })), columns, kept, wideBelow);
    return { units, spans, measured, at, columns, sparse };
  }

  /** `shown`: the cells' heights as they are on screen, inside a ResizeObserver callback. `free`: the number of columns may
   *  change; there only when the grid itself has another width, for a cell's new width would be a "ResizeObserver loop". */
  layout(shown?: ReadonlyMap<HTMLElement, string>, free = true): void {
    // While all rows of a list are shown to be measured the page would be longer, and where scroll bars take room one could
    // come for just that long: the cards would be measured narrower than they are. So nothing looks out of the grid meanwhile.
    this.grid.style.overflow = 'clip';
    this.arrange(shown, free);
    this.grid.style.overflow = '';
  }

  private arrange(shown: ReadonlyMap<HTMLElement, string> | undefined, free: boolean): void {
    const { grid } = this;
    this.unpin();
    const { most = 4, narrowest = NARROWEST, sparse } = this.options();
    const total = grid.clientWidth;
    if (!this.wide.matches || total < 480) return this.clear();
    const cells = this.cells().filter((c) => c.getClientRects().length > 0);
    if (!cells.length) return this.clear();
    if (total !== this.width) this.width = total;
    const fit = Math.min(most, Math.max(2, levelColumns(total, narrowest)));
    const columns = free || !this.before ? fit : Math.min(fit, this.before.columns);
    // the cells no longer hold it open: the page stays as long as it was, and where it was scrolled to
    if (!grid.hasAttribute('data-g-level')) grid.style.height = `${grid.offsetHeight}px`;
    grid.setAttribute('data-g-level', '');

    const fixed = !free && !!this.before;
    let best = this.solve(cells, columns, total, fixed ? this.before!.sparse : USUAL);
    // do they not end on a line with as many columns as fit, fewer, as long as no card becomes a full row by it
    for (let n = columns - 1; n > 1 && best.at.open > 8 && !fixed && !best.spans.includes(n); n--) {
      const fewer = this.solve(cells, n, total);
      if (fewer.at.open < best.at.open - 8) best = fewer;
    }
    for (const alone of sparse && !fixed ? [null, ...sparse] : []) {
      if (best.at.rest <= 1) break;
      if (alone && !cells.some((c) => idOf(c) === alone)) continue;
      const other = this.solve(cells, columns, total, { few: true, alone });
      if (other.at.rest < best.at.rest - 1) best = other;
    }
    this.before = { columns: best.columns, sparse: best.sparse, at: new Map(best.units.map((u, k) => [idOf(cells[u[0]!]!), best.at.slots[k]!.column])) };

    for (const [k, unit] of best.units.entries()) {
      const slot = best.at.slots[k]!;
      const full = slot.span === slot.columns;
      for (const [part, i] of unit.entries()) {
        const cell = cells[i]!, own = best.measured[i]!, { style } = cell;
        const left = cellLeft(slot.column, slot.columns, part, unit.length, slot.span);
        const width = cellWidth(slot.span, slot.columns, unit.length);
        if (style.left !== left) style.left = left;
        this.size(cell, width, full);
        const top = `${Math.round(slot.y * 100) / 100}px`;
        if (style.top !== top) style.top = top;
        this.give(cell, own, full ? own.own : slot.height);
      }
    }
    const height = `${Math.ceil(best.at.height)}px`;
    if (!shown) {
      if (grid.style.height !== height) grid.style.height = height;
      return;
    }
    // Inside a ResizeObserver callback nothing that is observed may change its size (the cells here, GlasRuntime's
    // .app-content above): that would end in a "ResizeObserver loop" error. What is seen is already right (level.css: a card does not fill a pinned
    // cell); the boxes follow in the next frame.
    let moved = grid.style.height !== height;
    for (const cell of cells) {
      const before = shown.get(cell);
      if (!before || getComputedStyle(cell).height === before) continue;
      // Chromium counts in 1/64 px and rounds down: written as read, the cell would lose one each time
      cell.style.height = `${px(before) + 0.005}px`;
      cell.toggleAttribute('data-g-pinned', true);
      moved = true;
    }
    // with this number of columns they do not end on a line, or more fit: the next frame looks at all of them
    const again = !free && (best.at.open > 8 || columns < fit || (!!sparse && (best.sparse.few || best.at.rest > 1)));
    if (!moved && !again) return;
    this.frame = requestAnimationFrame(() => {
      if (again) return this.layout();
      this.unpin();
      grid.style.height = height;
    });
  }

  private give(cell: HTMLElement, own: Measured, height: number): void {
    const mark = marked(cell);
    if (!mark) return;
    const kind = mark.dataset.level;
    let k = 0;
    if (own.rows.length) while (k + 1 < own.rows.length && own.heights[k + 1]![0] <= height + 0.5) k++;
    const rows = own.rows.length ? own.rows[k]! : kind === 'area' ? 1 : rowsOf(mark).length;
    const from = own.rows.length ? own.heights[k]![0] : own.own;
    const give = rows > 0 ? Math.round(((height - from) / rows) * 100) / 100 : 0;
    const text = Math.abs(give) < 0.05 ? '' : `${give}px`;
    if (mark.style.getPropertyValue('--g-give') !== text) mark.style.setProperty('--g-give', text);
    const cut = own.rows.length && rows < rowsOf(mark).length ? String(rows) : undefined;
    if (mark.dataset.gRows !== cut) {
      if (cut) mark.dataset.gRows = cut;
      else delete mark.dataset.gRows;
    }
  }

  /** The cells at their own height again: what is pinned cannot be measured. */
  private unpin(): void {
    if (this.frame) cancelAnimationFrame(this.frame);
    this.frame = 0;
    for (const cell of this.cells()) {
      if (!cell.style.height) continue;
      cell.style.height = '';
      cell.removeAttribute('data-g-pinned');
    }
  }

  private clear(): void {
    if (!this.grid.hasAttribute('data-g-level')) return;
    this.grid.removeAttribute('data-g-level');
    this.grid.style.removeProperty('height');
    for (const cell of this.cells()) {
      for (const name of ['left', 'top', 'width', 'height']) cell.style.removeProperty(name);
      cell.removeAttribute('data-g-full');
      cell.removeAttribute('data-g-pinned');
      const mark = marked(cell);
      mark?.style.removeProperty('--g-give');
      if (mark) delete mark.dataset.gRows;
    }
  }

  stop(): void {
    this.ro.disconnect();
    this.mo.disconnect();
    this.wide.removeEventListener('change', this.again);
    this.clear();
  }
}

type Solved = { units: number[][]; spans: number[]; measured: Measured[]; at: LevelResult; columns: number; sparse: Sparse };

/** In percent of the grid, so a window that is dragged needs no new layout as long as the columns stay. */
function cellWidth(span: number, of: number, parts: number): string {
  const share = span / of / parts;
  // (100% + gap) × span / of − gap, halved with a gap between
  const gap = (LEVEL_GAP * span) / of - LEVEL_GAP;
  const own = parts === 1 ? gap : (gap - LEVEL_GAP) / 2;
  return calc(share, own);
}

function cellLeft(column: number, of: number, part: number, parts: number, span: number): string {
  let share = column / of, gap = (LEVEL_GAP * column) / of;
  if (part > 0) {
    share += span / of / parts;
    gap += ((LEVEL_GAP * span) / of - LEVEL_GAP - LEVEL_GAP) / 2 + LEVEL_GAP;
  }
  return calc(share, gap);
}

const calc = (share: number, plus: number) => `calc(${+(share * 100).toFixed(4)}% + ${+plus.toFixed(3)}px)`;

export function useLevelGrid(root: RefObject<HTMLElement | null>, on: boolean, deps: unknown[], options: LevelGridOptions = {}): void {
  const latest = useRef(options);
  const { from = 632 } = options;
  const running = useRef<LevelLayout | null>(null);
  useLayoutEffect(() => {
    latest.current = options;
  });
  useLayoutEffect(() => {
    const grid = root.current?.querySelector<HTMLElement>('.overview-grid');
    if (!on || !grid) return undefined;
    const layout = new LevelLayout(grid, window.matchMedia(`(min-width: ${from}px)`), () => latest.current);
    running.current = layout;
    return () => {
      running.current = null;
      layout.stop();
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [root, on, from, deps[0]]);
  // what the page hands over changed (a card's span, its order): the same cards keep their places if they can
  useLayoutEffect(() => {
    running.current?.layout();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, deps.slice(1));
}
