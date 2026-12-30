import { readFileSync, readdirSync } from 'node:fs';
import { LOCALES } from '@hapulse/core';
import { describe, expect, it } from 'vitest';
import { NOTE_KINDS, TTL, type Note } from '../src/note.js';
import { MAX_PAYLOAD, buildPayload } from '../src/payload.js';
import { DEFAULT_PREFS, sanitizePrefs, wants } from '../src/prefs.js';
import { hasText, localeOf, renderText } from '../src/text.js';
import { NOW } from './helpers.js';

const TZ = 'Europe/Berlin';
const DEV = { locale: 'de-DE', critical: false };
const ring: Note = {
  id: 'ring-1',
  kind: 'ring',
  level: 'time-sensitive',
  title: { key: 'push.plain', vars: { text: 'Klingel Haustür' } },
  body: { key: 'push.ring.body' },
  data: { at: NOW, cameraId: '33', replyEntity: 'select.a', replies: ['Eins', 'Zwei', 'Drei'] },
  picture: { type: 'snapshot', cameraId: '33', live: true },
  ttlSec: TTL.ring,
};
const smoke: Note = { ...ring, id: 'smoke-1', kind: 'smoke', level: 'critical', title: { key: 'push.smoke.title' }, body: { key: 'push.smoke.body', vars: { name: 'Melder' } }, data: { at: NOW }, picture: undefined };
const URL_ = 'https://haus.example.org/push/api/picture/x';

describe('texts', () => {
  it('every key used in the source is there in all languages', () => {
    const src = new URL('../src/', import.meta.url);
    const code = readdirSync(src).map((f) => readFileSync(new URL(f, src), 'utf8')).join('\n');
    const fixed = [...code.matchAll(/'(push\.[a-zA-Z.]+)'/g)].map((m) => m[1]!);
    const kinds = ['smoke', 'gas', 'leak', 'alarm'].flatMap((k) => ['title', 'room', 'body'].map((p) => `push.${k}.${p}`));
    const rain = ['rain', 'snow', 'hail', 'thunder'].map((k) => `push.rain.${k}`);
    expect(fixed.length).toBeGreaterThan(15);
    expect([...fixed, ...kinds, ...rain].filter((k) => !hasText(k))).toEqual([]);
  });

  it('writes times the way each language does', () => {
    const at = Date.parse('2026-12-22T16:00:00Z');
    const t = { key: 'push.rain.rain', vars: { count: 2, time: { hour: at } } };
    expect(renderText(t, 'de-DE', TZ)).toBe('Regen ab 17 Uhr, 2 Fenster offen');
    expect(renderText(t, 'en-US', TZ).replace(/\s/g, ' ')).toBe('Rain from 5 PM, 2 windows open');
    expect(renderText(t, 'en-GB', TZ)).toBe('Rain from 17:00, 2 windows open');
    expect(renderText({ ...t, vars: { ...t.vars, count: 1 } }, 'de', TZ)).toBe('Regen ab 17 Uhr, 1 Fenster offen');
    expect(renderText({ ...t, vars: { count: 2, time: { hour: at + 30 * 60_000 } } }, 'de', TZ)).toContain('17:30');
  });

  it('falls back to English and leaves no placeholder in any language', () => {
    expect(localeOf('nl-NL')).toBe('en');
    expect(localeOf(undefined)).toBe('en');
    for (const l of LOCALES) {
      const text = renderText({ key: 'push.ring.openedBy', vars: { name: 'Paul', time: { time: NOW } } }, l, TZ);
      expect(text).toContain('Paul');
      expect(text).not.toMatch(/[{}]/);
    }
  });
});

describe('payload', () => {
  it('a ring: gong, picture address, two replies', () => {
    const p = buildPayload(ring, DEV, sanitizePrefs({}), URL_, TZ);
    expect(p.aps).toMatchObject({ alert: { title: 'Klingel Haustür', body: 'Es klingelt.' }, category: 'ring', sound: 'gong.caf', 'interruption-level': 'time-sensitive', 'mutable-content': 1 });
    expect(p.hp).toMatchObject({ picture: URL_, live: true, replies: ['Eins', 'Zwei'], replyEntity: 'select.a', noPicture: 'Es klingelt. Das Bild ist gerade nicht erreichbar.' });
  });

  it('follows the person’s choices', () => {
    const p = buildPayload(ring, DEV, sanitizePrefs({ ringPicture: false, ringSound: 'off', ringRepliesOff: ['Eins', 'Zwei', 'Drei'] }), URL_, TZ);
    expect(p.aps).not.toHaveProperty('sound');
    expect(p.aps).not.toHaveProperty('mutable-content');
    expect(p.hp).not.toHaveProperty('picture');
    expect(p.hp).not.toHaveProperty('replies');
    expect(p.hp).not.toHaveProperty('replyEntity');
  });

  it('critical only where the device may; an update is silent and has its own buttons', () => {
    expect(buildPayload(smoke, DEV, DEFAULT_PREFS, null, TZ).aps).toMatchObject({ 'interruption-level': 'time-sensitive', sound: 'alarm.caf' });
    expect(buildPayload(smoke, { ...DEV, critical: true }, DEFAULT_PREFS, null, TZ).aps).toMatchObject({ 'interruption-level': 'critical', sound: { critical: 1, name: 'alarm.caf', volume: 1 } });
    const over = buildPayload({ ...smoke, level: 'passive', data: { at: NOW, done: true } }, DEV, DEFAULT_PREFS, null, TZ);
    expect(over.aps).toMatchObject({ category: 'smoke-done', 'interruption-level': 'passive' });
    expect(over.aps).not.toHaveProperty('sound');
  });

  it('never gets too big for Apple', () => {
    const long = 'Ä'.repeat(200);
    const n: Note = { ...ring, title: { key: 'push.plain', vars: { text: long.repeat(10) } }, body: { key: 'push.plain', vars: { text: long.repeat(20) } }, data: { at: NOW, dry: Array(50).fill(long), windows: Array(50).fill(long), replyEntity: 'select.a', replies: [long.repeat(5), long.repeat(5)] } };
    const p = buildPayload(n, DEV, DEFAULT_PREFS, URL_, TZ);
    expect(Buffer.byteLength(JSON.stringify(p))).toBeLessThanOrEqual(MAX_PAYLOAD);
    expect((p.aps.alert as { title: string }).title).toMatch(/…$/);
  });
});

describe('choices', () => {
  it('nobody can switch off a danger or a message of the family', () => {
    const off = sanitizePrefs({ ring: false, rain: false, waste: false, person: false, faults: false, smoke: false, leak: false, alarm: false });
    expect(NOTE_KINDS.filter((k) => wants(off, k))).toEqual(['smoke', 'gas', 'leak', 'alarm', 'message', 'test']);
  });
  it('changes only what is sent and ignores nonsense', () => {
    const base = sanitizePrefs({ rain: false, ringSound: 'standard' });
    expect(sanitizePrefs({ person: true, ringSound: 'loud', waste: 'no', ringRepliesOff: [1, 'A', 'A'] }, base)).toEqual({ ...DEFAULT_PREFS, rain: false, person: true, ringSound: 'standard', ringRepliesOff: ['A'] });
    expect(sanitizePrefs(null)).toEqual(DEFAULT_PREFS);
  });
});
