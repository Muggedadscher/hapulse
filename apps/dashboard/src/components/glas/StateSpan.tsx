/**
 * [fork] A word or a symbol that shows a state: when the state changes, the new one fades in instead of standing there at
 * once, as in the native app (`hpStateFade`). With `icon` only the symbol inside fades and the span keeps its surface,
 * whose colour glides by its own CSS transition. Runs as a Web Animation: a CSS one would start again for every row that
 * a new order moves in the document.
 */

import React, { useLayoutEffect, useRef } from 'react';
import { play, reducedMotion } from './sheet/sheetMotion';

/** Fades the element (or its first child) in whenever `on` changes, not when it first shows. */
export function useStateFade<T extends HTMLElement>(on: React.Key | boolean | null | undefined, child = false): React.RefObject<T | null> {
  const ref = useRef<T>(null);
  const shown = useRef(on);
  useLayoutEffect(() => {
    if (shown.current === on) return;
    shown.current = on;
    const el = child ? ref.current?.firstElementChild : ref.current;
    if (el && !reducedMotion()) play(el, [{ opacity: 0 }, { opacity: 1 }], { duration: 250, easing: 'ease' });
  }, [on, child]);
  return ref;
}

interface StateSpanProps extends React.HTMLAttributes<HTMLSpanElement> {
  /** The state; a change of it fades. */
  on: React.Key | boolean | null | undefined;
  icon?: boolean | undefined;
}

export function StateSpan({ on, icon = false, ...rest }: StateSpanProps) {
  return <span ref={useStateFade<HTMLSpanElement>(on, icon)} {...rest} />;
}
