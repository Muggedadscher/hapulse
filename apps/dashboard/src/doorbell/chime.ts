/**
 * [fork] The doorbell chime: a two-tone "ding-dong" made with Web Audio (no sound file, nothing to license).
 *
 * Browsers (Safari on iPhone and iPad above all) only play sound after the person has touched the page. `armChime`
 * listens for the first tap or key press and unlocks the audio context then; until that happened `chimeUnlocked()`
 * is false and the window shows "Ton einschalten". A wall tablet needs that one tap after every reload, unless its browser
 * allows sound without one (Fully Kiosk): then the first ring starts the context (`playChime`).
 */

import { doorbellGongGain } from '@hapulse/core';
import type { DoorbellConfig } from '@hapulse/core';

/** How loud this device plays the gong for a doorbell, 0 = not at all (the admin's choice under Settings → Klingel). */
export function doorbellGain(d: Pick<DoorbellConfig, 'wallSound' | 'wallVolume' | 'otherSound'>, wallDisplay: boolean): number {
  if (wallDisplay) return d.wallSound ? doorbellGongGain(d.wallVolume) : 0;
  return d.otherSound ? 1 : 0;
}

type Ctx = AudioContext;
let ctx: Ctx | null = null;
let unlocked = false;
const listeners = new Set<() => void>();

function audioContext(): Ctx | null {
  if (ctx) return ctx;
  const C = (window as unknown as { AudioContext?: typeof AudioContext; webkitAudioContext?: typeof AudioContext }).AudioContext
    ?? (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext;
  if (!C) return null;
  try {
    ctx = new C();
  } catch {
    ctx = null;
  }
  return ctx;
}

function setUnlocked(v: boolean): void {
  if (unlocked === v) return;
  unlocked = v;
  for (const l of listeners) l();
}

/** Unlock now (call inside a tap). */
export function unlockChime(): void {
  const c = audioContext();
  if (!c) return;
  // a silent tick inside the gesture is what WebKit needs to count the context as started
  try {
    const g = c.createGain();
    g.gain.value = 0;
    g.connect(c.destination);
    const o = c.createOscillator();
    o.connect(g);
    o.start();
    o.stop(c.currentTime + 0.01);
  } catch {
    /* ignore */
  }
  void c.resume().then(() => setUnlocked(c.state === 'running')).catch(() => {});
}

let armed = false;
/** Unlock on the first tap or key press of the page. Idempotent. */
export function armChime(): void {
  if (armed || typeof window === 'undefined') return;
  armed = true;
  const once = () => {
    unlockChime();
    if (unlocked) {
      window.removeEventListener('pointerdown', once, true);
      window.removeEventListener('keydown', once, true);
    }
  };
  window.addEventListener('pointerdown', once, true);
  window.addEventListener('keydown', once, true);
}

export function chimeUnlocked(): boolean {
  return unlocked && ctx?.state === 'running';
}

export function subscribeChime(l: () => void): () => void {
  listeners.add(l);
  return () => listeners.delete(l);
}

/** A ring may sound up to this long after it: a tap soon after the ring still brings the chime, a late one does not. */
const LATE_MS = 3000;

/**
 * Play "ding-dong" once. A browser that allows sound without a tap (Fully Kiosk with "Autoplay Audio" on) starts the
 * audio context only now and then plays at once; elsewhere `resume` waits for the first tap.
 */
export function playChime(gain = 1): void {
  const c = audioContext();
  if (!c || !(gain > 0)) return;
  if (c.state === 'running') {
    setUnlocked(true); // Fully's context runs from the start: no "tap once" hint then
    dingDong(c, gain);
    return;
  }
  const asked = Date.now();
  void c
    .resume()
    .then(() => {
      setUnlocked(c.state === 'running');
      if (c.state === 'running' && Date.now() - asked < LATE_MS) dingDong(c, gain);
    })
    .catch(() => {});
}

/** `gain` 0–1 scales the whole gong (core `doorbellGongGain`: the admin's volume for wall displays). */
function dingDong(c: Ctx, gain: number): void {
  const out = c.createGain();
  out.gain.value = Math.min(1, Math.max(0, gain));
  out.connect(c.destination);
  const tone = (freq: number, start: number, dur: number) => {
    const o = c.createOscillator();
    const g = c.createGain();
    o.type = 'sine';
    o.frequency.value = freq;
    // a soft bell: quick attack, long decay; plus a quiet octave for brightness
    g.gain.setValueAtTime(0.0001, start);
    g.gain.exponentialRampToValueAtTime(0.5, start + 0.02);
    g.gain.exponentialRampToValueAtTime(0.0001, start + dur);
    o.connect(g).connect(out);
    o.start(start);
    o.stop(start + dur + 0.05);
    const o2 = c.createOscillator();
    const g2 = c.createGain();
    o2.type = 'sine';
    o2.frequency.value = freq * 2;
    g2.gain.setValueAtTime(0.0001, start);
    g2.gain.exponentialRampToValueAtTime(0.12, start + 0.02);
    g2.gain.exponentialRampToValueAtTime(0.0001, start + dur * 0.6);
    o2.connect(g2).connect(out);
    o2.start(start);
    o2.stop(start + dur + 0.05);
  };
  const t = c.currentTime + 0.02;
  tone(659.25, t, 1.1); // E5
  tone(523.25, t + 0.55, 1.6); // C5
}
