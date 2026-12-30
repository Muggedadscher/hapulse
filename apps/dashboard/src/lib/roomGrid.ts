/**
 * [fork] The rule of every room on a wide screen (Jannick, 30.12.2026: "Alles endet auf einer Linie"), as in the app
 * (HAPulseKit `RoomGrid.swift`, tested with the same cases): the sections keep their order, every row of tiles reaches both
 * edges, and what stands side by side ends on one line. Small sections share a row, a high card (heating plan, camera)
 * stands beside the sections that together are as high. Pure: app/glas/useRoomGrid.ts measures and places.
 */

/** Between two tiles, between two sections, between a section's title and its tiles. */
export const ROOM_TILE_GAP = 10, ROOM_GAP = 20, ROOM_HEAD_GAP = 6;
/** The only row of a room: its tiles get no wider, there is nothing they would end beside. */
export const ROOM_WIDEST_ALONE = 420;

/** An ordinary tile; one with buttons (a blind); one with buttons beside its name (a thermostat); a card (heating plan, a
 *  camera); several cameras side by side. */
export type RoomItem = 'tile' | 'wide' | 'stepper' | 'card' | 'broad';

/** Narrower, its name breaks or its buttons no longer fit. */
const NARROWEST: Record<RoomItem, number> = { tile: 200, wide: 270, stepper: 300, card: 370, broad: 620 };
/** Its share of a row. */
const WEIGHT: Record<RoomItem, number> = { tile: 1, wide: 1, stepper: 1, card: 2, broad: 3 };
/** Wider, it looks empty. */
const WIDEST: Record<RoomItem, number> = { tile: 440, wide: 440, stepper: 440, card: 720, broad: 1500 };
/** How much higher than its own height a tile may be. */
const GIVE = 50;

export const isCard = (item: RoomItem) => item === 'card' || item === 'broad';
const give = (item: RoomItem) => (isCard(item) ? 0 : GIVE);

export interface RoomSectionBox {
  /** The height of its title. */
  head: number;
  items: RoomItem[];
}

export interface RoomFrame {
  x: number;
  y: number;
  width: number;
  height: number;
}

export interface RoomGridResult {
  sections: { head: RoomFrame; items: RoomFrame[] }[];
  height: number;
  /** How far apart the ends of two neighbours are, at the worst. */
  open: number;
}

/** One way to lay out something: every height from `low` to `high`. */
interface Way<T> {
  low: number;
  high: number;
  /** Rows that share what is added to `low`. */
  rows: number;
  cost: number;
  open: number;
  build: (height: number) => T[];
}

/** A section, or of one with a card the tiles and the card by themselves. */
interface Part {
  section: number;
  items: number[];
  /** The card beside its section's tiles: it has no title of its own, above it stays free what theirs takes. */
  headless?: boolean;
}

interface Piece {
  part: number;
  head: RoomFrame | null;
  items: RoomFrame[];
}

type Move<T> = (it: T, dx: number, dy: number) => T;
const moveFrame: Move<RoomFrame> = (f, dx, dy) => ({ ...f, x: f.x + dx, y: f.y + dy });
const movePiece: Move<Piece> = (p, dx, dy) => ({
  part: p.part,
  head: p.head && moveFrame(p.head, dx, dy),
  items: p.items.map((f) => moveFrame(f, dx, dy)),
});

/** Lower is better: how it looks, then how long the page gets. */
const total = (way: Way<unknown>) => way.cost + way.low * 0.05;
/** A little room in a row is not seen, more is. */
const stretch = (more: number) => (more <= 0 ? 0 : more <= 14 ? more * 0.1 : 1.4 + (more - 14) * 0.5);
const tooBroad = (width: number, item: RoomItem) => Math.max(0, width - WIDEST[item]) * 0.05;
const sum = (list: readonly number[]) => list.reduce((a, b) => a + b, 0);

