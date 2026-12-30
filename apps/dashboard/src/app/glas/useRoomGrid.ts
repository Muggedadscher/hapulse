/**
 * [fork] A room's titles and tiles on a wide screen, placed by lib/roomGrid.ts: every row reaches both edges, neighbours
 * end on one line. In the document they stay in their sections, whose boxes are gone (`display: contents`,
 * styles/glas/room.css); each title and tile gets its place from here. A tile fills its row by its smallest height, so one
 * that grows still tells the ResizeObserver. On the phone and in edit mode the page's plain grids apply.
 */
import { useLayoutEffect, useRef, type RefObject } from 'react';
import { placeRoom } from '../../lib/roomGrid';
import type { RoomFrame, RoomItem } from '../../lib/roomGrid';

const PLACE = ['left', 'top', 'width', 'min-height'] as const;

/** What an element of a section is for the grid. */
function itemOf(el: HTMLElement, section: string): RoomItem {
  if (el.classList.contains('nvr-room-cams')) return el.querySelectorAll('.nvr-camtile').length > 1 ? 'broad' : 'card';
  if (el.classList.contains('heating-card') || el.querySelector('.camera-card')) return 'card';
  return section === 'climate' || section === 'cover' ? 'wide' : 'tile';
}

class RoomLayout {
  private readonly ro = new ResizeObserver((entries) => {
    // what this layout itself has set is no news
    const news = entries.filter(({ target }) => target === this.grid ? this.grid.clientWidth !== this.width : (target as HTMLElement).offsetHeight !== this.placed.get(target));
    if (!news.length) return;
    this.known.clear();
    // not inside the callback: the page's height would change under other observers
    cancelAnimationFrame(this.frame);
    this.frame = requestAnimationFrame(() => this.layout());
  });
  private readonly mo = new MutationObserver(() => this.again());
  /** Every item's height at a width; all are measured together, so a width costs one layout. */
  private readonly known = new Map<number, number[]>();
  private readonly placed = new WeakMap<Element, number>();
  private items: HTMLElement[] = [];
  private width = -1;
  private frame = 0;

  constructor(
    private readonly grid: HTMLElement,
    private readonly wide: MediaQueryList,
  ) {
    this.wide.addEventListener('change', this.again);
    this.again();
  }

  readonly again = () => {
    this.known.clear();
    this.layout();
  };

  private sections(): { head: HTMLElement; items: HTMLElement[]; key: string }[] {
    return Array.from(this.grid.querySelectorAll<HTMLElement>('.room-page__section')).flatMap((el) => {
      const [head, content] = Array.from(el.children) as HTMLElement[];
      if (!head) return [];
      const items = !content ? [] : content.matches('.nvr-room-cams, .nvr-muted') ? [content] : (Array.from(content.children) as HTMLElement[]);
      return [{ head, items, key: el.dataset.section ?? '' }];
    });
  }

  private heights(width: number): number[] {
    const at = Math.floor(width);
    let all = this.known.get(at);
    if (!all) {
      for (const el of this.items) el.style.width = `${width}px`;
      all = this.items.map((el) => el.offsetHeight);
      this.known.set(at, all);
    }
    return all;
  }

  layout(): void {
    this.ro.disconnect();
    this.mo.disconnect();
    const { grid } = this;
    this.width = grid.clientWidth;
    this.ro.observe(grid);
    this.mo.observe(grid, { childList: true });
    if (!this.wide.matches || this.width < 480) return this.clear();
    grid.setAttribute('data-g-room', '');
    const sections = this.sections();
    this.items = sections.flatMap((s) => s.items);
    for (const el of this.items) el.style.removeProperty('min-height');
    let n = 0;
    const first = sections.map((s) => (n += s.items.length) - s.items.length);
    const boxes = sections.map((s) => ({ head: s.head.offsetHeight, items: s.items.map((el) => itemOf(el, s.key)) }));
    const { sections: at, height } = placeRoom(boxes, this.width, (s, i, width) => this.heights(width)[first[s]! + i]!);
    sections.forEach((s, k) => {
      this.put(s.head, at[k]!.head);
      s.items.forEach((el, i) => this.put(el, at[k]!.items[i]!, boxes[k]!.items[i] === 'tile' || boxes[k]!.items[i] === 'wide'));
      for (const box of [s.head.parentElement!, s.head.nextElementSibling]) if (box && !s.items.includes(box as HTMLElement)) this.mo.observe(box, { childList: true });
    });
    grid.style.height = `${Math.ceil(height)}px`;
    for (const el of this.items) this.placed.set(el, el.offsetHeight);
    for (const el of this.items) this.ro.observe(el);
  }

  private put(el: HTMLElement, frame: RoomFrame, fill = false): void {
    const { style } = el;
    style.left = `${frame.x}px`;
    style.top = `${frame.y}px`;
    style.width = `${frame.width}px`;
    if (fill) style.minHeight = `${frame.height}px`;
  }

  private clear(): void {
    if (!this.grid.hasAttribute('data-g-room')) return;
    this.grid.removeAttribute('data-g-room');
    this.grid.style.removeProperty('height');
    for (const { head, items } of this.sections()) for (const el of [head, ...items]) for (const name of PLACE) el.style.removeProperty(name);
  }

  stop(): void {
    cancelAnimationFrame(this.frame);
    this.ro.disconnect();
    this.mo.disconnect();
    this.wide.removeEventListener('change', this.again);
    this.clear();
  }
}

/** `deps[0]` changed: another room; the others: its sections or tiles did. */
export function useRoomGrid(root: RefObject<HTMLElement | null>, on: boolean, deps: unknown[]): void {
  const running = useRef<RoomLayout | null>(null);
  useLayoutEffect(() => {
    const grid = root.current?.querySelector<HTMLElement>('.overview-grid');
    if (!on || !grid) return undefined;
    const layout = new RoomLayout(grid, window.matchMedia('(min-width: 632px)'));
    running.current = layout;
    return () => {
      running.current = null;
      layout.stop();
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [root, on, deps[0]]);
  useLayoutEffect(() => {
    running.current?.again();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, deps.slice(1));
}
