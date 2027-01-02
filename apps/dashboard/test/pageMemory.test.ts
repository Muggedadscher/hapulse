/** [fork] How a page looked the last time, for its grey page (src/lib/pageMemory.ts). */
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { grouped } from '../src/app/glas/pageShapes';
import { columnOf, forgetPages, keepPage, keptPage, keptTitle, outline, type Box, type KeptPage } from '../src/lib/pageMemory';

const none = { fills: [], rings: [], areas: [], forms: [], lines: [] };
const card = (x: number, fills: Box[] = []) => ({ ...none, card: [x, 0, 100, 50, 26] as Box, fills });
const page = (width: number, height = 500): KeptPage => ({ width, height, groups: [card(0, [[10, 10, 20, 20, 10]])] });

describe('pages as they looked the last time', () => {
  beforeEach(() => {
    const kept = new Map<string, string>();
    vi.stubGlobal('localStorage', { getItem: (key: string) => kept.get(key) ?? null, setItem: (key: string, value: string) => kept.set(key, value), removeItem: (key: string) => kept.delete(key) });
  });

  it('keeps one look per width, the newest', () => {
    keepPage('/energy', page(350), undefined);
    keepPage('/energy', page(780), undefined);
    keepPage('/energy', page(350.5, 900), undefined);
    expect(keptPage('/energy', 350)?.height).toBe(900);
    expect(keptPage('/energy', 780)).toMatchObject(page(780));
    expect(keptPage('/energy', 500)).toBeUndefined();
    expect(keptPage('/pool', 350)).toBeUndefined();
  });

  it('finds a page that had a scroll bar, or had none, and then the newest', () => {
    keepPage('/scenes', page(933), undefined);
    expect(keptPage('/scenes', 948)).toBeUndefined();
    expect(keptPage('/scenes', 948, false, 15)?.width).toBe(933);
    expect(keptPage('/scenes', 966, false, 15)).toBeUndefined();
    keepPage('/scenes', page(948), undefined);
    expect([933, 948].map((width) => keptPage('/scenes', width, false, 15)?.width)).toEqual([948, 948]);
  });

  it('follows a new name and shows none for a page without', () => {
    keepPage('/room/a', page(350), 'Studio');
    keepPage('/room/a', page(350), 'Office');
    expect(keptTitle('/room/a')).toBe('Office');
    expect(keptTitle('/room/b')).toBeUndefined();
  });

  it('keeps the demo apart and forgets both with the sign-out', () => {
    keepPage('/room/a', page(350), 'Demo', true);
    expect(keptTitle('/room/a')).toBeUndefined();
    keepPage('/room/a', page(350), 'Studio');
    forgetPages();
    expect([keptTitle('/room/a'), keptTitle('/room/a', true), keptPage('/room/a', 350)]).toEqual([undefined, undefined, undefined]);
  });

  it('drops the oldest pages with their names', () => {
    for (let i = 0; i < 60; i++) keepPage(`/room/${i}`, page(350), `Room ${i}`);
    expect(keptTitle('/room/0')).toBeUndefined();
    expect(keptPage('/room/0', 350)).toBeUndefined();
    expect(keptTitle('/room/59')).toBe('Room 59');
  });

  it('reads nothing from a broken store', () => {
    for (const broken of ['{', 'null', '[]', '{"titles":3,"pages":{}}', '{"pages":[null,{"path":"/energy","width":350,"height":"x","groups":[]},{"path":"/energy","width":350,"height":9,"groups":[null,{"card":[1],"fills":[["a"]]}]}]}']) {
      localStorage.setItem('hapulse:pages', broken);
      const kept = keptPage('/energy', 350);
      if (kept) expect(kept.groups).toEqual([{ ...none, card: null }]);
      expect(keptTitle('/energy')).toBeUndefined();
    }
  });

  it('puts each shape on its card; a card on a card belongs to the lower one', () => {
    const groups = grouped([[10, 10, 20, 20, 8], [0, 0, 100, 50, 26]], { ...none, fills: [[12, 12, 10, 10, 5], [0, 80, 40, 10, 5]] });
    expect(groups.map((g) => [g.card?.[2], g.fills.length])).toEqual([[undefined, 1], [100, 1]]);
  });

  it('splits a page into its columns', () => {
    const two = { width: 900, height: 500, groups: [{ ...none, card: null, fills: [[0, 0, 9, 9, 0], [500, 0, 9, 9, 0]] as Box[] }, card(0), card(500)] };
    expect(columnOf(two, 0, 380).groups.map((g) => (g.card ? g.card[0] : g.fills.length))).toEqual([1, 0]);
    expect(columnOf(two, 404, 720).groups.map((g) => (g.card ? g.card[0] : g.fills.length))).toEqual([1, 500]);
  });

  it('draws one closed outline from the card’s corner', () => {
    const path = outline({ ...none, card: [100, 100, 50, 50, 0], fills: [[110, 110, 20, 10, 0]], rings: [[120, 120, 10, 2, 0, 360]] }, [0, 1], [100, 100]);
    expect(path).toMatch(/^M10 10h20/);
    expect(path.match(/z/g)).toHaveLength(2);
    expect(path).not.toMatch(/NaN|undefined/);
  });
});
