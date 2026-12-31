// [fork] glas-checks-level.cjs — what the checks read of a page whose columns end on one line (app/glas/useLevelGrid.ts,
// GLAS-DESIGN §5.4). `page.evaluate(levelView, selector)`: runs in the page, so it stands on its own.

/**
 * `level`: the columns are placed by the hook. `ids`: the cards shown, in the document's order. `cols`: where cards begin.
 * `overlap`: pairs of cards that cover each other. `cut`: px of a card outside its cell. `ends`: per block (the cards
 * between two full rows) by how much the columns end apart and how much of the width has no card at the end.
 */
function levelView(selector) {
  const grid = document.querySelector(selector);
  const g = grid.getBoundingClientRect();
  const idOf = (c) => c.getAttribute('data-section') || (c.querySelector('[data-section]') || c).getAttribute('data-section');
  const cells = [...grid.children].filter((c) => c.getClientRects().length > 0).map((c) => {
    const r = c.getBoundingClientRect();
    return { id: idOf(c), x: r.left, right: r.right, y: r.top, bottom: r.bottom, w: r.width, cut: c.scrollHeight - Math.ceil(r.height) };
  });
  const beside = (a, b) => a.x < b.right - 1 && b.x < a.right - 1;
  let overlap = 0;
  cells.forEach((a, i) => cells.slice(i + 1).forEach((b) => {
    if (beside(a, b) && a.y < b.bottom - 1 && b.y < a.bottom - 1) overlap++;
  }));
  const part = cells.filter((c) => c.w <= g.width - 2);
  const blocks = [[]];
  for (const c of [...cells].sort((a, b) => a.y - b.y)) {
    if (part.includes(c)) blocks[blocks.length - 1].push(c);
    else blocks.push([]);
  }
  const ends = blocks.filter((b) => b.length > 0).map((b) => {
    const last = b.filter((a) => !b.some((c) => c !== a && beside(a, c) && c.y >= a.bottom - 1));
    const bottoms = last.map((c) => c.bottom);
    return {
      off: Math.round(Math.max(...bottoms) - Math.min(...bottoms)),
      free: Math.round(g.width - last.reduce((n, c) => n + c.w, 0) - (last.length - 1) * 20),
    };
  });
  return {
    level: grid.hasAttribute('data-g-level'), ids: cells.map((c) => c.id), cols: new Set(part.map((c) => Math.round(c.x))).size,
    overlap, cut: Math.max(0, ...cells.map((c) => c.cut)), ends,
  };
}

/** The page is in order: nothing covered or cut, every block closed. */
const levelOk = (v) => v.level && v.overlap === 0 && v.cut <= 1 && v.ends.every((e) => e.off <= 1 && Math.abs(e.free) <= 2);

module.exports = { levelView, levelOk };
