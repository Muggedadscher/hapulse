// [fork] the words of the scenes page (components/scenes/sceneText.ts), as the native app has them
import { describe, expect, it } from 'vitest';
import type { HassEntity } from '@hapulse/core';
import { sceneHaName, sceneNameInRoom, sceneTimeText } from '../src/components/scenes/sceneText';

const scene = (name?: string): HassEntity =>
  ({ entity_id: 'scene.kueche_kochen', state: 'unknown', attributes: name ? { friendly_name: name } : {} }) as unknown as HassEntity;
const t = ((key: string, p?: { count: number }) => (p ? `${key}:${p.count}` : key)) as unknown as Parameters<typeof sceneTimeText>[0];

describe('scene names', () => {
  it('fall back to the entity id', () => {
    expect(sceneHaName(scene())).toBe('kueche kochen');
  });
  it('drop the room next to it, an own name stays whole', () => {
    expect(sceneNameInRoom(scene('Küche Kochen'), undefined, 'Küche')).toBe('Kochen');
    expect(sceneNameInRoom(scene('Küche'), undefined, 'Küche')).toBe('Küche');
    expect(sceneNameInRoom(scene('Küche Kochen'), 'Küche hell', 'Küche')).toBe('Küche hell');
    expect(sceneNameInRoom(scene('Küche Kochen'), undefined, null)).toBe('Küche Kochen');
  });
});

describe('sceneTimeText', () => {
  const now = Date.parse('2026-12-24T12:00:00Z');
  const ago = (ms: number) => sceneTimeText(t, 'de-DE', now - ms, now);
  const h = 3600_000;
  it('counts minutes, hours and days, after a week it names the date', () => {
    expect(sceneTimeText(t, 'de-DE', null, now)).toBe('scenes.time.never');
    expect(ago(-5000)).toBe('scenes.time.justNow'); // a clock that runs ahead
    expect(ago(59_999)).toBe('scenes.time.justNow');
    expect(ago(60_000)).toBe('scenes.time.minutesAgo:1');
    expect(ago(h)).toBe('scenes.time.hoursAgo:1');
    expect(ago(24 * h)).toBe('scenes.time.yesterday');
    expect(ago(48 * h)).toBe('scenes.time.daysAgo:2');
    expect(ago(7 * 24 * h)).toBe('17. Dezember 2026');
  });
});
