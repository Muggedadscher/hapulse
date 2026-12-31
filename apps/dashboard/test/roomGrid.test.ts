import { describe, expect, it } from 'vitest';
import { ROOM_WIDEST_ALONE, placeRoom } from '../src/lib/roomGrid';
import type { RoomFrame, RoomGridResult, RoomItem, RoomSectionBox } from '../src/lib/roomGrid';

/** Every room follows one rule: rows reach both edges, neighbours end on one line, the order stays. Same cases as the app's
 *  `RoomGridTests.swift`. */
const tiles = (n: number, item: RoomItem = 'tile'): RoomSectionBox => ({ head: 24, items: Array.from({ length: n }, () => item) });
const plan: RoomSectionBox = { head: 24, items: ['stepper', 'card'] };

/** Tile and thermostat 76, blind 120, the heating plan 290 (to set up: 126). */
const place = (room: RoomSectionBox[], width: number, { card = 290, blinds = -1 } = {}) =>
  placeRoom(room, width, (s, i) => (room[s]!.items[i] === 'card' ? card : s === blinds ? 120 : 76));

const bottom = (f: RoomFrame) => f.y + f.height;
const right = (f: RoomFrame) => f.x + f.width;

/** What must hold in every room: nothing overlaps, everything inside, both edges reached in the last row. */
function check(r: RoomGridResult, width: number, edges = true, note = '') {
  const all = r.sections.flatMap((s) => [s.head, ...s.items]);
  const wrong = all.flatMap((a, i) => [
    a.x < -0.01 || right(a) > width + 0.01 || a.y < -0.01 || bottom(a) > r.height + 0.01,
    ...all.slice(i + 1).map((b) => right(a) > b.x + 0.01 && right(b) > a.x + 0.01 && bottom(a) > b.y + 0.01 && bottom(b) > a.y + 0.01),
  ]);
  expect(wrong.some(Boolean), note).toBe(false);
  const items = r.sections.flatMap((s) => s.items);
  expect(Math.abs(Math.max(...items.map(bottom)) - r.height), note).toBeLessThan(0.5);
  if (!edges) return;
  const last = items.filter((f) => Math.abs(bottom(f) - r.height) < 1);
  expect(Math.min(...last.map((f) => f.x)), note).toBeLessThan(0.5);
  expect(Math.max(...last.map(right)), note).toBeGreaterThan(width - 0.5);
}

describe('a room ends on one line', () => {
  it('a high card stands beside what is as high', () => {
    const r = place([tiles(4), plan, tiles(1), tiles(1), tiles(3)], 1430, { card: 126 });
    check(r, 1430);
    expect(r.open).toBeLessThan(1);
    const [lights, climate, media, plug, sensors] = r.sections as [typeof r.sections[0], typeof r.sections[0], typeof r.sections[0], typeof r.sections[0], typeof r.sections[0]];
    expect(new Set(lights.items.map((f) => f.y)).size).toBe(1);
    expect(media.head.y).toBe(climate.head.y);
    expect(media.head.x).toBeGreaterThan(1430 / 2);
    expect(media.head.y).toBe(plug.head.y);
    expect(Math.abs(bottom(climate.items[1]!) - bottom(sensors.items[0]!))).toBeLessThan(1);
  });

  it('small sections share a row', () => {
    const room = [tiles(1), plan, tiles(4, 'wide'), tiles(5)];
    const r = place(room, 1430, { card: 126, blinds: 2 });
    check(r, 1430);
    expect(r.open).toBeLessThan(1);
    expect(r.sections[0]!.items[0]!.y).toBe(r.sections[1]!.items[0]!.y);
    const high = place(room, 1430, { blinds: 2 });
    check(high, 1430);
    expect(high.open).toBeLessThan(1);
  });

  it('a high card with little else stands by itself', () => {
    const r = place([plan, tiles(1)], 1120);
    check(r, 1120);
    expect([r.open < 1, r.height]).toEqual([true, 320]);
    expect(r.sections[0]!.items[1]!.x).toBeGreaterThan(560);
    expect(r.sections[1]!.items[0]!.x).toBe(0);
    const middle = place([tiles(2), plan, tiles(3)], 870);
    expect(middle.open).toBeLessThan(1);
    expect(middle.sections[1]!.head.x).toBeGreaterThan(435);
    expect(middle.sections[2]!.head.x).toBe(0);
  });

  it('a room of one small section stays small', () => {
    expect(place([tiles(1)], 1100).sections[0]!.items[0]!.width).toBe(ROOM_WIDEST_ALONE);
    expect(place([], 1100).height).toBe(0);
    const row = place([tiles(1), tiles(1), tiles(2)], 1100);
    check(row, 1100);
    expect(new Set(row.sections.map((s) => s.head.y)).size).toBe(1);
  });

  it('nothing gets narrower than its name and buttons need', () => {
    const r = place([tiles(1), plan, tiles(2), tiles(1)], 568, { card: 126 });
    check(r, 568);
    expect(r.sections[1]!.items.map((f) => f.width)).toEqual([568, 568]);
    expect(place([tiles(4, 'stepper')], 600).sections[0]!.items[0]!.width).toBe(600);
    expect(place([tiles(4, 'wide')], 600).sections[0]!.items[0]!.width).toBe(295);
  });

  it('any room on every width', () => {
    let seed = 7;
    const next = (n: number) => {
      seed = (seed * 48271) % 2147483647;
      return Math.floor(seed / 64) % n;
    };
    for (let k = 0; k < 150; k++) {
      const room: RoomSectionBox[] = [];
      if (next(5) > 0) room.push(tiles(1 + next(6)));
      if (next(2) === 0) room.push({ head: 24, items: [...tiles(1 + next(2), 'stepper').items, 'card'] });
      let blinds = -1;
      if (next(2) === 0) blinds = room.push(tiles(1 + next(5), 'wide')) - 1;
      for (let n = next(4); n > 0; n--) room.push(tiles(1 + next(5)));
      if (room.length < 2) continue;
      for (const width of [568, 700, 780, 870, 1000, 1120, 1430]) {
        const note = `${JSON.stringify(room.map((s) => s.items))} at ${width}`;
        const r = place(room, width, { card: next(2) === 0 ? 126 : 290, blinds });
        const small = room.flatMap((s) => s.items).length * ROOM_WIDEST_ALONE < width;
        check(r, width, r.open < 1 && !small, note);
        expect(r.open, note).toBeLessThanOrEqual(8);
      }
    }
  });
});
