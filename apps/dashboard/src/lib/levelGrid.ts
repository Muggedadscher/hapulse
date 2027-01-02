// The rule of every page of cards on a wide screen (Jannick, 30.12.2026: "Alles endet auf einer Linie"): between two full
// rows all columns end on one line. A card keeps its look; what gives way are lists (as many rows as fit), a little room
// in rows and charts, and the picture of a camera. The page decides the order, the grid the column.
// The app has the same rule (HAPulseKit `LevelGrid.swift`), tested with the same cases: change both together.

export const LEVEL_GAP = 20;

/** A height a card can take, from `[0]` to `[1]`. */
export type HeightRange = readonly [low: number, high: number];

export interface LevelCard {
  /** Columns it takes; as many as there are (or more): a row of its own. */
  span: number;
  /** The heights it can take, ascending: one for a card that only stretches, one per number of rows for a list. */
  heights: readonly HeightRange[];
}

export interface LevelSlot {
  column: number;
  span: number;
  /** How many columns its block has (`levelShape`). */
  columns: number;
  y: number;
  height: number;
}

export interface LevelResult {
  slots: LevelSlot[];
  height: number;
  /** How far the shortest column misses the line, at the worst, before the last few px are closed (`CLOSE`). */
  open: number;
  /** What of it is left after that. */
  rest: number;
}

const least = (c: LevelCard) => c.heights[0]?.[0] ?? 0;
const most = (c: LevelCard) => c.heights[c.heights.length - 1]?.[1] ?? 0;
const changed = (list: readonly number[], at: number, value: number) => list.map((v, i) => (i === at ? value : v));
const sum = (list: readonly number[]) => list.reduce((a, b) => a + b, 0);

/** How many columns of at least `narrowest` fit into `width`. */
export function levelColumns(width: number, narrowest: number, max = 4): number {
  return Math.min(max, Math.max(1, Math.floor((width + LEVEL_GAP) / (narrowest + LEVEL_GAP))));
}

/** The heights of a list that shows `few` to `many` rows of the same height: every row may be `spread` higher. */
export function levelRows(few: number, many: number, low: number, high: number, spread: number): HeightRange[] {
  if (many <= few) return [[low, low + spread * Math.max(1, few)]];
  const row = Math.max(0, high - low) / (many - few);
  return Array.from({ length: many - few + 1 }, (_, k) => {
    const height = low + row * k;
    return [height, height + spread * (few + k)] as const;
  });
}

/** Two short cards side by side in one column: the heights both can take; null: none in common, they stand alone. */
export function levelPair(a: readonly HeightRange[], b: readonly HeightRange[]): HeightRange[] | null {
  const both = a.flatMap((x) =>
    b.flatMap((y): HeightRange[] => {
      const low = Math.max(x[0], y[0]), high = Math.min(x[1], y[1]);
      return low <= high ? [[low, high]] : [];
    }),
  );
  return both.length ? both.sort((x, y) => x[0] - y[0] || x[1] - y[1]) : null;
}

/** The page's cards as the grid places them: the short ones two by two in their order, a left over one alone.
 *  `apart`: pairs that have no height in common, by their first card. */
export function levelUnits(halves: readonly boolean[], apart: ReadonlySet<number> = new Set()): number[][] {
  const out: number[][] = [];
  let waiting = -1;
  halves.forEach((half, i) => {
    if (half && waiting >= 0) {
      if (apart.has(out[waiting]![0]!)) out.push([i]);
      else out[waiting]!.push(i);
      waiting = -1;
    } else {
      if (half) waiting = out.length;
      out.push([i]);
    }
  });
  return out;
}

/** The cards between two full rows, by their index. A wide card with nothing to stand beside waits for the next block
 *  that has narrow ones; is there none, it is a full row. */
export function levelBlocks(spans: readonly number[], columns: number): number[][] {
  const out: number[][] = [];
  let block: number[] = [];
  spans.forEach((span, i) => {
    if (span >= columns && columns > 1) {
      if (block.some((k) => spans[k] === 1)) {
        out.push(block);
        block = [];
      }
      out.push([i]);
    } else block.push(i);
  });
  if (block.length) out.push(block);
  return out;
}

/** How wide each card will be: its columns and how many its block has. With fewer cards than columns they are wider, so
 *  no column stays empty. Known before the heights are, which depend on it. */
