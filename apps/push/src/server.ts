// HTTP interface for the app. nginx in the HAPulse container forwards `/push/api/` here; only its address may connect.
// Every request except the pictures carries the Home Assistant access token of the person signed in to HAPulse
// (`Authorization: Bearer …`); Home Assistant itself says who that is.
//
//   GET    /push/api/me                    → { prefs, devices, state, messages }   the page "Mitteilungen", own messages
//   PUT    /push/api/prefs     { … }       → { prefs }                        only the fields that change
//   PUT    /push/api/device    { … }       → { device }                       the app signs its device in, on every start
//   PUT    /push/api/live      { id, start? } | { id, card, token }  → 204    Apple's addresses for Live Activities
//   DELETE /push/api/device    { id }      → 204                              own device (sign-out); an admin any
//   POST   /push/api/test      { id }      → { ok, reason? }                  "Probe an dieses iPhone"
//   POST   /push/api/message   { text }    → { ok, reason? }                  from the assistant, to the one person `messageTo`
//   PUT    /push/api/message   { read: [id] } → 204                         own messages that have been read
//   DELETE /push/api/message   { id }      → 204                              one own message
//   POST   /push/api/action    { action: 'take', note } | { action: 'rain-off-today' } → 204
//   GET    /push/api/admin                 → { …, last, key, devices }        admins only
//   GET    /push/api/picture/<id>[/live]   → JPEG                             no token: the id is the secret

import { randomBytes } from 'node:crypto';
import type { IncomingMessage, ServerResponse } from 'node:http';
import { LoginRateLimited, type HaUser, type ValidateToken } from '../../assistant/src/haAuth.js';
import type { ApnsEnv, ApnsSender } from './apns.js';
import type { HouseWatch } from './house.js';
import type { LivePost } from './livepost.js';
import { TTL, type Note } from './note.js';
import type { Pictures } from './pictures.js';
import { reachable, type Post } from './post.js';
import { sanitizePrefs } from './prefs.js';
import { MAX_MESSAGES, type Device, type Permission, type Store, type StoredMessage } from './store.js';

export const API_PREFIX = '/push/api/';
export const MAX_BODY = 16 * 1024;
const TEST_PAUSE_MS = 3_000;
/** Longest message; the assistant refuses longer ones before (apps/assistant `message.ts`). */
export const MAX_MESSAGE = 600;
/** Messages of one person within an hour. */
export const MESSAGES_PER_HOUR = 10;
/** The person waits at the card for the answer. */
const MESSAGE_TRY_MS = 10_000;

export interface ServerDeps {
  allowedPeers: readonly string[];
  /** Home Assistant user id of the person who gets the family's messages; null: there are none. */
  messageTo: string | null;
  validate: ValidateToken;
  store: Store;
  post: Post;
  live: LivePost;
  pictures: Pictures;
  apns: ApnsSender;
  watch: Pick<HouseWatch, 'rules' | 'house' | 'state' | 'personName'>;
  now?: () => number;
  log?: (line: string) => void;
}

class HttpError extends Error {
  constructor(readonly status: number, readonly code: string) {
    super(code);
  }
}

