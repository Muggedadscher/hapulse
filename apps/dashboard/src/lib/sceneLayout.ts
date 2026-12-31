// [fork] The scenes page's rooms in columns that end on one line, as in the app (HAPulseKit `ScenesPage.swift`, tested with
// the same cases): two columns of rooms, a room that would leave them uneven stands across both, below the others.

/** The narrowest column: two tiles beside each other with their names at full size. */
export const SCENE_COLUMN = 330;
/** Two for the rooms, one for the activity. */
export const SCENE_COLUMNS = 3;
/** Scenes in the activity that has a column for itself. */
export const SCENE_RECENT_BESIDE = 16;

/** The rooms (by index) across both columns: as few as possible, those that fill their row best. A room's head with the
 *  gap above it is about as high as a row of tiles.
 *  `rows`: each room's rows of tiles in one column; `scenes`: how many scenes it has. */
export function sceneWideRooms(rows: readonly number[], scenes: readonly number[]): number[] {
  if (rows.length < 2) return [];
  const even = (wide: readonly number[]): boolean => {
    const units = rows.flatMap((r, i) => (wide.includes(i) ? [] : [r + 1]));
    const total = units.reduce((a, b) => a + b, 0);
    if (total % 2) return false;
    const sums = new Set([0]);
    for (const u of units) for (const s of [...sums]) sums.add(s + u);
    return sums.has(total / 2);
  };
  const short = (n: number, of: number) => (n % of ? of - (n % of) : 0);
  const gaps = (i: number) => Math.min(short(scenes[i]!, 3), short(scenes[i]!, 4)) * 2 - (scenes[i]! % 2);
  if (even([])) return [];
  const all = rows.map((_, i) => i);
  const one = all.map((i) => [i]).filter(even);
  const sets = one.length ? one : all.flatMap((a) => all.filter((b) => b > a).map((b) => [a, b])).filter(even);
  const open = (set: number[]) => set.reduce((n, i) => n + gaps(i), 0);
  // among equals the last room: the wide ones stand at the end
  return sets.sort((l, r) => open(l) - open(r) || Math.max(...r) - Math.max(...l))[0] ?? [];
}

/** The page's order with the wide rooms directly behind the last of the others. */
export function sceneWideLast(ids: readonly string[], wide: ReadonlySet<string>, isRoom: (id: string) => boolean): string[] {
  const last = ids.map(isRoom).lastIndexOf(true);
  const upTo = ids.slice(0, last + 1);
  return [...upTo.filter((id) => !wide.has(id)), ...upTo.filter((id) => wide.has(id)), ...ids.slice(last + 1)];
}

/** Tiles side by side in a wide room: three where they fill their rows, else four. */
export const sceneWideTiles = (scenes: number) => (scenes % 3 === 0 && scenes % 4 !== 0 ? 3 : 4);