export function levelShape(spans: readonly number[], count: number): { span: number; columns: number }[] {
  const columns = Math.max(1, count);
  const out = spans.map((s) => ({ span: Math.min(Math.max(1, s), columns), columns }));
  if (columns === 1) return out;
  for (const block of levelBlocks(spans, columns)) {
    const narrow = block.filter((i) => spans[i] === 1).length;
    const covered = Math.max(0, ...block.filter((i) => spans[i]! > 1).map((i) => Math.min(spans[i]!, columns)));
    for (const i of block) {
      if (narrow === 0) out[i] = { span: columns, columns };
      else out[i]!.columns = Math.min(columns, Math.max(1, covered + narrow));
    }
  }
  return out;
}

/** One to four of six cards: the fewest first, then the earliest. */
const PICKS: number[][] = Array.from({ length: 64 }, (_, mask) => [0, 1, 2, 3, 4, 5].filter((k) => (mask >> k) & 1))
  .filter((pick) => pick.length >= 1 && pick.length <= 4)
  .sort((a, b) => a.length - b.length);

/** Where the cards go. `before`: the columns they had; they stay while those still end on a line, so no card changes its
 *  column because a text got longer. `wideBelow`: the wide cards of a block stand under the narrow ones. */
export function levelPlace(
  cards: readonly LevelCard[],
  count: number,
  before: readonly number[] | null = null,
  wideBelow = false,
): LevelResult {
  const columns = Math.max(1, count);
  const spans = cards.map((c) => c.span);
  const shape = levelShape(spans, columns);
  const slots: LevelSlot[] = cards.map(() => ({ column: 0, span: 1, columns: 1, y: 0, height: 0 }));
  const known = before?.length === cards.length ? before : null;
  const narrow = (block: readonly number[]) => block.filter((i) => spans[i] === 1).length;
  const solved = (block: readonly number[]) =>
    solve(block.map((i) => cards[i]!), shape[block[0]!]!.columns, wideBelow, known && block.map((i) => known[i]!));
  const blocks = levelBlocks(spans, columns);
  /** The cards of `at` do not end on a line and a full row follows: a few of the next cards stand above it if that helps,
   *  as few and as early ones as possible. Only where every card keeps its width, or its height would be another one. */
  const filled = (at: number, alone: LevelResult): LevelResult => {
    const block = blocks[at]!;
    const next = blocks.findIndex((b, k) => k > at && narrow(b) > 0);
    const wide = shape[block[0]!]!.columns;
    if (alone.open <= 8 || next < 0 || narrow(block) < wide || shape[blocks[next]![0]!]!.columns !== wide) return alone;
    const rest = blocks[next]!;
    const small = rest.filter((i) => spans[i] === 1).slice(0, 6);
    let best = { open: Math.max(alone.open, solved(rest).open) - 8, up: [] as number[], result: alone };
    for (const pick of PICKS) {
      if (best.up.length > 0 && best.open <= 1) break;
      if (pick.some((k) => k >= small.length)) continue;
      const up = pick.map((k) => small[k]!);
      const left = rest.filter((i) => !up.includes(i));
      if (left.length > 0 && narrow(left) < wide) continue;
      const result = solved([...block, ...up]);
      if (result.open >= best.open) continue;
      const open = Math.max(result.open, left.length > 0 ? solved(left).open : 0);
      if (open < best.open) best = { open, up, result };
    }
    block.push(...best.up);
    blocks[next] = rest.filter((i) => !best.up.includes(i));
    return best.result;
  };
  let y = 0;
  let open = 0;
  let rest = 0;
  blocks.forEach((block, at) => {
    if (block.length === 0) return;
    if (y > 0) y += LEVEL_GAP;
    if (columns === 1 || narrow(block) === 0) {
      block.forEach((i, k) => {
        if (k > 0) y += LEVEL_GAP;
        slots[i] = { column: 0, span: columns, columns, y, height: most(cards[i]!) };
        y += most(cards[i]!);
      });
      return;
    }
    const result = filled(at, solved(block));
    block.forEach((i, k) => {
      slots[i] = { ...result.slots[k]!, y: result.slots[k]!.y + y };
    });
    y += result.height;
    open = Math.max(open, result.open);
    rest = Math.max(rest, result.rest);
  });
  return { slots, height: y, open, rest };
}

// ---- one block ----