/** What it costs to be `height` high. */
function stretched(way: Way<unknown>, height: number): number {
  const rows = Math.max(1, way.rows);
  return way.cost + rows * stretch((height - way.low) / rows);
}

/** `b` under `a`; both share what is added by how much each can give. */
function below<T>(a: Way<T>, b: Way<T>, gap: number, move: Move<T>): Way<T> {
  return {
    low: a.low + gap + b.low,
    high: a.high + gap + b.high,
    rows: a.rows + b.rows,
    cost: a.cost + b.cost,
    open: Math.max(a.open, b.open),
    build(height) {
      const more = Math.max(0, height - a.low - gap - b.low), room = a.high - a.low + b.high - b.low;
      const first = a.low + (room > 0 ? Math.min(1, more / room) * (a.high - a.low) : 0);
      return [...a.build(first), ...b.build(height - gap - first).map((it) => move(it, 0, first + gap))];
    },
  };
}

class Solver {
  /** The sections, then the split ones. */
  readonly parts: Part[];
  private readonly stacks = new Map<string, Way<Piece>[]>();
  private readonly heights = new Map<string, number>();

  constructor(
    private readonly sections: readonly RoomSectionBox[],
    private readonly height: (section: number, item: number, width: number) => number,
  ) {
    this.parts = sections.map((s, section) => ({ section, items: s.items.map((_, i) => i) }));
    sections.forEach((s, section) => {
      if (s.items.length < 2 || s.items.filter(isCard).length !== 1) return;
      const card = s.items.findIndex(isCard);
      this.parts.push({ section, items: s.items.map((_, i) => i).filter((i) => i !== card) }, { section, items: [card], headless: true });
    });
  }

  private own(section: number, item: number, width: number): number {
    const key = `${section},${item},${Math.floor(width)}`;
    let known = this.heights.get(key);
    if (known === undefined) this.heights.set(key, (known = this.height(section, item, width)));
    return known;
  }

  private kinds(part: number): RoomItem[] {
    const { section, items } = this.parts[part]!;
    return items.map((i) => this.sections[section]!.items[i]!);
  }

  private head(part: number): number {
    return this.sections[this.parts[part]!.section]!.head;
  }

  /** The whole page: rows over the full width and blocks of two columns, in the sections' order. */
  page(width: number): Way<Piece> {
    const count = this.sections.length;
    const best: (Way<Piece> | undefined)[] = [];
    for (let end = 1; end <= count; end++) {
      for (let start = 0; start < end; start++) {
        const before = best[start];
        if (start > 0 && !before) continue;
        const own = Array.from({ length: end - start }, (_, i) => start + i), alone = own.length === count;
        // a room with nothing but its heating plan: no wider than it is beside something
        const ways = own.length === 1 ? this.single(start, alone && this.kinds(start).includes('card') ? Math.min(width, 720) : width) : [];
        const line = this.line(own, width, alone), block = this.block(own, width);
        if (line) ways.push(line);
        if (block) ways.push(block);
        for (const way of ways) {
          const page = before ? below(before, way, ROOM_GAP, movePiece) : way;
          if (!best[end] || total(page) < total(best[end]!)) best[end] = page;
        }
      }
    }
    return best[count]!;
  }

