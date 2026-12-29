/**
 * [fork] Marks an element (`data-g-seen`) once it has been scrolled into view: its chart grows or draws itself then and not
 * already when the page opens (styles/glas/state.css, as in the native app). Used as `ref={seen}`, so an element that
 * comes later or anew is watched as well. Without the browser's observer at once.
 */

/** A third of it, or a good piece of something high. */
const enough = (e: IntersectionObserverEntry) => e.isIntersecting && (e.intersectionRatio >= 0.3 || e.intersectionRect.height >= 200);

export function seen(el: Element | null): (() => void) | undefined {
  if (!el) return undefined;
  const mark = () => el.setAttribute('data-g-seen', '');
  if (typeof IntersectionObserver === 'undefined') {
    mark();
    return undefined;
  }
  const io = new IntersectionObserver(
    (entries) => {
      if (!entries.some(enough)) return;
      mark();
      io.disconnect();
    },
    { threshold: [0, 0.1, 0.2, 0.3] },
  );
  io.observe(el);
  return () => io.disconnect();
}