interface Plan {
  /** of each narrow card */
  column: number[];
  line: number;
  /** height of the wide cards */
  top: number;
  open: number;
  cost: number;
}

function merged(ranges: HeightRange[]): HeightRange[] {
  const out: [number, number][] = [];
  for (const r of ranges.sort((a, b) => a[0] - b[0])) {
    const last = out[out.length - 1];
    if (last && r[0] <= last[1] + 0.5) last[1] = Math.max(last[1], r[1]);
    else out.push([r[0], r[1]]);
  }
  return out;
}

/** Tries which narrow card stands in which column (the wide ones stand at the top left, or below) and takes what ends most
 *  evenly, then what is lowest, shows the most rows and keeps the page's order. */
function solve(cards: LevelCard[], columns: number, wideBelow: boolean, before: number[] | null): LevelResult {
  const wide = cards.flatMap((c, i) => (c.span > 1 ? [i] : []));
  const narrow = cards.flatMap((c, i) => (c.span === 1 ? [i] : []));
  /** columns under the wide cards */
  const covered = Math.max(0, ...wide.map((i) => Math.min(cards[i]!.span, columns)));
  const gaps = LEVEL_GAP * Math.max(0, wide.length - 1);
  const wideLow = gaps + sum(wide.map((i) => least(cards[i]!)));
  const wideHigh = Math.max(wideLow, gaps + sum(wide.map((i) => most(cards[i]!))));
  const wideHeight = wideLow + (wideHigh - wideLow) * 0.57; // the picture's own height (60 less, 45 more)

  const reach = new Map<number, HeightRange[]>();
  /** The heights a set of cards can take below each other, the gap above each included, merged. */
  const reachable = (set: number): HeightRange[] => {
    const known = reach.get(set);
    if (known) return known;
    let sums: HeightRange[] = [[0, 0]];
    narrow.forEach((i, k) => {
      if (!(set & (1 << k))) return;
      sums = merged(sums.flatMap((s) => cards[i]!.heights.map((h): HeightRange => [s[0] + h[0] + LEVEL_GAP, s[1] + h[1] + LEVEL_GAP])));
    });
    reach.set(set, sums);
    return sums;
  };

  const room = wideHigh - wideLow;
  /** The line these columns meet best; null with an empty column. */
  const best = (column: number[]): Plan | null => {
    const sets = new Array<number>(columns).fill(0);
    column.forEach((c, k) => {
      sets[c]! |= 1 << k;
    });
    if (sets.slice(covered).includes(0)) return null;
    const own = sets.map(reachable);
    let plan: Plan | null = null;
    // the wide cards at their own height first; they give way only when that closes the line
    const tops = [wideHeight];
    if (covered > 0 && room > 1) for (let part = 0; part <= 1; part += 0.125) tops.push(wideLow + room * part);
    for (const top of tops) {
      if (plan && plan.open <= 0.5 && plan.top === wideHeight) break;
      // measured with the gap above the first card: the columns beside the wide cards begin one gap higher
      const ranges = own.map((r, c) => {
        const start = c < covered ? top + LEVEL_GAP : 0;
        return r.map((x): HeightRange => [x[0] + start, x[1] + start]);
      });
      for (const line of new Set(ranges.flat(2))) {
        let open = 0;
        for (const r of ranges) {
          let off = Infinity;
          for (const x of r) off = Math.min(off, line < x[0] ? x[0] - line : line > x[1] ? line - x[1] : 0);
          open = Math.max(open, off);
          if (plan && open * 10 > plan.cost) break;
        }
        const cost = open * 10 + line * 0.02 + Math.abs(top - wideHeight) * 0.03;
        if (cost < (plan?.cost ?? Infinity)) plan = { column, line: line - LEVEL_GAP, top, open, cost };
      }
    }
    return plan;
  };

  /** The narrow cards of each column down to `line`. `off`: how far a column misses it. */
  const filledTo = (plan: Plan, line: number) => {
    const tracks: Track[] = [];
    let off = 0;
    for (let c = 0; c < columns; c++) {
      const mine = narrow.filter((_, k) => plan.column[k] === c);
      if (!mine.length) continue;
      const start = c < covered && !wideBelow ? plan.top + LEVEL_GAP : 0;
      const total = line - start - (c < covered && wideBelow ? plan.top + LEVEL_GAP : 0) - LEVEL_GAP * (mine.length - 1);
      const ranges = share(total, mine.map((i) => cards[i]!)), heights = spread(total, ranges);
      tracks.push({ column: c, cards: mine, ranges, start, heights });
      off = Math.max(off, Math.abs(sum(heights) - total));
    }
    return { tracks, off, ...straighten(tracks) };
  };

  const build = (plan: Plan): LevelResult & Built => {
    const slots: LevelSlot[] = cards.map((c) => ({ column: 0, span: Math.min(c.span, columns), columns, y: 0, height: 0 }));
    // the wide cards share what they give by how much each can
    const ratio = room > 0 ? (plan.top - wideLow) / room : 0;
    let y = 0;
    for (const i of wide) {
      slots[i]!.y = y;
      slots[i]!.height = least(cards[i]!) + (most(cards[i]!) - least(cards[i]!)) * ratio;
      y += slots[i]!.height + LEVEL_GAP;
    }
    const ends = new Set(plan.column.filter((c) => c < covered)).size < covered ? [plan.top] : [];
    let above = 0; // the narrow cards over the wide ones
    let columnsOf = filledTo(plan, plan.line), lower = 0;
    // cards still begin nearly level: the columns may end that little lower, if all of them reach it
    if (columnsOf.steps && plan.open <= 1) {
      for (const more of columnsOf.lack) {
        const next = filledTo(plan, plan.line + more);
        if (next.off <= plan.open + 0.5 && next.steps < columnsOf.steps) [columnsOf, lower] = [next, more];
      }
    }
    const { tracks, steps } = columnsOf;
    // a column that ends a few px above the line: its lists, rows and charts give a little more than they should
    const end = (t: Track) => t.start + sum(t.heights) + LEVEL_GAP * (t.cards.length - 1) + (t.column < covered && wideBelow ? LEVEL_GAP + plan.top : 0);
    const line = Math.max(0, ...tracks.map(end), ...ends);
    const missed = line - Math.min(line, ...tracks.map(end), ...ends);
    for (const t of tracks) t.heights = closed(line - end(t), t);
    const rest = line - Math.min(line, ...tracks.map(end), ...ends);
    for (const t of tracks) {
      const under = t.column < covered && wideBelow;
      const at = t.start + sum(t.heights) + LEVEL_GAP * t.cards.length;
      if (under) above = Math.max(above, at);
      ends.push(under ? at + plan.top : at - LEVEL_GAP);
      const tops = topsOf(t);
      t.cards.forEach((i, k) => {
        slots[i]!.column = t.column;
        slots[i]!.y = tops[k]!;
        slots[i]!.height = t.heights[k]!;
      });
    }
    if (above > 0) for (const i of wide) slots[i]!.y += above;
    const bottom = Math.max(0, ...ends, covered > 0 ? above + plan.top : 0);
    return { slots, height: bottom, open: missed, rest, steps, lower };
  };

  if (before) {
    const column = narrow.map((i) => before[i]!);
    if (column.every((c) => c >= 0 && c < columns)) {
      const plan = best(column);
      if (plan && plan.open <= 1) return plain(build(plan));
    }
  }

  let found: Plan[] = [];
  const shorten = () => {
    found = found.sort((a, b) => a.cost - b.cost).slice(0, 60);
  };
  const take = (column: number[]) => {
    const plan = best([...column]);
    if (!plan) return;
    found.push(plan);
    if (found.length > 400) shorten();
  };

  if (columns ** narrow.length <= 20_000) {
    // every way to spread the cards, columns that begin alike in the order of their first card only
    const column = new Array<number>(narrow.length).fill(0);
    const step = (k: number, left: number, right: number): void => {
      if (k === narrow.length) return take(column);
      for (let c = 0; c < Math.min(covered, left + 1); c++) {
        column[k] = c;
        step(k + 1, Math.max(left, c + 1), right);
      }
      for (let c = 0; c < Math.min(columns - covered, right + 1); c++) {
        column[k] = covered + c;
        step(k + 1, left, Math.max(right, c + 1));
      }
    };
    step(0, 0, 0);
  } else {
    // too many to try everything: the highest first into the shortest column, then single cards moved and swapped while that helps
    const ends = Array.from({ length: columns }, (_, c) => (c < covered ? wideHeight + LEVEL_GAP : 0));
    let column = new Array<number>(narrow.length).fill(0);
    const byHeight = narrow.map((_, k) => k).sort((a, b) => least(cards[narrow[b]!]!) - least(cards[narrow[a]!]!) || a - b);
    for (const k of byHeight) {
      const c = ends.indexOf(Math.min(...ends));
      column[k] = c;
      ends[c]! += least(cards[narrow[k]!]!) + LEVEL_GAP;
    }
    const cost = (c: number[]) => best(c)?.cost ?? Infinity;
    let now = cost(column);
    for (let round = 0; round < 12; round++) {
      let better: { column: number[]; cost: number } | null = null;
      const attempt = (next: number[]) => {
        const c = cost(next);
        if (c < (better?.cost ?? now) - 1e-6) better = { column: next, cost: c };
      };
      for (let k = 0; k < narrow.length; k++) {
        for (let c = 0; c < columns; c++) if (c !== column[k]) attempt(changed(column, k, c));
        for (let m = k + 1; m < narrow.length; m++) if (column[m] !== column[k]) attempt(changed(changed(column, k, column[m]!), m, column[k]!));
      }
      const win = better as { column: number[]; cost: number } | null;
      if (!win) break;
      column = win.column;
      now = win.cost;
    }
    take(column);
  }
  shorten();

  /** Beside what `best` counts: rows that are not shown, cards that stand above an earlier one, and cards that begin nearly level. */
  const fine = (result: LevelResult & Built, plan: Plan): number => {
    let cost = plan.cost + result.steps * 2 + result.lower * 0.02;
    cards.forEach((card, i) => {
      if (card.heights.length < 2) return;
      const shown = Math.max(0, card.heights.filter((h) => h[0] <= result.slots[i]!.height + 0.5).length - 1);
      cost += (card.heights.length - 1 - shown) * 0.4;
    });
    narrow.forEach((first, a) => {
      const { y, column } = result.slots[first]!;
      for (const later of narrow.slice(a + 1)) {
        const next = result.slots[later]!;
        if (next.y < y - 1) cost += 0.15;
        else if (next.y <= y + 1 && next.column < column) cost += 0.1; // on one line: the earlier one on the left
      }
    });
    return cost;
  };
  let winner: { result: LevelResult; cost: number } | null = null;
  for (const plan of found) {
    const result = build(plan), cost = fine(result, plan);
    if (!winner || cost < winner.cost) winner = { result: plain(result), cost };
  }
  return winner?.result ?? plain(build({ column: narrow.map(() => 0), line: 0, top: wideHeight, open: 0, cost: 0 }));
}