  /** Two columns that end on one line: the first sections left and the others right; or a high card by itself, the others
   *  beside it. */
  private block(own: number[], width: number): Way<Piece> | null {
    const columns = own.slice(1).map((_, i) => ({ left: own.slice(0, i + 1), right: own.slice(i + 1), cost: 0 }));
    for (const s of own) {
      if (!this.kinds(s).some(isCard)) continue;
      if (s !== own[0] && s !== own.at(-1)) columns.push({ left: own.filter((o) => o !== s), right: [s], cost: 1 });
      const split = this.parts.findIndex((p, i) => i >= this.sections.length && p.section === s && !p.headless);
      if (split > 0) columns.push({ left: own.map((o) => (o === s ? split : o)), right: [split + 1], cost: s === own[0] ? 3 : 10 });
    }
    const half = (width - ROOM_GAP) / 2;
    let best: Way<Piece> | null = null;
    for (const column of columns) {
      for (const a of this.stack(column.left, half)) {
        for (const b of this.stack(column.right, half)) {
          const line = Math.max(a.low, b.low), left = Math.min(line, a.high), right = Math.min(line, b.high);
          const open = line - Math.min(left, right), cost = column.cost + stretched(a, left) + stretched(b, right) + open * 1.5;
          if (best && cost + line * 0.05 >= total(best)) continue;
          best = {
            low: line, high: line, rows: 0, cost, open,
            build: () => [...a.build(left), ...b.build(right).map((p) => movePiece(p, half + ROOM_GAP, 0))],
          };
        }
      }
    }
    return best;
  }

  /** A column of sections, each alone or beside its neighbours: the best way for every height it can have. */
  private stack(own: number[], width: number): Way<Piece>[] {
    const key = `${own.join()}@${Math.floor(width)}`;
    const known = this.stacks.get(key);
    if (known) return known;
    const kept = new Map<number, Way<Piece>>();
    const keep = (way: Way<Piece>) => {
      const step = Math.floor(way.low / 6), had = kept.get(step);
      if (!had || way.cost < had.cost) kept.set(step, way);
    };
    for (let count = 1; count <= own.length; count++) {
      const first = count === 1 ? this.single(own[0]!, width) : [];
      const line = this.line(own.slice(0, count), width, false);
      if (line) first.push(line);
      if (count === own.length) first.forEach(keep);
      else if (first.length) for (const rest of this.stack(own.slice(count), width)) for (const a of first) keep(below(a, rest, ROOM_GAP, movePiece));
    }
    const ways = [...kept].sort((a, b) => a[0] - b[0]).map(([, way]) => way);
    this.stacks.set(key, ways);
    return ways;
  }

  /** Neighbouring sections side by side: one row of tiles, all equally high. */
  private line(row: number[], width: number, alone: boolean): Way<Piece> | null {
    const kinds = row.map((part) => this.kinds(part));
    if (kinds.some((k) => k.length === 0)) return null;
    const all = kinds.flat(), units = sum(all.map((k) => WEIGHT[k]));
    const free = (width - (row.length - 1) * ROOM_GAP - (units - row.length) * ROOM_TILE_GAP) / units;
    const unit = alone ? Math.min(free, ROOM_WIDEST_ALONE) : free;
    const wide = (item: RoomItem) => unit * WEIGHT[item] + ROOM_TILE_GAP * (WEIGHT[item] - 1);
    if (all.some((item) => wide(item) < NARROWEST[item])) return null;
    const own = row.flatMap((part, k) => kinds[k]!.map((item, i) => {
      const { section, items } = this.parts[part]!;
      return { item, height: this.own(section, items[i]!, wide(item)) };
    }));
    const low = Math.max(...own.map((o) => o.height)), high = Math.min(...own.map((o) => o.height + give(o.item)));
    if (high < low - 0.5) return null; // a card beside something higher
    const heads = row.map((part) => this.head(part)), head = Math.max(...heads), top = head + ROOM_HEAD_GAP;
    return {
      low: top + low, high: top + Math.max(low, high), rows: 1, open: 0,
      cost: sum(own.map((o) => stretch(low - o.height) + tooBroad(wide(o.item), o.item))),
      build(height) {
        let x = 0;
        return row.map((part, k) => {
          const start = x;
          const items = kinds[k]!.map((item) => {
            const frame = { x, y: top, width: wide(item), height: height - top };
            x += wide(item) + ROOM_TILE_GAP;
            return frame;
          });
          const end = x - ROOM_TILE_GAP;
          x = end + ROOM_GAP;
          return { part, head: { x: start, y: head - heads[k]!, width: end - start, height: heads[k]! }, items };
        });
      },
    };
  }

