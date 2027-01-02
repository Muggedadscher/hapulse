import { describe, expect, it } from 'vitest';
import { LEVEL_GAP, levelBlocks, levelPair, levelPlace, levelRows, levelShape, levelUnits } from '../src/lib/levelGrid';
import type { LevelCard, LevelResult } from '../src/lib/levelGrid';

/** "Alles endet auf einer Linie": the columns of a page end together. Same cases as the app's `LevelGridTests.swift`. */
const card = (low: number, high = low, span = 1): LevelCard => ({ span, heights: [[low, high]] });

/** The overview's cards as measured on the approved drawings: how high each can be. */
function home(columns: number, hidden: string[] = [], grown = 0) {
  const four = columns === 4;
  const energy = four ? 487 : 445, climate = (four ? 412 : 431) + grown, security = four ? 380 : 364;
  const all: [string, LevelCard][] = [
    ['nvr', card(four ? 538 : 558, four ? 643 : 663, 2)],
    ['climate', card(climate)],
    ['energy', card(energy, energy + 40)],
    ['security', card(security, security + 84)],
    ['blinds', card(four ? 286 : 302)],
    ['waste', { span: 1, heights: levelRows(2, 5, 172, 352, 14) }],
    ['activity', { span: 1, heights: levelRows(2, 10, 162, 610, 14) }],
  ];
  return all.filter(([id]) => !hidden.includes(id));
}

/** Nothing lies on another card, everything is inside, and every height is one the card can take (the last few px excepted). */
function check(cards: LevelCard[], r: LevelResult, note: string) {
  r.slots.forEach((a, i) => {
    expect(a.column >= 0 && a.column + a.span <= a.columns, `${note}: ${i}`).toBe(true);
    expect(a.y + a.height, `${note}: ${i}`).toBeLessThanOrEqual(r.height + 0.01);
    expect(cards[i].heights.some(([l, h]) => l - 0.01 <= a.height && a.height <= h + (r.open > 0.5 && h > l ? 16 : 0) + 0.01), `${note}: ${i} ${a.height}`).toBe(true);
    r.slots.slice(i + 1).forEach((b) => {
      if (a.columns !== b.columns || a.column >= b.column + b.span || b.column >= a.column + a.span) return;
      expect(a.y + a.height + LEVEL_GAP <= b.y + 0.01 || b.y + b.height + LEVEL_GAP <= a.y + 0.01, `${note}: ${i} on another`).toBe(true);
    });
  });
}