const plain = ({ slots, height, open, rest }: LevelResult): LevelResult => ({ slots, height, open, rest });

interface Built {
  /** how many cards begin nearly level with one beside them */
  steps: number;
  /** how much lower the columns end because of that */
  lower: number;
}

/** A column of narrow cards. */
interface Track {
  column: number;
  cards: number[];
  /** what each may be high with the rows it shows */
  ranges: HeightRange[];
  heights: number[];
  start: number;
  /** the card whose top is settled */
  held?: number;
}

/** Two cards side by side that begin this near each other look like a mistake. */
const NEAR = 24;

const topsOf = (t: Track): number[] => t.heights.map((_, k) => t.start + sum(t.heights.slice(0, k)) + LEVEL_GAP * k);

/** Cards of two columns that begin nearly level begin on one line, where the cards above and below them can give that much.
 *  `steps`: how many still begin nearly level; `lack`: how much lower the columns would have to end for them. */
function straighten(tracks: Track[]): { steps: number; lack: number[] } {
  const nearly = () => {
    const tops = tracks.map(topsOf), found: { a: number; k: number; b: number; m: number; off: number }[] = [];
    tops.forEach((one, a) => tops.slice(a + 1).forEach((other, d) => one.forEach((y, k) => other.forEach((z, m) => {
      const off = Math.abs(y - z);
      if (off > 0.5 && off <= NEAR) found.push({ a, k, b: a + 1 + d, m, off });
    }))));
    return found.sort((x, y) => x.off - y.off || x.a - y.a || x.b - y.b || x.k - y.k);
  };
  /** where card `k` of a column can begin while the column keeps its end */
  const window = (t: Track, k: number): HeightRange | null => {
    const now = topsOf(t)[k]!;
    if (k === 0 || t.held === k) return [now, now];
    if (t.held !== undefined) return null;
    const total = sum(t.heights), from = t.start + LEVEL_GAP * k;
    const part = (list: HeightRange[], side: 0 | 1) => sum(list.map((r) => r[side]));
    const up = t.ranges.slice(0, k), down = t.ranges.slice(k);
    return [from + Math.max(part(up, 0), total - part(down, 1)), from + Math.min(part(up, 1), total - part(down, 0))];
  };
  const moved = (t: Track, k: number, y: number): number[] => {
    if (k === 0 || t.held === k) return t.heights;
    const up = y - t.start - LEVEL_GAP * k;
    return [...spread(up, t.ranges.slice(0, k)), ...spread(sum(t.heights) - up, t.ranges.slice(k))];
  };
  let left = nearly();
  for (let again = left.length > 0; again; ) {
    again = false;
    for (const { a, k, b, m } of left) {
      const one = tracks[a]!, other = tracks[b]!, x = window(one, k), z = window(other, m);
      if (!x || !z) continue;
      const low = Math.max(x[0], z[0]), high = Math.min(x[1], z[1]);
      if (low > high + 0.01) continue;
      const y = Math.min(high, Math.max(low, (topsOf(one)[k]! + topsOf(other)[m]!) / 2));
      const was = [one.heights, other.heights] as const;
      [one.heights, other.heights] = [moved(one, k, y), moved(other, m, y)];
      const now = nearly();
      if (now.length >= left.length) {
        [one.heights, other.heights] = was;
        continue;
      }
      if (k > 0) one.held = k;
      if (m > 0) other.held = m;
      left = now;
      again = left.length > 0;
      break;
    }
  }
  const lack = left.flatMap(({ a, k, b, m }) => {
    const x = window(tracks[a]!, k), z = window(tracks[b]!, m);
    if (!x || !z) return [];
    const more = Math.max(x[0], z[0]) - Math.min(x[1], z[1]);
    return more > 0.01 && more <= NEAR ? [more] : [];
  });
  return { steps: left.length, lack: lack.sort((x, y) => x - y) };
}

