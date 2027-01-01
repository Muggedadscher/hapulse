/**
 * [fork] Reads how a finished page looks: its cards, lines of text, symbols, pictures and charts as plain boxes
 * (lib/pageMemory.ts). Nothing of what stands in them is read.
 */
import type { Box, KeptGroup, KeptPage } from '../../lib/pageMemory';

/** The page's head is the real one while it loads. */
const HEAD = '.page__header-row, .home-page__header, .g-set-sub__bar';
const SKIP = `${HEAD}, script, style, .g-waits-said, [role='dialog']`;
/** A page further down is out of sight while it loads. */
const SCREENS = 1.5;
const MOST_BOXES = 500;

const px = (value: string) => parseFloat(value) || 0;
const round = (value: number) => Math.round(value * 2) / 2;
const clear = (color: string) => color === 'transparent' || /(?:,|\/)\s*0(?:\.0[0-3]?\d*)?\)$/.test(color);

export function readShapes(page: HTMLElement): KeptPage {
  const root = page.getBoundingClientRect();
  const limit = root.top + window.innerHeight * SCREENS;
  const probe = page.appendChild(document.createElement('i'));
  probe.style.background = 'var(--g-card)';
  const card = getComputedStyle(probe).backgroundColor;
  probe.remove();

  const cards: Box[] = [];
  const found: Omit<KeptGroup, 'card'> = { fills: [], rings: [], areas: [], forms: [], lines: [] };
  let count = 0;
  const at = (q: DOMRect, radius = 0): Box => [round(q.left - root.left), round(q.top - root.top), round(q.width), round(q.height), round(radius)];
  const add = <K extends keyof typeof found>(kind: K, shape: KeptGroup[K][number]) => {
    if (count++ < MOST_BOXES) (found[kind] as unknown[]).push(shape);
  };
  /** In sight: not scrolled away in its own row, not further down than anyone sees. */
  const shown = (q: DOMRect) => q.width > 0 && q.height > 0 && q.top < limit && q.right > 0 && q.left < window.innerWidth;

  const text = (node: Text, parent: HTMLElement, size: number) => {
    if (!node.data.trim()) return;
    const range = document.createRange();
    range.selectNodeContents(node);
    const edge = parent.getBoundingClientRect();
    for (const q of range.getClientRects()) {
      // as high as its letters; a text that is cut off ends with its place
      const height = Math.min(q.height, size * 0.72), right = Math.min(q.right, Math.max(edge.right, q.left + 1));
      if (shown(q) && right - q.left > 2) add('fills', at(new DOMRect(q.left, q.top + (q.height - height) / 2, right - q.left, height), height / 2));
    }
  };

  const drawing = (svg: SVGSVGElement) => {
    const q = svg.getBoundingClientRect();
    if (!shown(q)) return;
    if (Math.max(q.width, q.height) <= 48) return add('fills', at(q, 6));
    // a picture that is drawn: the outlines of its large parts
    const forms = [...svg.querySelectorAll('polygon')].filter((form) => !form.hasAttribute('filter')).map((form) => ({ form, q: form.getBoundingClientRect() }))
      .sort((a, b) => b.q.width * b.q.height - a.q.width * a.q.height).slice(0, 6);
    for (const { form } of forms) {
      const to = form.getScreenCTM();
      if (!to) continue;
      const points = [...form.points].map((point) => point.matrixTransform(to)).map((point): [number, number] => [round(point.x - root.left), round(point.y - root.top)]);
      // all the same way round, so they add up
      const turn = points.reduce((sum, [x, y], i) => sum + x * points[(i + 1) % points.length]![1] - points[(i + 1) % points.length]![0] * y, 0);
      if (points.length > 2) add('forms', (turn < 0 ? points.reverse() : points).flat());
    }
    if (forms.length > 0) return;
    for (const part of svg.querySelectorAll<SVGGeometryElement>('rect, circle, path')) {
      const r = part.getBoundingClientRect(), style = getComputedStyle(part), box = part.getScreenCTM();
      if (!shown(r) || style.visibility === 'hidden' || style.opacity === '0') continue;
      const hollow = style.fill === 'none' || clear(style.fill);
      if (part.tagName === 'circle' && hollow && box) {
        // turned, its box would be too large; the first one is the track, a part of the circle or all of it
        const size = px(part.getAttribute('r') ?? ''), scale = Math.hypot(box.a, box.b), line = px(style.strokeWidth) * scale;
        const whole = px(part.getAttribute('pathLength') ?? '') || 2 * Math.PI * size, dash = style.strokeDasharray === 'none' ? whole : px(style.strokeDasharray);
        add('rings', [round(r.left + r.width / 2 - root.left), round(r.top + r.height / 2 - root.top), round(size * scale + line / 2), round(line), Math.round((Math.atan2(box.b, box.a) * 180) / Math.PI), Math.round(Math.min(1, dash / whole) * 360)]);
        return;
      }
      if (hollow || r.width < 2 || r.height < 2) continue;
      if (part.tagName === 'rect') add('fills', at(r, 2));
      else if (part.tagName === 'path' && r.width > 60) {
        const [x, y, w, h] = at(r);
        add('areas', [x, y, w, h]);
        return;
      }
    }
  };

  /** A card's surface below its title and the separator above a row are drawn before or after their element. */
  const drawn = (el: HTMLElement, pseudo: '::before' | '::after', q: DOMRect) => {
    const style = getComputedStyle(el, pseudo);
    if (style.content === 'none' || style.position !== 'absolute' || style.opacity === '0' || px(style.width) < 30 || clear(style.backgroundColor)) return;
    const own = new DOMRect(q.left + px(style.left), q.top + px(style.top), px(style.width), px(style.height));
    if (own.height <= 1.5) add('lines', at(own).slice(0, 3) as [number, number, number]);
    else if (style.backgroundColor === card && own.height > 30) cards.push(at(own, px(style.borderTopLeftRadius)));
    else if (el instanceof HTMLButtonElement) add('fills', at(own, style.borderTopLeftRadius.endsWith('%') ? own.width / 2 : px(style.borderTopLeftRadius)));
  };

  const visit = (el: Element) => {
    if (count >= MOST_BOXES || el.matches(SKIP)) return;
    if (el instanceof SVGSVGElement) return drawing(el);
    if (!(el instanceof HTMLElement)) return;
    const style = getComputedStyle(el);
    if (style.display === 'none' || style.visibility === 'hidden' || style.opacity === '0') return;
    const q = el.getBoundingClientRect();
    // a wrapper without a size can still hold something
    if (q.width > 0 && q.height > 0 && !shown(q)) return;
    // the colours of a picture behind a card
    if (style.filter.includes('blur')) return;
    const radius = style.borderTopLeftRadius.endsWith('%') ? q.width / 2 : px(style.borderTopLeftRadius);
    if (el.matches('img, video, canvas, input, textarea')) {
      const around = el.parentElement!.getBoundingClientRect();
      // its frame can have the corners; a slider is a line in a place high enough to touch
      if (el.matches('[type="range"]')) add('fills', at(new DOMRect(q.left, q.top + q.height / 2 - 3, q.width, 6), 3));
      else if (shown(q)) add('fills', at(q, around.width <= q.width + 1 ? Math.max(radius, px(getComputedStyle(el.parentElement!).borderTopLeftRadius)) : radius));
      return;
    }
    const filled = !clear(style.backgroundColor), image = style.backgroundImage !== 'none';
    const separator = image && !filled && /^calc\(100% - ([\d.]+)px\) (?:0?\.\d+|1)px$/.exec(style.backgroundSize);
    if (separator) add('lines', [round(q.left - root.left + px(style.backgroundPositionX)), round(q.top - root.top), round(q.width - Number(separator[1]))]);
    else if ((filled || image) && shown(q)) {
      if (q.height <= 1.5) return add('lines', at(q).slice(0, 3) as [number, number, number]);
      // a card in another colour has a card's corners, a picture's place has not
      if ((style.backgroundColor === card || (q.height > 120 && radius >= 18)) && q.width > 40 && q.height > 30 && el.childElementCount > 0) {
        cards.push(at(q, radius));
      } else if (q.width > 2 && !(q.width > 200 && q.height >= 40 && q.height < 80 && radius < q.height / 3 && el.childElementCount > 0)) {
        return add('fills', at(q, radius));
      } // else the row that is chosen
    }
    if (px(style.borderTopWidth) > 0 && !clear(style.borderTopColor) && shown(q) && radius === 0) add('lines', at(q).slice(0, 3) as [number, number, number]);
    drawn(el, '::before', q);
    drawn(el, '::after', q);
    for (const child of el.childNodes) {
      if (child instanceof Text) text(child, el, px(style.fontSize));
      else if (child instanceof Element) visit(child);
    }
  };
  for (const child of page.children) visit(child);
  return { width: round(root.width), height: round(Math.min(root.height, limit - root.top)), groups: grouped(cards, found) };
}

