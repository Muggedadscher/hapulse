/**
 * [fork] How a page looked when it was last open on this device, so it stands there in grey just like that while it loads
 * (app/PageKept.tsx), as in the native app (PageMemory.swift): only places and sizes, and the name of a page that is
 * called after something in the home. Per page and width. Forgotten with the sign-out.
 */

const KEY = 'hapulse:pages';
/** So many pages (each at a width), the oldest go first. */
const MOST = 48;
/** A wider or narrower page has other places. */
const SAME_WIDTH = 2;

/** x, y, width, height, radius */
export type Box = [number, number, number, number, number];

/** What stands in one card, or outside of all of them (`card` null). Places from the page's upper left corner. */
export interface KeptGroup {
  card: Box | null;
  fills: Box[];
  /** middle x, middle y, radius, line, where it begins and how far it reaches (degrees, clockwise from the right) */
  rings: [number, number, number, number, number, number][];
  /** the area below a line: x, y, width, height */
  areas: [number, number, number, number][];
  /** the outline of something drawn: x, y, x, y, … clockwise */
  forms: number[][];
  /** hairlines: x, y, width */
  lines: [number, number, number][];
}

export interface KeptPage {
  width: number;
  height: number;
  groups: KeptGroup[];
}

interface Stored {
  titles: Record<string, string>;
  pages: (KeptPage & { path: string })[];
}

const numbers = (value: unknown, count: number): value is number[] => Array.isArray(value) && value.length === count && value.every((n) => Number.isFinite(n));
const rows = <T extends number[]>(value: unknown, count: number): T[] => (Array.isArray(value) ? value.filter((row): row is T => numbers(row, count)) : []);

function group(value: unknown): KeptGroup[] {
  if (typeof value !== 'object' || value === null) return [];
  const g = value as Record<string, unknown>;
  return [{ card: numbers(g['card'], 5) ? (g['card'] as Box) : null, fills: rows<Box>(g['fills'], 5), rings: rows(g['rings'], 6), areas: rows(g['areas'], 4), forms: Array.isArray(g['forms']) ? g['forms'].filter((form): form is number[] => Array.isArray(form) && form.length >= 6 && form.length % 2 === 0 && numbers(form, form.length)) : [], lines: rows(g['lines'], 3) }];
}

function read(demo: boolean): Stored {
  const stored: Stored = { titles: {}, pages: [] };
  try {
    const raw = JSON.parse(localStorage.getItem(demo ? `${KEY}:demo` : KEY) ?? '{}') as Record<string, unknown> | null;
    for (const [path, title] of Object.entries(raw?.['titles'] ?? {})) if (typeof title === 'string' && title) stored.titles[path] = title;
    for (const page of Array.isArray(raw?.['pages']) ? (raw['pages'] as Record<string, unknown>[]) : []) {
      if (typeof page?.['path'] !== 'string' || !numbers([page['width'], page['height']], 2) || !Array.isArray(page['groups'])) continue;
      stored.pages.push({ path: page['path'], width: page['width'] as number, height: page['height'] as number, groups: page['groups'].flatMap(group) });
    }
  } catch {
    // nothing kept
  }
  return stored;
}

function write(demo: boolean, stored: Stored): void {
  try {
    localStorage.setItem(demo ? `${KEY}:demo` : KEY, JSON.stringify(stored));
  } catch {
    // no storage: the general shapes
  }
}

export const keptTitle = (path: string, demo = false): string | undefined => read(demo).titles[path];

/** `bar`: the width of a scroll bar that takes room. The page may have had one that is not there yet, or the other way round. */
export const keptPage = (path: string, width: number, demo = false, bar = 0): KeptPage | undefined =>
  read(demo).pages.find((page) => page.path === path && Math.abs(page.width - width) <= SAME_WIDTH + bar);

/** Keeps how a page looks now; `title`: only of a page that is called after something in the home. */
export function keepPage(path: string, page: KeptPage, title: string | undefined, demo = false): void {
  const stored = read(demo);
  const pages = [{ path, ...page }, ...stored.pages.filter((p) => p.path !== path || Math.abs(p.width - page.width) > SAME_WIDTH)].slice(0, MOST);
  const titles = { ...stored.titles };
  if (title) titles[path] = title;
  for (const known of Object.keys(titles)) if (!pages.some((p) => p.path === known)) delete titles[known];
  write(demo, { titles, pages });
}

export function forgetPages(): void {
  try {
    localStorage.removeItem(KEY);
    localStorage.removeItem(`${KEY}:demo`);
  } catch {
    // ignore
  }
}

// ---- drawing ----

/** What stands in one of the page's columns. */
export function columnOf(page: KeptPage, x: number, width: number): KeptPage {
  const here = (left: number) => left >= x - 20 && left < x + width;
  return {
    ...page,
    groups: page.groups.flatMap((g) => (g.card ? (here(g.card[0]) ? [g] : []) : [{
      card: null, fills: g.fills.filter((f) => here(f[0])), rings: g.rings.filter((r) => here(r[0])), areas: g.areas.filter((a) => here(a[0])), forms: g.forms.filter((f) => here(f[0]!)), lines: g.lines.filter((l) => here(l[0])),
    }])),
  };
}

const n = (value: number) => String(Math.round(value * 10) / 10);

function box([x, y, w, h, radius]: Box): string {
  const r = Math.max(0, Math.min(radius, w / 2, h / 2)), a = `a${n(r)} ${n(r)} 0 0 1 `;
  return `M${n(x + r)} ${n(y)}h${n(w - 2 * r)}${a}${n(r)} ${n(r)}v${n(h - 2 * r)}${a}${n(-r)} ${n(r)}h${n(2 * r - w)}${a}${n(-r)} ${n(-r)}v${n(2 * r - h)}${a}${n(r)} ${n(-r)}z`;
}

/** There on the outside, back on the inside: two halves, so a whole circle closes. */
function ring(x: number, y: number, r: number, line: number, from: number, reach: number): string {
  const at = (radius: number, part: number) => {
    const angle = ((from + reach * part) * Math.PI) / 180;
    return `${n(x + radius * Math.cos(angle))} ${n(y + radius * Math.sin(angle))}`;
  };
  const arc = (radius: number, turn: 0 | 1, ...parts: number[]) => parts.map((part) => `A${n(radius)} ${n(radius)} 0 0 ${turn} ${at(radius, part)}`).join('');
  const inner = Math.max(0.5, r - line);
  return `M${at(r, 0)}${arc(r, 1, 0.5, 1)}L${at(inner, 1)}${arc(inner, 0, 0.5, 0)}z`;
}

/** The grey shapes of a group as one outline, so one light runs through them; `area`: heights of 0…1 from left to right. */
export function outline(g: KeptGroup, area: readonly number[], [dx, dy]: readonly [number, number]): string {
  return [
    ...g.fills.map(([x, y, w, h, r]) => box([x - dx, y - dy, w, h, r])),
    ...g.rings.map(([x, y, r, line, from, reach]) => ring(x - dx, y - dy, r, line, from, reach)),
    ...g.areas.map(([x, y, w, h]) => `M${n(x - dx)} ${n(y - dy + h)}${area.map((v, i) => `L${n(x - dx + (w * i) / (area.length - 1))} ${n(y - dy + h * (1 - v))}`).join('')}L${n(x - dx + w)} ${n(y - dy + h)}z`),
    ...g.forms.map((form) => `M${form.map((v, i) => n(v - (i % 2 ? dy : dx))).join(' ')}z`),
  ].join('');
}