/** The cards of a column, together `total` high if they can: which number of rows each list shows (the most rows it can). */
function share(total: number, cards: LevelCard[]): HeightRange[] {
  let best: { pick: number[]; cost: number } | null = null;
  const pick = new Array<number>(cards.length).fill(0);
  const step = (k: number, low: number, high: number, hidden: number): void => {
    if (k === cards.length) {
      const off = Math.max(0, low - total, total - high);
      // little stretched: between two ways to fill the column the one with more rows
      const cost = off * 1000 + hidden * 10 + Math.max(0, total - low) * 0.01;
      if (cost < (best?.cost ?? Infinity)) best = { pick: [...pick], cost };
      return;
    }
    const { heights } = cards[k]!;
    for (let n = 0; n < heights.length; n++) {
      if (n > 0 && low + heights[n]![0] > total + 200) break;
      pick[k] = n;
      // the first rows of a list count more than the tenth
      const left = (heights.length - 1 - n) / Math.max(1, heights.length - 1);
      step(k + 1, low + heights[n]![0], high + heights[n]![1], hidden + left * left);
    }
  };
  step(0, 0, 0, 0);
  const chosen = (best as { pick: number[] } | null)?.pick ?? pick;
  return cards.map((c, k) => c.heights[chosen[k]!]!);
}

/** Columns that end up to so many px apart look like a mistake: that much the cards give beyond their range. */
const CLOSE = 16;

/** The heights of a column that ends `lack` above the line: the lowest card that can give takes it, by at most half as
 *  much again as it may be stretched, else all that can together; more than that stays open. */
function closed(lack: number, { heights, ranges }: Track): number[] {
  if (lack < 0.5 || lack > CLOSE) return heights;
  const more = ranges.map((r) => (r[1] - r[0]) / 2), all = sum(more);
  if (all < lack) return heights;
  const last = more.reduce((at, m, k) => (m >= lack ? k : at), -1);
  return heights.map((h, k) => h + (last < 0 ? (lack * more[k]!) / all : k === last ? lack : 0));
}

/** `total` for all together, each gives by how much it can. */
function spread(total: number, ranges: readonly HeightRange[]): number[] {
  const low = sum(ranges.map((r) => r[0])), more = sum(ranges.map((r) => r[1] - r[0]));
  const ratio = more > 0 ? Math.min(1, Math.max(0, (total - low) / more)) : 0;
  return ranges.map((r) => r[0] + (r[1] - r[0]) * ratio);
}
