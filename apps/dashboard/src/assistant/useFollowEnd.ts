/**
 * [fork] Keeps the end of the chat in view while an answer is written (the page scrolls on the window): it glides there, as
 * in the native app; when the page opens and with reduced motion it stands there at once. Whoever scrolls up reads in
 * peace: it follows again from the end on or with the next message.
 */

import { useEffect, useLayoutEffect, useRef } from 'react';
import { reducedMotion } from '../components/glas/sheet/sheetMotion';

/** This close to the end counts as standing at it. */
const NEAR = 40;

const end = () => document.documentElement.scrollHeight - window.innerHeight;
/** Returns nothing on purpose: newer browsers give a promise back, which an effect must not return. */
function scrollTo(top: number): void {
  void window.scrollTo({ top, behavior: 'instant' });
}

/** Where a glide of `ms` more stands: a constant share of what is left, at least a pixel. */
export function glideStep(at: number, to: number, ms: number): number {
  const left = to - at;
  if (Math.abs(left) <= 1) return to;
  const step = left * (1 - Math.exp(-ms / 90));
  return at + Math.sign(left) * Math.max(1, Math.abs(step));
}

/** `count`: messages in the chat; `growth`: changes with the text of the last one. */
export function useFollowEnd(count: number, growth: string): void {
  const follows = useRef(true);
  const shown = useRef<number | null>(null);
  const frame = useRef(0);

  useEffect(() => {
    const byHand = () => {
      follows.current = false;
      cancelAnimationFrame(frame.current);
      frame.current = 0;
    };
    const scrolled = () => {
      if (!frame.current && end() - window.scrollY < NEAR) follows.current = true;
    };
    window.addEventListener('wheel', byHand, { passive: true });
    window.addEventListener('touchmove', byHand, { passive: true });
    window.addEventListener('scroll', scrolled, { passive: true });
    return () => {
      byHand();
      window.removeEventListener('wheel', byHand);
      window.removeEventListener('touchmove', byHand);
      window.removeEventListener('scroll', scrolled);
      follows.current = true;
    };
  }, []);

  useLayoutEffect(() => {
    const opened = shown.current === null;
    if (count !== shown.current) follows.current = true;
    shown.current = count;
    if (count === 0 || !follows.current) return;
    if (opened || reducedMotion()) {
      scrollTo(end());
      return;
    }
    if (frame.current) return; // on its way, it reads the end afresh in every frame
    let last = 0;
    frame.current = requestAnimationFrame(function step(now) {
      const to = end();
      const at = glideStep(window.scrollY, to, last ? Math.min(64, now - last) : 16);
      last = now;
      scrollTo(at);
      frame.current = at === to ? 0 : requestAnimationFrame(step);
    });
  }, [count, growth]);
}