  /** A section alone: its tiles in one to many even rows, a card over the whole width. */
  private single(part: number, width: number): Way<Piece>[] {
    const kinds = this.kinds(part), { headless } = this.parts[part]!;
    const runs: number[][] = []; // tiles that follow each other, a card by itself
    kinds.forEach((item, i) => {
      if (!isCard(item) && i > 0 && !isCard(kinds[i - 1]!)) runs.at(-1)!.push(i);
      else runs.push([i]);
    });
    const frame = { x: 0, y: 0, width, height: this.head(part) }, top = frame.height + ROOM_HEAD_GAP;
    if (!runs.length) return [{ low: frame.height, high: frame.height, rows: 0, cost: 0, open: 0, build: () => [{ part, head: frame, items: [] }] }];
    const ways = runs
      .map((run) => this.rows(part, run, kinds, width))
      .reduce((above, next) => above.flatMap((a) => next.map((b) => below(a, b, ROOM_TILE_GAP, moveFrame))));
    return ways.map((way) => ({
      ...way,
      low: top + way.low,
      high: top + way.high,
      build: (height) => [{ part, head: headless ? null : frame, items: way.build(height - top).map((f) => moveFrame(f, 0, top)) }],
    }));
  }

  /** Tiles in even rows, the fuller rows first: one way for every number of rows. */
  private rows(part: number, run: number[], kinds: RoomItem[], width: number): Way<RoomFrame>[] {
    const { section, items } = this.parts[part]!;
    const narrowest = Math.max(...run.map((i) => NARROWEST[kinds[i]!]));
    const most = Math.max(1, Math.min(run.length, Math.floor((width + ROOM_TILE_GAP) / (narrowest + ROOM_TILE_GAP))));
    const ways: Way<RoomFrame>[] = [];
    for (let count = Math.ceil(run.length / most); count <= run.length; count++) {
      const base = Math.floor(run.length / count), more = run.length % count;
      let way: Way<RoomFrame> | null = null, from = 0;
      for (let r = 0; r < count; r++) {
        const n = base + (r < more ? 1 : 0), wide = (width - ROOM_TILE_GAP * (n - 1)) / n;
        const row = run.slice(from, from + n).map((i) => ({ item: kinds[i]!, height: this.own(section, items[i]!, wide) }));
        from += n;
        const low = Math.max(...row.map((o) => o.height)), high = Math.max(low, Math.min(...row.map((o) => o.height + give(o.item))));
        const line: Way<RoomFrame> = {
          low, high, rows: high > low ? 1 : 0, open: 0,
          cost: sum(row.map((o) => tooBroad(wide, o.item))),
          build: (height) => row.map((_, i) => ({ x: i * (wide + ROOM_TILE_GAP), y: 0, width: wide, height })),
        };
        way = way ? below(way, line, ROOM_TILE_GAP, moveFrame) : line;
      }
      // rows of different tiles; one per row and still too narrow
      ways.push({ ...way!, cost: way!.cost + (more > 0 ? 2 : 0) + (width < narrowest ? 200 : 0) });
    }
    return ways;
  }
}

/** Where a room's titles and tiles go. `height`: an item's own height at a width. */
export function placeRoom(sections: readonly RoomSectionBox[], width: number, height: (section: number, item: number, width: number) => number): RoomGridResult {
  if (!sections.length || width <= 0) return { sections: [], height: 0, open: 0 };
  const solver = new Solver(sections, height), best = solver.page(width);
  const none = { x: 0, y: 0, width: 0, height: 0 };
  const placed = sections.map((s): RoomGridResult['sections'][number] => ({ head: none, items: s.items.map(() => none) }));
  for (const piece of best.build(best.low)) {
    const part = solver.parts[piece.part]!, to = placed[part.section]!;
    if (piece.head) to.head = piece.head;
    part.items.forEach((item, i) => (to.items[item] = piece.items[i]!));
  }
  return { sections: placed, height: best.low, open: best.open };
}