const inside = (x: number, y: number, [left, top, width, height]: Box) => x >= left && x <= left + width && y >= top && y <= top + height;

/** Each shape goes to the card it stands on; a card on a card is part of the lower one. */
export function grouped(cards: readonly Box[], found: Omit<KeptGroup, 'card'>): KeptGroup[] {
  const empty = (card: Box | null): KeptGroup => ({ card, fills: [], rings: [], areas: [], forms: [], lines: [] });
  const groups = [...cards].sort((a, b) => b[2] * b[3] - a[2] * a[3])
    .filter((c, i, all) => !all.slice(0, i).some((larger) => inside(c[0] + c[2] / 2, c[1] + c[3] / 2, larger)))
    .map(empty);
  const rest = empty(null);
  const on = (x: number, y: number) => groups.find((g) => inside(x, y, g.card!)) ?? rest;
  for (const f of found.fills) on(f[0] + f[2] / 2, f[1] + f[3] / 2).fills.push(f);
  for (const r of found.rings) on(r[0], r[1]).rings.push(r);
  for (const a of found.areas) on(a[0] + a[2] / 2, a[1] + a[3] / 2).areas.push(a);
  for (const f of found.forms) on(f[0]!, f[1]!).forms.push(f);
  for (const l of found.lines) on(l[0] + l[2] / 2, l[1]).lines.push(l);
  return [rest, ...groups].filter((g) => g.card || g.fills.length + g.rings.length + g.areas.length + g.forms.length > 0);
}
