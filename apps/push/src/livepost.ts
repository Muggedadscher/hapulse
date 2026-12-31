// Brings the cards of live.ts to the devices: starts them through Apple, changes them, ends them. No queue: every call
// compares what a device should show with what got through and sends the difference. What fails is due again next time.

import type { ApnsResult, ApnsSender } from './apns.js';
import type { LiveCard, LiveContent } from './live.js';
import type { Device, LiveDevice, LiveDeviceCard, Store } from './store.js';
import { renderText, type Text } from './text.js';

/** The name of the app's `ActivityAttributes`; Apple uses it to find the right card. */
export const LIVE_ATTRIBUTES = 'HouseActivity';
/** Without news for this long the card shows that it may be old (the rules confirm every ten minutes). */
export const STALE_MS = 25 * 60_000;
/** A closed garage stays on the Lock Screen for a moment, so that closing it from there has an answer. */
export const CLOSED_SHOWN_MS = 2 * 60_000;
/** "Preheated" is news for a few minutes. */
const RING_WITHIN_MS = 5 * 60_000;
const MAX_CARDS_KEPT = 20;

export interface LivePostDeps {
  store: Store;
  apns: ApnsSender;
  timeZone: string;
  now?: () => number;
  log?: (line: string) => void;
}

const sec = (ms: number): number => Math.floor(ms / 1000);

/** What the alert of a start says. The start needs one; it stays silent. */
function startText(card: LiveCard): { title: Text; body: Text } {
  if (card.kind === 'garage') return { title: { key: 'push.live.garage.title', vars: { name: card.name } }, body: { key: 'push.live.garage.body', vars: { time: { time: card.since } } } };
  return { title: { key: card.content.phase === 'ready' ? 'push.live.oven.ready' : 'push.live.oven.start', vars: { name: card.name } }, body: { key: 'push.live.oven.body', vars: { time: { time: card.since } } } };
}

export interface LivePayloadOptions {
  event: 'start' | 'update' | 'end';
  device: Pick<Device, 'locale'>;
  now: number;
  timeZone: string;
  /** With the sound "preheated". */
  ring?: boolean;
}

/** With two cards iOS stacks them: an open door stays in front, its button within reach; closed, it goes behind the oven. */
const rank = (card: LiveCard): number => (card.kind === 'oven' ? 60 : card.content.phase === 'closed' ? 50 : 70);

/** What a new card may say. iOS gives out the address for changing it only once the person has tapped "Allow" (31.12.2026:
 *  after eight minutes), and until then the card stands still: an oven's temperature would soon be wrong, so it comes with
 *  the first change. */
function startContent(card: LiveCard): LiveContent {
  const { temp: _temp, curve: _curve, ...rest } = card.content;
  return rest;
}

export function livePayload(card: LiveCard, o: LivePayloadOptions): Record<string, unknown> {
  const words = (t: Text) => renderText(t, o.device.locale, o.timeZone);
  const text = startText(card);
  const alert = { title: words(text.title), body: words(text.body) };
  return {
    aps: {
      timestamp: sec(o.now),
      event: o.event,
      'content-state': o.event === 'start' ? startContent(card) : card.content,
      ...(o.event === 'start'
        ? {
            'attributes-type': LIVE_ATTRIBUTES,
            // numbers instead of dates: ActivityKit reads a plain Date as seconds since 2001
            attributes: { id: card.id, kind: card.kind, entity: card.entityId, name: card.name, since: sec(card.since), locale: o.device.locale },
            'input-push-token': 1,
          }
        : {}),
      ...(o.event === 'start' || o.ring ? { alert: { ...alert, ...(o.ring ? { sound: 'default' } : {}) } } : {}),
      ...(o.event === 'end' ? { 'dismissal-date': sec(card.content.phase === 'closed' ? o.now + CLOSED_SHOWN_MS : o.now) } : { 'stale-date': sec(o.now + STALE_MS) }),
      'relevance-score': rank(card),
    },
  };
}

export class LivePost {
  readonly #busy = new Set<string>();
  readonly #now: () => number;
  readonly #log: (line: string) => void;
  /** Per device and card: Apple asked for a pause until then. */
  readonly #waitUntil = new Map<string, number>();

  constructor(private readonly deps: LivePostDeps) {
    this.#now = deps.now ?? Date.now;
    this.#log = deps.log ?? (() => {});
  }

