/**
 * [fork] A page that loads stands there in grey as it looked when it was last open on this device (lib/pageMemory.ts), else
 * in its general shapes (`children`). `PageMemory` keeps each page once it is finished. In the native app: PageMemory.swift.
 */
import { useEffect, useLayoutEffect, useRef, useState, type ReactNode } from 'react';
import { useLocation } from 'react-router';
import { GREY_AREA } from '../components/glas/Grey';
import { columnOf, keepPage, keptPage, outline, type KeptPage } from '../lib/pageMemory';
import { useConnectionStore } from '../stores/connectionStore';
import { useUIStore } from '../stores/uiStore';
import { readShapes } from './glas/pageShapes';

export const pageKey = (pathname: string) => pathname.replace(/\/+$/, '') || '/';

/** Where it stands on the page, not where it is while the page still rises (`.stagger-rise`). */
function placeIn(page: HTMLElement, el: HTMLElement): [number, number] {
  let x = 0, y = 0;
  for (let at: HTMLElement | null = el; at && at !== page; at = at.offsetParent as HTMLElement | null) {
    if (!page.contains(at)) return [x - page.offsetLeft, y - page.offsetTop];
    x += at.offsetLeft;
    y += at.offsetTop;
  }
  return [x, y];
}

/** What a scroll bar takes from the page's width: 0 where it lies over the page (phones, most Macs), 15 px on Windows. */
function barWidth(): number {
  const box = document.createElement('div');
  box.style.cssText = 'position:absolute;visibility:hidden;width:50px;height:50px;overflow:scroll';
  document.body.append(box);
  const width = box.offsetWidth - box.clientWidth;
  box.remove();
  return width;
}

/** `column`: of a page whose columns scroll on their own, each draws what stands in it. */
export function Kept({ path, children, column }: { path: string; children: ReactNode; column?: boolean }) {
  const demo = useConnectionStore((s) => s.demo);
  const ref = useRef<HTMLDivElement>(null);
  const [kept, setKept] = useState<{ page: KeptPage | undefined; x: number; y: number; width: number } | null>(null);
  // before the first paint; again when the window turns or the page's head grows
  useLayoutEffect(() => {
    const page = ref.current?.closest<HTMLElement>('.page');
    if (!page) return undefined;
    const bar = barWidth();
    let last = '';
    const look = () => {
      if (!ref.current) return;
      const width = page.getBoundingClientRect().width, [x, y] = placeIn(page, ref.current);
      if (last === (last = [width, x, y].join())) return;
      setKept({ page: keptPage(pageKey(path), width, demo, bar), x, y, width: ref.current.offsetWidth });
    };
    look();
    const watch = new ResizeObserver(look);
    watch.observe(page);
    return () => watch.disconnect();
  }, [path, demo]);
  return (
    <div ref={ref} className={kept?.page ? 'g-kept' : undefined} style={kept?.page && { height: Math.max(0, kept.page.height - kept.y) }}>
      {kept?.page ? <Shapes page={column ? columnOf(kept.page, kept.x, kept.width) : kept.page} x={kept.x} y={kept.y} /> : kept && children}
    </div>
  );
}

function Shapes({ page, x, y }: { page: KeptPage; x: number; y: number }) {
  return page.groups.map((g, i) => {
    const [left, top, width, height, radius] = g.card ?? [0, 0, page.width, page.height, 0];
    return (
      <div key={i} className={g.card ? 'g-kept__card' : 'g-kept__rest'} style={{ left: left - x, top: top - y, width, height, borderRadius: radius }}>
        {g.lines.map(([lx, ly, wide], k) => <i key={k} style={{ left: lx - left, top: ly - top, width: wide }} />)}
        <span className="g-grey" style={{ clipPath: `path("${outline(g, GREY_AREA, [left, top])}")` }} />
      </div>
    );
  });
}

/** The pages with a grey page of their own (Sentinel's) are not kept. */
const OWN = /^\/(nvr|assistant|onboarding)(\/|$)/;
/** Something on the page still loads. */
const WAITS = '[data-page-waiting], .g-grey, [data-g-wait], .g-start, [aria-busy="true"]';
/** By then the cards have grown and the columns stand (useLevelGrid). */
const SETTLED_MS = 2500;
const AGAIN_MS = 1500;
const TRIES = 20;

/** Keeps how the open page looks, once per visit and width. */
export function PageMemory() {
  const { pathname } = useLocation();
  const demo = useConnectionStore((s) => s.demo);
  const editMode = useUIStore((s) => s.editMode);
  const [width, setWidth] = useState(() => window.innerWidth);
  useEffect(() => {
    const resized = () => setWidth(window.innerWidth);
    window.addEventListener('resize', resized);
    return () => window.removeEventListener('resize', resized);
  }, []);
  useEffect(() => {
    if (editMode || OWN.test(pathname)) return undefined;
    let tries = 0, timer = 0, gone = false;
    const look = () => {
      const page = document.querySelector<HTMLElement>('.app-main .page');
      // something typed into a search field: not the page as it opens
      const filtered = page && [...page.querySelectorAll<HTMLInputElement>('input[type="search"], input[type="text"]')].some((field) => field.value !== '');
      if (page && !filtered && !page.querySelector(WAITS)) {
        const title = pageKey(pathname).split('/').length > 2 ? page.querySelector('.g-set-sub__title')?.textContent?.trim() : undefined;
        keepPage(pageKey(pathname), readShapes(page), title || undefined, demo);
      } else if (++tries < TRIES) timer = window.setTimeout(look, AGAIN_MS);
    };
    // not while somebody scrolls or something moves; Safari has no idle callback
    const idle = () => (window.requestIdleCallback ? window.requestIdleCallback(() => !gone && look(), { timeout: 2000 }) : look());
    timer = window.setTimeout(idle, SETTLED_MS);
    return () => {
      gone = true;
      window.clearTimeout(timer);
    };
  }, [pathname, demo, editMode, width]);
  return null;
}
