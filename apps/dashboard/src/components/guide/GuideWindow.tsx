/**
 * [fork] Holds the pages of a guided setup over the whole app, as the native app's full-screen cover does. In the stack of
 * the Glas windows (`sheetHost.ts`), so that Esc, the scroll lock and "is a window open?" work as for every other one.
 */

import { useCallback, useLayoutEffect, useRef, useState, type ReactNode } from 'react';
import { createPortal } from 'react-dom';
import { addWindow, batches, newWindowId, removeWindow } from '../glas/sheet/sheetHost';
import { play, reducedMotion, REDUCED_MS, spring } from '../glas/sheet/sheetMotion';

export interface GuideWindowProps {
  labelledBy: string;
  onClose: () => void;
  /** `leave` lets the window go down before it closes */
  children: (leave: () => void) => ReactNode;
}

export function GuideWindow({ labelledBy, onClose, children }: GuideWindowProps) {
  const [id] = useState(newWindowId);
  const ref = useRef<HTMLDivElement>(null);
  const close = useRef(onClose);
  close.current = onClose;
  const leaving = useRef(false);

  const move = useCallback((out: boolean) => {
    const el = ref.current;
    if (!el) return null;
    const reduce = reducedMotion();
    const away = reduce || window.innerWidth >= 900 ? { opacity: 0 } : { transform: 'translateY(100%)' };
    const here = reduce || window.innerWidth >= 900 ? { opacity: 1 } : { transform: 'none' };
    return play(el, out ? [here, away] : [away, here], {
      duration: reduce ? REDUCED_MS : out ? 300 : 500, easing: reduce ? 'ease' : spring('smooth'), fill: out ? 'forwards' : 'none',
    });
  }, []);

  const leave = useCallback(() => {
    if (leaving.current) return;
    leaving.current = true;
    const going = move(true);
    const gone = () => close.current();
    if (going) going.finished.then(gone, gone);
    else gone();
  }, [move]);

  useLayoutEffect(() => {
    const el = ref.current;
    if (!el) return undefined;
    const before = document.activeElement instanceof HTMLElement ? document.activeElement : null;
    addWindow({ id, kind: 'modal', batch: batches.now(), depth: 0 }, { backdrop: el, panel: el, close: leave });
    move(false);
    el.focus({ preventScroll: true });
    return () => {
      removeWindow(id);
      queueMicrotask(() => {
        if (!el.isConnected && before?.isConnected && !before.closest('[inert]')) before.focus({ preventScroll: true });
      });
    };
  }, [id, leave, move]);

  return createPortal(
    <div className="guide-window" role="dialog" aria-modal="true" aria-labelledby={labelledBy} tabIndex={-1} ref={ref}>
      {children(leave)}
    </div>,
    document.body,
  );
}