describe('levelPlace', () => {
  for (const columns of [3, 4]) {
    it(`ends the overview on one line, ${columns} columns, also with a card hidden`, () => {
      for (const hidden of [[], ...home(columns).map(([id]) => [id])]) {
        const cards = home(columns, hidden).map(([, c]) => c);
        let r = levelPlace(cards, columns);
        if (r.open > 8) r = levelPlace(cards, columns - 1); // as the page does
        const note = `${columns}, without ${hidden}`;
        check(cards, r, note);
        expect(r.open, note).toBeLessThanOrEqual(1);
      }
    });
  }

  it('keeps the columns of the cards while they still end on a line', () => {
    const cards = home(3).map(([, c]) => c);
    const first = levelPlace(cards, 3);
    const before = first.slots.map((s) => s.column);
    const grown = levelPlace(home(3, [], 20).map(([, c]) => c), 3, before);
    expect(grown.slots.map((s) => s.column)).toEqual(before);
    expect(grown.open).toBeLessThanOrEqual(1);
    expect(levelPlace(cards, 3)).toEqual(first);
  });

  it('lets a list show what fits', () => {
    expect(levelRows(2, 4, 100, 220, 10)).toEqual([[100, 120], [160, 190], [220, 260]]);
    expect(levelRows(3, 3, 100, 100, 10)).toEqual([[100, 130]]);
    // beside a card of 300 the list shows its fifth row (280) and spreads by 20
    const r = levelPlace([card(300), { span: 1, heights: levelRows(1, 9, 80, 480, 6) }], 2);
    expect(r.slots.map((s) => s.height)).toEqual([300, 300]);
    expect(r.open).toBe(0);
  });

  it('lets cards that begin nearly level begin on one line', () => {
    // the second cards would begin at 220 and 233: the rows above and below give the difference
    const r = levelPlace([card(200, 228), card(213, 213), card(180, 208), card(167, 195)], 2);
    check([card(200, 228), card(213, 213), card(180, 208), card(167, 195)], r, 'level');
    expect(r.open).toBeLessThanOrEqual(1);
    expect(r.slots[2]!.y).toBeCloseTo(233, 1);
    expect(r.slots[3]!.y).toBeCloseTo(233, 1);
    // three columns, and one that cannot give: what begins on one line stays there
    const three = [card(200, 230), card(210, 210), card(205, 235), card(300, 340), card(290, 330), card(295, 335)];
    const t = levelPlace(three, 3);
    check(three, t, 'three');
    expect(new Set(t.slots.slice(3).map((s) => Math.round(s.y))).size).toBe(1);
    // the security page of the iPad, upright: one column has nothing left to give, so both end 6 lower
    const ipad = [card(178.5, 206.5), card(184.5, 198.5), card(226, 240), card(119.5, 133.5), card(119.5, 133.5), card(184.5, 212.5)];
    for (const before of [undefined, [0, 1, 0, 1, 0, 1]]) {
      const s = levelPlace(ipad, 2, before);
      check(ipad, s, 'ipad');
      expect(s.open).toBeLessThanOrEqual(1);
      const tops = [0, 1].map((c) => s.slots.filter((x) => x.column === c).map((x) => x.y));
      for (const a of tops[0]!) for (const b of tops[1]!) expect(Math.abs(a - b) <= 0.5 || Math.abs(a - b) > 24, `${a} beside ${b}`).toBe(true);
      expect(s.slots[0]!.column, 'the first card on the left').toBe(0);
      if (before) {
        expect(s.slots[2]!.y).toBeCloseTo(204.5, 1);
        expect(s.slots[3]!.y).toBeCloseTo(204.5, 1);
        expect(s.height).toBeCloseTo(570, 1);
      }
    }
    // nothing to give: another place for the cards if one is as good, else they stay as they are
    const fixed = levelPlace([card(200), card(213), card(180), card(167)], 2);
    expect(fixed.open).toBeLessThanOrEqual(1);
  });

  it('gives full rows a row of their own', () => {
    const r = levelPlace([card(50, 50, 4), card(100), card(100), card(30, 30, 4), card(70)], 3);
    expect(r.slots.map((s) => s.y)).toEqual([0, 70, 70, 190, 240]);
    // two cards for three columns: each takes a half; one alone takes the row
    expect(r.slots.map((s) => s.columns)).toEqual([3, 2, 2, 3, 1]);
    expect(r.height).toBe(310);
    expect(levelPlace([], 3)).toEqual({ slots: [], height: 0, open: 0, rest: 0 });
  });

  it('fills a block above a full row with the next cards', () => {
    // "Sicherheit": state and door beside the alarm leave a gap above the cameras; the people below them fill it
    const cards = [card(160), card(120), card(420), card(300, 300, 4), card(100), card(200), card(180), card(200), card(180)];
    const r = levelPlace(cards, 2);
    check(cards, r, 'filled');
    expect(r.open).toBeLessThanOrEqual(1);
    expect(r.slots[4]!.y).toBeLessThan(r.slots[3]!.y);
    expect(r.slots.slice(5).every((s) => s.y > r.slots[3]!.y)).toBe(true);
    // a second time with the columns they have: nothing moves
    expect(levelPlace(cards, 2, r.slots.map((s) => s.column))).toEqual(r);
    // not the next ones, but the first ones that close both blocks: the people and the garage
    const some = [518, 66, 336, 0, 176, 188, 262, 192, 130, 208].map((h, i) => (i === 3 ? card(265, 265, 4) : card(h, i < 3 ? h : h + (i % 3 ? 28 : 14))));
    const o = levelPlace(some, 2);
    check(some, o, 'some');
    expect(o.open).toBeLessThanOrEqual(1);
    expect(o.slots.flatMap((s, i) => (i > 3 && s.y < o.slots[3]!.y ? [i] : [])).length).toBeGreaterThan(1);
    // where it does not help all stay below: one more would leave the other alone, with the whole width
    const no = [card(160), card(180), card(300, 300, 4), card(400), card(400)];
    expect(levelPlace(no, 2).slots.slice(3).every((s) => s.y > 300)).toBe(true);
  });

  it('a page with few cards: shorter lists, then a card with a row for itself', () => {
    // "System" without any activity: batteries (56 px rows), monitor (six rows that grow)
    const batteries = (least: number): LevelCard => ({ span: 1, heights: [2, 3, 4, 5].filter((n) => n >= least).map((n) => [52 + 56 * n, 52 + 70 * n]) });
    const hero = card(202), monitor = card(352, 436);
    expect(levelPlace([hero, batteries(4), monitor], 2).rest).toBeGreaterThan(40);
    const few = levelPlace([hero, batteries(2), monitor], 2);
    expect(few.rest).toBe(0);
    expect(few.slots.map((s) => s.column)).toEqual([0, 0, 1]);
    // only the two: no column can end with the other
    expect(levelPlace([hero, monitor], 2).rest).toBeGreaterThan(100);
    expect(levelPlace([card(202, 202, 2), monitor], 2).rest).toBe(0);
  });

  it('closes the last few px, not more', () => {
    // a list whose rows are as high as they should be, 8 px short: they take that too; `open` still says it, so the page can try other columns
    const few = levelPlace([card(400), card(364, 392)], 2);
    expect(few.slots.map((s) => s.height)).toEqual([400, 400]);
    expect(few.open).toBe(8);
    expect(few.rest).toBe(0);
    // what stays open is what one would see
    expect(levelPlace([card(400), card(380, 392)], 2).rest).toBe(8);
    // by at most half as much again
    expect(levelPlace([card(400), card(380, 392)], 2).slots[1].height).toBe(392);
    // two that can only do it together
    const both = levelPlace([card(400), card(162, 174), card(172, 192)], 2);
    expect(both.slots.map((s) => s.height)).toEqual([400, 179.25, 200.75].map((h) => expect.closeTo(h, 2)));
    // 20 px are no rest, and a card that cannot give stays as it is
    expect(levelPlace([card(400), card(300, 380)], 2).slots[1].height).toBe(380);
    expect(levelPlace([card(400), card(392)], 2).slots[1].height).toBe(392);
  });

  it('lets a wide card wait for company', () => {
    // the camera, then the scenes in a row of their own, then what stands beside the camera
    expect(levelBlocks([4, 2, 4, 1, 1], 3)).toEqual([[0], [2], [1, 3, 4]]);
    expect(levelBlocks([2, 4], 3)).toEqual([[1], [0]]);
    expect(levelShape([2, 4], 3).map((s) => s.span)).toEqual([3, 3]);
    // two columns: it is a full row where it stands
    expect(levelBlocks([4, 2, 4, 1, 1], 2)).toEqual([[0], [1], [2], [3, 4]]);
    expect(levelBlocks([1, 1], 1)).toEqual([[0, 1]]);
  });

  it('keeps the order in one column', () => {
    const r = levelPlace([card(50, 50, 4), card(100, 100, 2), card(10)], 1);
    expect(r.slots.map((s) => s.y)).toEqual([0, 70, 190]);
    expect(r.slots.every((s) => s.columns === 1 && s.span === 1 && s.column === 0)).toBe(true);
  });

  it('places many cards quickly', () => {
    const cards = Array.from({ length: 20 }, (_, i) => card(90 + ((i * 37) % 160)));
    for (const columns of [2, 3, 4]) {
      const r = levelPlace(cards, columns);
      check(cards, r, `${columns}`);
      expect(r.open, `${columns}`).toBeLessThanOrEqual(12);
    }
  });

  it('stands wide cards below', () => {
    // "Szenen": two columns of rooms over a wide one, the activity beside them
    const cards = [card(180, 180, 2), card(200), card(190, 218), card(120), card(118, 146), { span: 1, heights: levelRows(3, 10, 200, 600, 14) }];
    const r = levelPlace(cards, 3, null, true);
    check(cards, r, 'below');
    expect(r.open).toBeLessThanOrEqual(1);
    expect(r.slots[0].column).toBe(0);
    expect(Math.abs(r.slots[0].y + r.slots[0].height - r.height)).toBeLessThanOrEqual(1);
    expect(r.slots.slice(1, 5).every((s) => s.column < 2 && s.y + s.height < r.slots[0].y)).toBe(true);
    // alone it is a row of its own, and does not begin with a gap
    expect(levelPlace([card(180, 180, 2), card(200)], 3, null, true).slots[0].y).toBe(0);
  });

  it('stands short cards side by side', () => {
    expect(levelUnits([false, true, false, true, true])).toEqual([[0], [1, 3], [2], [4]]);
    expect(levelUnits([false, true, false, true, true], new Set([1]))).toEqual([[0], [1], [2], [3], [4]]);
    expect(levelPair([[100, 120], [150, 170]], [[110, 155]])).toEqual([[110, 120], [150, 155]]);
    expect(levelPair([[100, 120]], [[130, 140]])).toBeNull();
  });
});
