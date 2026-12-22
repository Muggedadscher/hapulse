/** [fork] Sorting and hiding rooms in the settings: pure list logic (test/settingsNav.test.ts). */

/** All ids in the stored order, new ones behind it. */
export function orderedIds(ids: readonly string[], stored: readonly string[]): string[] {
  const known = new Set(ids);
  const first = stored.filter((id, i) => known.has(id) && stored.indexOf(id) === i);
  const placed = new Set(first);
  return [...first, ...ids.filter((id) => !placed.has(id))];
}

/** The full order after the shown rooms were sorted: hidden rooms keep their places between them. */
export function withShownOrder(all: readonly string[], shown: readonly string[]): string[] {
  const moving = new Set(shown);
  let next = 0;
  return all.map((id) => (moving.has(id) ? shown[next++]! : id));
}
