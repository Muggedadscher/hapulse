import { mkdtempSync, readFileSync, statSync, writeFileSync, readdirSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { beforeEach, describe, expect, it } from 'vitest';
import type { Note } from '../src/note.js';
import { LIVE_MS, MAX_PICTURES, PICTURE_TTL_MS, Pictures } from '../src/pictures.js';
import { Post } from '../src/post.js';
import { DEVICE_EXPIRES_MS, MAX_DEVICES_PER_USER, Store } from '../src/store.js';
import { sanitizePrefs } from '../src/prefs.js';
import { FakeApns, MIN, NOW, device } from './helpers.js';

const note = (over: Partial<Note> = {}): Note => ({
  id: 'n-1', kind: 'ring', level: 'time-sensitive', title: { key: 'push.plain', vars: { text: 'Klingel' } }, body: { key: 'push.ring.body' },
  data: { at: NOW }, picture: { type: 'snapshot', cameraId: '33', live: true }, ttlSec: 120, ...over,
});
const dir = () => mkdtempSync(join(tmpdir(), 'hp-push-'));

let clock: number;
let store: Store;
let apns: FakeApns;
let waits: number[];
let post: Post;
beforeEach(() => {
  clock = NOW;
  store = new Store(dir());
  apns = new FakeApns();
  waits = [];
  const pictures = new Pictures(async () => Buffer.from('x'), () => clock);
  post = new Post({ store, apns, pictures, timeZone: 'Europe/Berlin', now: () => clock, wait: async (ms) => void ((clock += ms), waits.push(ms)) });
});

describe('who gets it', () => {
  it('only devices iOS lets speak, whose owner wants it', async () => {
    store.data.devices = [
      device(),
      device({ id: 'quiet-001', permission: 'quiet', token: 'cd'.repeat(32) }),
      device({ id: 'denied-01', permission: 'denied' }),
      device({ id: 'notoken-1', token: '' }),
      device({ id: 'paul-001', userId: 'u-paul' }),
    ];
    store.data.prefs['u-paul'] = sanitizePrefs({ ring: false });
    expect(post.recipients(note()).map((d) => d.id)).toEqual(['device-0001', 'quiet-001']);
    expect(post.recipients(note({ kind: 'smoke' })).map((d) => d.id)).toEqual(['device-0001', 'quiet-001', 'paul-001']);
    await post.send([note()]);
    const hp = JSON.parse(apns.sent[0]!.payload).hp;
    expect(hp.picture).toMatch(/^https:\/\/haus\.example\.org\/push\/api\/picture\/[\w-]{24}$/);
    expect(apns.sent[0]).toMatchObject({ collapseId: 'n-1', priority: 10, expiration: NOW / 1000 + 120 });
    expect(store.data.last).toEqual({ at: NOW, kind: 'ring' });
  });

  it('rain can be muted for the rest of the day, nothing else', () => {
    store.data.devices = [device()];
    store.data.rainOffUntil['u-anna'] = NOW + MIN;
    expect(post.recipients(note({ kind: 'rain' }))).toHaveLength(0);
    expect(post.recipients(note({ kind: 'leak' }))).toHaveLength(1);
    clock += MIN;
    expect(post.recipients(note({ kind: 'rain' }))).toHaveLength(1);
  });
});

describe('what Apple answers', () => {
  it('tries again, longer each time, until the note is worth nothing', async () => {
    store.data.devices = [device()];
    apns.answers = [1, 2].map(() => ({ state: 'retry', reason: 'net', afterMs: 3_000 }) as const);
    await post.send([note()]);
    expect(waits).toEqual([3_000, 6_000]);
    expect(apns.sent).toHaveLength(3);
    apns.answers = Array.from({ length: 50 }, () => ({ state: 'retry', reason: 'net', afterMs: 3_000 }) as const);
    apns.sent = [];
    await post.send([note({ id: 'n-2' })]);
    expect(apns.sent.length).toBeLessThan(8);
  });

  it('gives up early where somebody waits for the answer, Apple keeps the note as long as ever', async () => {
    apns.answers = Array.from({ length: 50 }, () => ({ state: 'retry', reason: 'net', afterMs: 3_000 }) as const);
    const n = note();
    const d = device();
    store.data.devices = [d];
    expect((await post.deliver(n, d, null, 10_000)).state).toBe('retry');
    expect(waits).toEqual([3_000, 6_000]);
    expect(apns.sent[0]!.expiration).toBe(Math.floor((NOW + n.ttlSec * 1000) / 1000));
  });

  it('a newer note of the same id replaces one that is still waiting', async () => {
    store.data.devices = [device()];
    apns.answers = [{ state: 'retry', reason: 'net', afterMs: 3_000 }];
    let go = () => {};
    post = new Post({ store, apns, pictures: new Pictures(async () => Buffer.from('x')), timeZone: 'UTC', now: () => clock, wait: () => new Promise((r) => (go = r)) });
    const old = post.send([note()]);
    await new Promise((r) => setImmediate(r));
    await post.send([note({ body: { key: 'push.ring.opened', vars: { time: { time: NOW } } } })]);
    go();
    await old;
    expect(apns.sent).toHaveLength(2);
    expect(JSON.parse(apns.sent[1]!.payload).aps.alert.body).toContain('Geöffnet');
  });

  it('forgets a dead address, but not one signed in since', async () => {
    store.data.devices = [device()];
    apns.answers = [{ state: 'gone', reason: 'Unregistered', since: NOW - MIN }];
    await post.send([note()]);
    expect(store.data.devices[0]!.token).not.toBe('');
    apns.answers = [{ state: 'gone', reason: 'Unregistered', since: NOW + MIN }];
    await post.send([note()]);
    expect(store.data.devices[0]!.token).toBe('');
  });
});

describe('store', () => {
  it('writes for its own user only and reads it back', async () => {
    const d = dir();
    const a = new Store(d);
    a.putDevice(device());
    a.data.prefs['u-anna'] = sanitizePrefs({ person: true });
    await a.save();
    expect(statSync(join(d, 'state.json')).mode & 0o777).toBe(0o600);
    const b = new Store(d);
    expect(b.data).toEqual(a.data);
    expect(b.prefs('u-anna').person).toBe(true);
  });

  it('starts empty over a broken file and keeps it aside', () => {
    const d = dir();
    writeFileSync(join(d, 'state.json'), '{"devices":[');
    const s = new Store(d);
    expect(s.data.devices).toEqual([]);
    const aside = readdirSync(d).find((f) => f.includes('broken'))!;
    expect(readFileSync(join(d, aside), 'utf8')).toBe('{"devices":[');
  });

  it('one owner per device and per address, and not without end', () => {
    store.putDevice(device());
    store.putDevice(device({ userId: 'u-paul' }));
    expect(store.data.devices).toHaveLength(1);
    store.putDevice(device({ id: 'reinstall-1', userId: 'u-paul' }));
    expect(store.data.devices.map((d) => d.id)).toEqual(['reinstall-1']);
    for (let i = 0; i < 30; i++) store.putDevice(device({ id: `many-${1000 + i}`, token: '', seenAt: NOW + i }));
    expect(store.data.devices.filter((d) => d.userId === 'u-anna')).toHaveLength(MAX_DEVICES_PER_USER);
    store.dropExpired(NOW + DEVICE_EXPIRES_MS);
    expect(store.data.devices.every((d) => d.seenAt > NOW)).toBe(true);
  });
});

describe('pictures', () => {
  it('keeps the still, renews the live one, and ends both', async () => {
    let n = 0;
    const p = new Pictures(async () => Buffer.from(String(++n)), () => clock);
    const id = p.add(note())!;
    expect(p.add(note({ level: 'passive' }))).toBe(id);
    expect((await p.still(id))!.jpeg.toString()).toBe('1');
    expect((await p.live(id))!.jpeg.toString()).toBe('2');
    expect((await p.live(id))!.jpeg.toString()).toBe('2');
    clock += 2_000;
    expect((await p.live(id))!.jpeg.toString()).toBe('3');
    clock = NOW + LIVE_MS + 1;
    expect(await p.live(id)).toBeNull();
    expect((await p.still(id))!.at).toBe(NOW);
    clock = NOW + PICTURE_TTL_MS + 1;
    expect(await p.still(id)).toBeNull();
    expect(await p.still('nope')).toBeNull();
  });

  it('tries twice, then says there is none; a new event gets a new address; the number is limited', async () => {
    let tries = 0;
    const bad = new Pictures(async () => { tries++; throw new Error('offline'); }, () => clock);
    expect(await bad.still(bad.add(note())!)).toBeNull();
    expect(tries).toBe(2);
    const p = new Pictures(async () => Buffer.from('x'), () => clock);
    const ev = (ts: number, id = 'p') => note({ id, picture: { type: 'event', cameraId: '33', ts } });
    const a = p.add(ev(1))!;
    expect(p.add(ev(2))).not.toBe(a);
    expect(await p.live(a)).toBeNull();
    for (let i = 0; i < MAX_PICTURES; i++) p.add(ev(1, `x${i}`));
    expect(await p.still(a)).toBeNull();
  });
});