  /** The app's addresses: `start` for new cards, `token` for the card `card` (empty = it is gone from the device). */
  register(deviceId: string, what: { start?: string; card?: string; token?: string }): void {
    const live = this.#device(deviceId);
    if (what.start !== undefined) live.start = what.start;
    if (what.card === undefined || what.token === undefined) return;
    const known = live.cards[what.card];
    if (what.token === '') live.cards[what.card] = { token: '', rev: known?.rev ?? 0, over: true };
    else {
      const card = this.deps.store.data.live.cards.find((c) => c.id === what.card);
      // until then the card stands still on that device
      if (card && !known?.token) this.#log(`live ${card.kind}: can be changed ${sec(this.#now() - card.since)} s after its beginning`);
      live.cards[what.card] = { ...known, rev: known?.rev ?? 0, token: what.token };
    }
    const ids = Object.keys(live.cards);
    for (const id of ids.slice(0, Math.max(0, ids.length - MAX_CARDS_KEPT))) delete live.cards[id];
  }

  #device(id: string): LiveDevice {
    return (this.deps.store.data.liveDevices[id] ??= { start: '', cards: {} });
  }

  /** Sends every device what it is missing. */
  async sync(): Promise<void> {
    const { store } = this.deps;
    const { cards } = store.data.live;
    const jobs: Promise<void>[] = [];
    for (const device of store.data.devices) {
      const live = store.data.liveDevices[device.id];
      if (!live) continue;
      // cards the rules have forgotten
      for (const id of Object.keys(live.cards)) if (!cards.some((c) => c.id === id)) delete live.cards[id];
      for (const card of cards) jobs.push(this.#one(card, device, live));
    }
    await Promise.all(jobs);
  }

  async #one(card: LiveCard, device: Device, live: LiveDevice): Promise<void> {
    const { store } = this.deps;
    const key = `${device.id}|${card.id}`;
    const mine: LiveDeviceCard | undefined = live.cards[card.id];
    const now = this.#now();
    if (mine?.over || this.#busy.has(key) || (this.#waitUntil.get(key) ?? 0) > now) return;
    const wanted = store.prefs(device.userId).live;
    const end = Boolean(card.endedAt) || !wanted;
    if (!mine) {
      if (end || !live.start) return;
      const state = await this.#send(key, card, device, live.start, 'start');
      // rev 0: the temperature is still missing on the card, so it is due as soon as the address is there
      // no answer from Apple = tried again; should both arrive, the app ends the second card with the same id
      if (state.state === 'gone') live.start = '';
      else if (state.state === 'sent') live.cards[card.id] ??= { token: '', rev: card.kind === 'oven' ? 0 : card.rev, ...(card.readyAt ? { rang: true } : {}) };
      return;
    }
    if (!mine.token || (!end && mine.rev >= card.rev)) return;
    const { rev } = card;
    const ring = !end && card.readyAt !== undefined && !mine.rang && now - card.readyAt < RING_WITHIN_MS;
    const state = await this.#send(key, card, device, mine.token, end ? 'end' : 'update', ring, mine.rev === 0);
    const after = live.cards[card.id];
    if (!after) return;
    if (state.state === 'gone') after.over = true;
    if (state.state !== 'sent') return;
    after.rev = rev;
    if (ring) after.rang = true;
    if (end) after.over = true;
  }

  async #send(key: string, card: LiveCard, device: Device, token: string, event: LivePayloadOptions['event'], ring = false, first = false): Promise<ApnsResult> {
    const { apns, store, timeZone } = this.deps;
    const now = this.#now();
    this.#busy.add(key);
    let result: ApnsResult;
    try {
      result = await apns.send({
        env: device.env,
        token,
        live: true,
        // temperatures may wait and do not count to Apple's hourly limit; the moments that matter go at once
        priority: event !== 'update' || ring || first || card.kind === 'garage' ? 10 : 5,
        expiration: sec(now + (event === 'end' ? 3_600_000 : 10 * 60_000)),
        payload: JSON.stringify(livePayload(card, { event, device, now, timeZone, ring })),
      });
    } finally {
      this.#busy.delete(key);
    }
    if (result.state === 'sent') this.#waitUntil.delete(key);
    else {
      this.#waitUntil.set(key, now + (result.state === 'retry' ? Math.min(result.afterMs, 60_000) : 60_000));
      this.#log(`live ${card.kind} ${event}: ${result.state} ${result.reason}`);
      if (result.state === 'failed') store.data.problem = { at: now, reason: result.reason };
    }
    if (event !== 'update' && result.state === 'sent') this.#log(`live ${card.kind}: ${event}`);
    return result;
  }
}