const HEADERS = { 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff', 'Referrer-Policy': 'no-referrer' };

function sendJson(res: ServerResponse, status: number, body: unknown): void {
  const data = JSON.stringify(body);
  res.writeHead(status, { ...HEADERS, 'Content-Type': 'application/json; charset=utf-8', 'Content-Length': Buffer.byteLength(data) });
  res.end(data);
}

async function readJson(req: IncomingMessage): Promise<Record<string, unknown>> {
  const chunks: Buffer[] = [];
  let size = 0;
  for await (const c of req as AsyncIterable<Buffer>) {
    size += c.length;
    if (size > MAX_BODY) throw new HttpError(413, 'too_large');
    chunks.push(c);
  }
  try {
    const v: unknown = JSON.parse(Buffer.concat(chunks).toString('utf8'));
    if (v && typeof v === 'object' && !Array.isArray(v)) return v as Record<string, unknown>;
  } catch {}
  throw new HttpError(400, 'bad_json');
}

/** Socket address without the IPv4-mapped IPv6 prefix. */
const peer = (req: IncomingMessage): string => (req.socket.remoteAddress ?? '').replace(/^::ffff:/, '');

const text = (v: unknown, max: number): string => (typeof v === 'string' ? v.replace(/[\p{Cc}\p{Cf}]/gu, '').trim().slice(0, max) : '');

const PERMISSIONS: readonly Permission[] = ['allowed', 'quiet', 'denied', 'unasked'];

/** Scheme, host and port of an http(s) address, else empty. */
function originOf(v: unknown): string {
  try {
    const u = new URL(text(v, 300));
    return u.protocol === 'https:' || u.protocol === 'http:' ? u.origin : '';
  } catch {
    return '';
  }
}

/** Apple: make no assumptions about the length; hexadecimal is fixed. Empty = there is none. */
function parseToken(v: unknown): string {
  const token = text(v, 400).toLowerCase();
  if (token !== '' && !/^[0-9a-f]{32,400}$/.test(token)) throw new HttpError(400, 'bad_token');
  return token;
}

export function parseDevice(raw: Record<string, unknown>, user: HaUser, now: number): Device {
  const id = text(raw.id, 64);
  if (!/^[A-Za-z0-9-]{8,64}$/.test(id)) throw new HttpError(400, 'bad_id');
  const token = parseToken(raw.token);
  const permission = PERMISSIONS.find((p) => p === raw.permission);
  if (!permission) throw new HttpError(400, 'bad_permission');
  return {
    id,
    userId: user.id,
    userName: user.name,
    token,
    env: raw.env === 'sandbox' ? 'sandbox' : 'production',
    name: text(raw.name, 80) || (raw.model === 'ipad' ? 'iPad' : 'iPhone'),
    model: raw.model === 'ipad' ? 'ipad' : 'iphone',
    permission,
    critical: raw.critical === true,
    locale: text(raw.locale, 35) || 'en',
    origin: originOf(raw.origin),
    seenAt: now,
  };
}

/** How the pages name a device's state. */
export type DeviceState = 'active' | 'denied' | 'unasked' | 'lost';
export const deviceState = (d: Device): DeviceState =>
  reachable(d) ? 'active' : d.permission === 'denied' ? 'denied' : d.permission === 'unasked' ? 'unasked' : 'lost';

const deviceView = (d: Device) => ({ id: d.id, name: d.name, model: d.model, user: d.userName, state: deviceState(d), seenAt: d.seenAt });

const messageView = ({ id, from, text, at, read }: StoredMessage) => ({ id, from, text, at, read });

export function testNote(now: number): Note {
  return {
    id: `test-${now.toString(36)}`,
    kind: 'test',
    level: 'active',
    title: { key: 'push.test.title' },
    body: { key: 'push.test.body' },
    data: { at: now },
    ttlSec: 60,
  };
}

/** Words of a person to the one who looks after the house. Line breaks stay, other control and direction characters go. */
export function parseMessage(v: unknown): string {
  const words = typeof v === 'string' ? v.replace(/\r\n?/g, '\n').replace(/(?!\n)[\p{Cc}\u202a-\u202e\u2066-\u2069]/gu, '').trim() : '';
  if (!words) throw new HttpError(400, 'no_text');
  if ([...words].length > MAX_MESSAGE) throw new HttpError(400, 'too_long');
  return words;
}

export function messageNote(from: string, words: string, now: number): Note {
  return {
    id: `message-${randomBytes(9).toString('base64url')}`,
    kind: 'message',
    level: 'active',
    title: { key: 'push.message.title', vars: { name: from } },
    body: { key: 'push.plain', vars: { text: words } },
    data: { at: now },
    ttlSec: TTL.message,
  };
}

export function createPushServer(deps: ServerDeps): (req: IncomingMessage, res: ServerResponse) => Promise<void> {
  const { store, post, live, pictures, watch } = deps;
  const now = deps.now ?? Date.now;
  const log = deps.log ?? (() => {});
  const peers = new Set(deps.allowedPeers);
  const lastTest = new Map<string, number>();
  /** When each person's messages of the last hour went out. */
  const messages = new Map<string, number[]>();

  async function login(req: IncomingMessage): Promise<HaUser> {
    const token = /^Bearer\s+(\S+)\s*$/i.exec(req.headers.authorization ?? '')?.[1];
    if (!token) throw new HttpError(401, 'unauthorized');
    let user: HaUser | null;
    try {
      user = await deps.validate(token);
    } catch (e) {
      if (e instanceof LoginRateLimited) throw new HttpError(429, 'too_many_logins');
      throw new HttpError(503, 'home_assistant_unreachable');
    }
    if (!user) throw new HttpError(401, 'unauthorized');
    return user;
  }

  async function picture(path: string, res: ServerResponse): Promise<void> {
    const m = /^([A-Za-z0-9_-]{24})(\/live)?$/.exec(path);
    const pic = m ? await (m[2] ? pictures.live(m[1]!) : pictures.still(m[1]!)) : null;
    if (!pic) throw new HttpError(404, 'no_picture');
    res.writeHead(200, { ...HEADERS, 'Content-Type': 'image/jpeg', 'Content-Length': pic.jpeg.length, 'X-Taken-At': String(pic.at) });
    res.end(pic.jpeg);
  }

  async function route(req: IncomingMessage, res: ServerResponse): Promise<void> {
    if (!peers.has(peer(req))) throw new HttpError(403, 'forbidden');
    const url = new URL(req.url ?? '/', 'http://localhost');
    if (!url.pathname.startsWith(API_PREFIX)) throw new HttpError(404, 'not_found');
    const path = url.pathname.slice(API_PREFIX.length);
    const call = `${req.method} ${path}`;
    if (req.method === 'GET' && path.startsWith('picture/')) return picture(path.slice(8), res);

    const user = await login(req);
    const done = () => {
      res.writeHead(204, HEADERS);
      res.end();
    };
    switch (call) {
      case 'GET me':
        return sendJson(res, 200, {
          prefs: store.prefs(user.id),
          devices: store.data.devices.filter((d) => d.userId === user.id).map(deviceView),
          state: watch.state,
          messages: store.messages(user.id).map(messageView),
        });
      case 'PUT prefs': {
        store.data.prefs[user.id] = sanitizePrefs(await readJson(req), store.prefs(user.id));
        await store.save();
        // the switch "Live-Anzeigen" ends or allows cards at once
        void live.sync();
        return sendJson(res, 200, { prefs: store.prefs(user.id) });
      }
      case 'PUT device': {
        const device = parseDevice(await readJson(req), user, now());
        store.putDevice(device);
        await store.save();
        return sendJson(res, 200, { device: deviceView(device) });
      }
      case 'PUT live': {
        const body = await readJson(req);
        const device = store.data.devices.find((d) => d.id === body.id && d.userId === user.id);
        if (!device) throw new HttpError(404, 'unknown_device');
        const card = text(body.card, 64);
        if (body.card !== undefined && !/^[a-z0-9-]{3,64}$/.test(card)) throw new HttpError(400, 'bad_card');
        live.register(device.id, {
          ...(body.start === undefined ? {} : { start: parseToken(body.start) }),
          ...(card ? { card, token: parseToken(body.token) } : {}),
        });
        await store.save();
        void live.sync();
        return done();
      }
      case 'DELETE device': {
        const { id } = await readJson(req);
        const device = store.data.devices.find((d) => d.id === id);
        // somebody else's device looks like an unknown one
        if (device && (device.userId === user.id || user.isAdmin)) {
          store.removeDevice(device.id);
          await store.save();
        }
        return done();
      }
      case 'POST test': {
        const { id } = await readJson(req);
        const device = store.data.devices.find((d) => d.id === id && d.userId === user.id);
        if (!device) throw new HttpError(404, 'unknown_device');
        if (now() - (lastTest.get(user.id) ?? 0) < TEST_PAUSE_MS) throw new HttpError(429, 'too_fast');
        lastTest.set(user.id, now());
        if (!reachable(device)) return sendJson(res, 200, { ok: false, reason: deviceState(device) });
        if (!deps.apns.ready(device.env)) return sendJson(res, 200, { ok: false, reason: 'key' });
        const r = await post.deliver({ ...testNote(now()), ttlSec: 5 }, device);
        return sendJson(res, 200, r.state === 'sent' ? { ok: true } : { ok: false, reason: r.state === 'gone' ? 'lost' : 'apple' });
      }
      case 'POST message': {
        const words = parseMessage((await readJson(req)).text);
        if (!deps.messageTo) throw new HttpError(404, 'no_recipient');
        const recent = (messages.get(user.id) ?? []).filter((t) => t > now() - 3_600_000);
        if (recent.length >= MESSAGES_PER_HOUR) throw new HttpError(429, 'too_many');
        messages.set(user.id, [...recent, now()]);
        const devices = store.data.devices.filter((d) => d.userId === deps.messageTo);
        const open = devices.filter(reachable);
        if (!open.length) return sendJson(res, 200, { ok: false, reason: devices[0] ? deviceState(devices[0]) : 'no_device' });
        if (!open.some((d) => deps.apns.ready(d.env))) return sendJson(res, 200, { ok: false, reason: 'key' });
        const from = watch.personName(user.id) ?? user.name;
        const note = messageNote(from, words, now());
        // kept before it goes out: a tap on the notification finds it
        store.data.messages.push({ id: note.id, to: deps.messageTo, from, text: words, at: now(), read: false });
        await store.save();
        const results = await Promise.all(open.map((d) => post.deliver(note, d, null, MESSAGE_TRY_MS)));
        const sent = results.filter((r) => r.state === 'sent').length;
        // "not sent" on the card means nobody can read it either
        if (sent) store.trimMessages(deps.messageTo);
        else store.removeMessage(deps.messageTo, note.id);
        await store.save();
        // who wrote and what stays out of the journal
        log(`message: ${sent} of ${open.length} device(s)`);
        return sendJson(res, 200, sent ? { ok: true } : { ok: false, reason: results.every((r) => r.state === 'gone') ? 'lost' : 'apple' });
      }
      case 'PUT message': {
        const { read } = await readJson(req);
        if (!Array.isArray(read) || read.length > MAX_MESSAGES) throw new HttpError(400, 'bad_read');
        for (const m of store.data.messages) if (m.to === user.id && read.includes(m.id)) m.read = true;
        await store.save();
        return done();
      }
      case 'DELETE message': {
        // gone already, or somebody else's: the same answer
        store.removeMessage(user.id, text((await readJson(req)).id, 64));
        await store.save();
        return done();
      }
      case 'POST action': {
        const body = await readJson(req);
        if (body.action === 'take') {
          const note = watch.rules.take(text(body.note, 64), watch.personName(user.id) ?? user.name, watch.house);
          if (!note) throw new HttpError(404, 'over');
          await store.save();
          void post.send([note]);
          return done();
        }
        if (body.action === 'rain-off-today') {
          const d = new Date(now());
          store.data.rainOffUntil[user.id] = new Date(d.getFullYear(), d.getMonth(), d.getDate() + 1).getTime();
          await store.save();
          return done();
        }
        throw new HttpError(400, 'bad_action');
      }
      case 'GET admin': {
        if (!user.isAdmin) throw new HttpError(403, 'admins_only');
        const key = (env: ApnsEnv) => deps.apns.ready(env);
        return sendJson(res, 200, {
          state: watch.state,
          key: { production: key('production'), sandbox: key('sandbox') },
          last: store.data.last,
          problem: store.data.problem,
          devices: [...store.data.devices].sort((a, b) => a.userName.localeCompare(b.userName) || a.name.localeCompare(b.name)).map(deviceView),
        });
      }
      default:
        throw new HttpError(404, 'not_found');
    }
  }

  return async (req, res) => {
    try {
      await route(req, res);
    } catch (e) {
      const known = e instanceof HttpError;
      if (!known) log(`request failed: ${(e as Error)?.stack ?? e}`);
      if (res.headersSent) return void res.destroy();
      if (known && e.status === 413) res.setHeader('Connection', 'close');
      sendJson(res, known ? e.status : 500, { error: known ? e.code : 'failed' });
    }
  };
}
