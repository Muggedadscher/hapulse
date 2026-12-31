/**
 * [fork] Rows or cards that change their place, come or go: the others move along instead of jumping, as in the native
 * app (`hpRowsMove`). It draws nothing; it stands anywhere beside the list and gets the list's element and `order`, a text
 * that changes with the rows (their ids). The places before the change are read right before React changes the document
 * (`getSnapshotBeforeUpdate`), so nothing is measured while nothing changes. Still with reduced motion.
 */

import React from 'react';
import { play, reducedMotion, spring } from './sheet/sheetMotion';

export interface RowsMotionProps {
  /** What holds the rows (its children), or an element around it together with `within`. */
  of: React.RefObject<HTMLElement | null>;
  within?: string | undefined;
  /** The rows in their order, e.g. the ids joined. */
  order: string;
  /** The list's height glides too, so what stands below it moves along. Off for a page's grid of cards. `sheet`: in a window
   *  that glides to its new height itself (useGlasSheet), at the same pace, so rows and window move as one. */
  height?: boolean | 'sheet' | undefined;
  /** New rows fade in. Off where they come with an animation of their own. */
  fade?: boolean | undefined;
  /** Nothing moves (edit mode has its own movement). */
  off?: boolean | undefined;
}

interface Before {
  el: HTMLElement;
  places: Map<Element, { x: number; y: number }>;
  height: string;
}

const MOVE_MS = 500;

/** The rows' places in their list, also in the middle of a movement. */
function placesIn(el: HTMLElement): Before['places'] {
  const box = el.getBoundingClientRect();
  return new Map(
    [...el.children].map((row) => {
      const r = row.getBoundingClientRect();
      return [row, { x: r.left - box.left, y: r.top - box.top }];
    }),
  );
}

export class RowsMotion extends React.Component<RowsMotionProps> {
  private running: (Animation | null)[] = [];
  private gone = false;

  private list(): HTMLElement | null {
    const { of, within } = this.props;
    return within ? (of.current?.querySelector<HTMLElement>(within) ?? null) : of.current;
  }

  override getSnapshotBeforeUpdate(prev: RowsMotionProps): Before | null {
    if (prev.order === this.props.order || prev.off || this.props.off || reducedMotion()) return null;
    const el = this.list();
    if (!el || el.childElementCount === 0) return null;
    return { el, places: placesIn(el), height: getComputedStyle(el).height };
  }

  override componentDidUpdate(_p: RowsMotionProps, _s: unknown, before: Before | null): void {
    // after the page's columns have placed the cards (it listens to the document in a microtask of its own)
    if (before) queueMicrotask(() => this.move(before));
  }

  override componentDidMount(): void {
    this.gone = false;
  }

  override componentWillUnmount(): void {
    this.gone = true;
    this.stop();
  }

  private stop(): void {
    for (const a of this.running) a?.cancel();
    this.running = [];
  }

  private move({ el, places, height }: Before): void {
    if (this.gone || !el.isConnected || this.list() !== el) return;
    this.stop();
    const now = placesIn(el);
    const to = getComputedStyle(el).height;
    const { height: glides = true, fade = true } = this.props;
    const timing: KeyframeAnimationOptions =
      glides === 'sheet' ? { duration: 350, easing: spring('snappy') } : { duration: MOVE_MS, easing: spring('smooth') };
    for (const [row, at] of now) {
      const from = places.get(row);
      if (!from) {
        if (fade) this.running.push(play(row, [{ opacity: 0 }, { opacity: 1 }], { duration: 250, easing: 'ease' }));
        continue;
      }
      const dx = from.x - at.x;
      const dy = from.y - at.y;
      if (Math.abs(dx) < 1 && Math.abs(dy) < 1) continue;
      this.running.push(play(row, [{ transform: `translate(${dx}px, ${dy}px)` }, { transform: 'none' }], timing));
    }
    if (glides === true && Math.abs(parseFloat(height) - parseFloat(to)) >= 1) {
      this.running.push(play(el, [{ height, overflowY: 'clip' }, { height: to, overflowY: 'clip' }], timing));
    }
  }

  override render(): null {
    return null;
  }
}
