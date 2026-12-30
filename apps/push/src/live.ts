// Live Activities: what is going on in the house right now (the oven heats up, the garage stands open). Pure rules, like
// rules.ts: Home Assistant's states go in, cards come out. livepost.ts brings them to the devices.

import {
  garageCanAct,
  garageStatus,
  isGarageDoor,
  type EntityRegistryEntry,
  type HassEntity,
  type HassEntityMap,
} from '@hapulse/core';
import { changedAt, nameOf, short, type House } from './rules.js';

/** A garage door is worth a card once it has been open this long: most drives take a minute. */
export const GARAGE_AFTER_MS = 10 * 60_000;
/** Programs like defrosting never report "preheated"; after this long the card stops saying "heating up". */
export const HEATING_LIMIT_MS = 25 * 60_000;
/** An open oven door is a pause of seconds; paused for longer the oven cools down, and "preheated" is no longer true. */
export const PAUSE_LIMIT_MS = 5 * 60_000;
/** An oven or door that cannot be reached for this long: nobody knows what is going on, the card goes. */
export const LOST_AFTER_MS = 10 * 60_000;
/** iOS ends a Live Activity after eight hours by itself. */
export const CARD_LIMIT_MS = 8 * 3_600_000 - 5 * 60_000;
/** An ended card waits this long for devices that have not been told yet. */
export const ENDED_KEEP_MS = 3_600_000;
/** Temperature: this often while heating up, later only now and then. */
export const HEATING_EVERY_MS = 15_000;
export const READY_EVERY_MS = 60_000;
/** Without news the card is confirmed this often, so that iOS can tell an old one (see STALE_MS in livepost.ts). */
export const CONFIRM_MS = 10 * 60_000;
/** Points of the temperature curve; Apple allows 4 KB for the whole card. */
export const CURVE_POINTS = 32;
const CURVE_EVERY_MS = 15_000;

export type LiveKind = 'oven' | 'garage';
export type LivePhase = 'heating' | 'ready' | 'on' | 'open' | 'closing' | 'closed';

/** What changes on a card. The app decodes exactly this (HAPulsePush `HouseActivity.ContentState`). */
export interface LiveContent {
  phase: LivePhase;
  /** Oven: °C or °F as Home Assistant shows it. */
  temp?: number;
  /** Oven: the temperature since the start, evenly spaced. */
  curve?: number[];
  /** Oven: Home Connect's name of the program without its prefix ("top_bottom_heating"). */
  program?: string;
  /** Garage: the door can be closed from here. */
  canClose?: boolean;
  /** Garage: certainly nobody is at home. */
  nobody?: boolean;
}

export interface LiveCard {
  /** One per run or opening. */
  id: string;
  kind: LiveKind;
  /** Oven: its operation state; garage: the door. */
  entityId: string;
  name: string;
  /** Epoch ms: heating since, open since. */
  since: number;
  content: LiveContent;
  /** Counts up with every content the devices should get. */
  rev: number;
  changedAt: number;
  /** When the oven became hot: the one moment that makes a sound. */
  readyAt?: number;
  lostAt?: number;
  curveEvery?: number;
  curveAt?: number;
  endedAt?: number;
}

/** Cards by entity id; `over` = entities whose card has run out of time and must not come back for the same opening. */
export interface LiveState {
  cards: LiveCard[];
  over: string[];
}
export const emptyLive = (): LiveState => ({ cards: [], over: [] });

/** Everybody is known to be away. Stricter than `nobodyHome`: one person without a tracker and the card says nothing. */
export function surelyNobodyHome(entities: HassEntityMap): boolean {
  const persons = Object.values(entities).filter((e) => e.entity_id.startsWith('person.'));
  return persons.length > 0 && persons.every((e) => !['home', 'unknown', 'unavailable'].includes(e.state));
}

const gone = (e: HassEntity | undefined): boolean => !e || e.state === 'unavailable' || e.state === 'unknown';
const PROGRAM = /^cooking_oven_program_(?:heating_mode_)?([a-z0-9_]+)$/;

interface Oven {
  state: HassEntity;
  temp?: HassEntity;
  program?: HassEntity;
  preheated: HassEntity[];
}

/** An oven of the Home Connect integration, by the integration's own keys: names and languages do not matter. */
export function findOvens(house: House): Oven[] {
  const list = (house.registries?.entities ?? []).filter((r) => r.platform === 'home_connect' && r.device_id);
  const byDevice = new Map<string, EntityRegistryEntry[]>();
  for (const r of list) byDevice.set(r.device_id!, [...(byDevice.get(r.device_id!) ?? []), r]);
  const out: Oven[] = [];
  for (const entries of byDevice.values()) {
    const find = (key: string) => entries.filter((r) => r.translation_key === key).map((r) => house.entities[r.entity_id]).find((e) => e);
    const temp = find('oven_current_cavity_temperature');
    const state = find('operation_state');
    // only ovens measure a cavity; dishwashers and washers have an operation state too
    if (!state || !entries.some((r) => r.translation_key === 'oven_current_cavity_temperature')) continue;
    if (house.hidden.has(state.entity_id)) continue;
    const program = find('active_program');
    const preheated = [find('regular_preheat_finished'), find('preheat_finished')].filter((e) => e !== undefined);
    out.push({ state, ...(temp ? { temp } : {}), ...(program ? { program } : {}), preheated });
  }
  return out;
}

export class LiveRules {
  constructor(readonly state: LiveState) {}

  /** Brings the cards up to date. True if there is something new for the devices. Called for every change and every tick. */
  update(house: House, now: number): boolean {
    const before = this.state.cards.map((c) => `${c.id}:${c.rev}`).join();
    // without the registry an oven cannot be told from a dishwasher: its card waits
    if (house.registries) for (const oven of findOvens(house)) this.#oven(oven, house, now);
    for (const e of Object.values(house.entities)) if (isGarageDoor(e) && !house.hidden.has(e.entity_id)) this.#garage(e, house, now);
    for (const c of this.state.cards) this.#age(c, house, now);
    this.state.cards = this.state.cards.filter((c) => !c.endedAt || now - c.endedAt < ENDED_KEEP_MS);
    return before !== this.state.cards.map((c) => `${c.id}:${c.rev}`).join();
  }

  #running = (entityId: string): LiveCard | undefined => this.state.cards.find((c) => c.entityId === entityId && !c.endedAt);

  #start(kind: LiveKind, e: HassEntity, name: string, since: number, content: LiveContent, now: number): LiveCard {
    const card: LiveCard = { id: `${kind}-${short(e.entity_id)}-${since.toString(36)}`, kind, entityId: e.entity_id, name, since, content, rev: 1, changedAt: now };
    this.state.cards.push(card);
    return card;
  }

  #change(card: LiveCard, content: LiveContent, now: number): void {
    card.content = content;
    card.rev++;
    card.changedAt = now;
  }

  #end(card: LiveCard, now: number, content = card.content): void {
    this.#change(card, content, now);
    card.endedAt = now;
  }

  #oven(oven: Oven, house: House, now: number): void {
    const { state } = oven;
    let card = this.#running(state.entity_id);
    if (gone(state)) return;
    // the door open is "pause", the oven stays hot; a long pause and everything else is not (or no longer) running
    const on = state.state === 'run' || (state.state === 'pause' && card !== undefined && now - changedAt(state, now) < PAUSE_LIMIT_MS);
    if (!on) {
      this.state.over = this.state.over.filter((id) => id !== state.entity_id);
      if (card) this.#end(card, now);
      return;
    }
    if (this.state.over.includes(state.entity_id)) return;
    const value = gone(oven.temp) ? NaN : Math.round(Number(oven.temp!.state));
    const temp = Number.isFinite(value) ? value : undefined;
    const program = PROGRAM.exec(oven.program?.state ?? '')?.[1];
    if (!card) {
      const device = house.registries?.entities.find((r) => r.entity_id === state.entity_id)?.device_id;
      const dev = house.registries?.devices.find((d) => d.id === device);
      const name = (dev?.name_by_user || dev?.name || '').trim() || nameOf(state);
      card = this.#start('oven', state, name, changedAt(state, now), { phase: 'heating' }, now);
      card.curveEvery = CURVE_EVERY_MS;
    }
    delete card.lostAt;
    // the oven says "preheated" for six seconds only, and again after every new temperature: the first one counts
    if (!card.readyAt && oven.preheated.some((e) => e.state === 'present' && changedAt(e, now) >= card.since)) card.readyAt = now;
    const phase: LivePhase = card.readyAt ? 'ready' : now - card.since >= HEATING_LIMIT_MS ? 'on' : 'heating';
    const curve = this.#curve(card, temp, now);
    const old = card.content;
    const next: LiveContent = {
      phase,
      ...(temp === undefined ? {} : { temp }),
      ...(curve.length ? { curve } : {}),
      ...(program ? { program } : {}),
    };
    const wait = phase === 'heating' ? HEATING_EVERY_MS : READY_EVERY_MS;
    const firstTemp = old.temp === undefined && temp !== undefined;
    if (phase !== old.phase || program !== old.program || firstTemp || (temp !== old.temp && now - card.changedAt >= wait)) this.#change(card, next, now);
  }

  /** Evenly spaced points since the start; a full curve keeps every second one and goes on half as dense. */
  #curve(card: LiveCard, temp: number | undefined, now: number): number[] {
    let curve = card.content.curve ?? [];
    if (temp === undefined || now - (card.curveAt ?? 0) < card.curveEvery!) return curve;
    card.curveAt = now;
    curve = [...curve, temp];
    if (curve.length > CURVE_POINTS) {
      curve = curve.filter((_, i) => i % 2 === 0);
      card.curveEvery! *= 2;
    }
    // collected here, sent with the next change
    card.content = { ...card.content, curve };
    return curve;
  }

  #garage(e: HassEntity, house: House, now: number): void {
    const card = this.#running(e.entity_id);
    const status = garageStatus(e.state);
    if (status === 'unavailable') return;
    if (status === 'closed') {
      this.state.over = this.state.over.filter((id) => id !== e.entity_id);
      if (card) this.#end(card, now, { phase: 'closed' });
      return;
    }
    const next: LiveContent = {
      phase: e.state === 'closing' ? 'closing' : 'open',
      canClose: garageCanAct(e, 'close'),
      ...(surelyNobodyHome(house.entities) ? { nobody: true } : {}),
    };
    if (!card) {
      const since = changedAt(e, now);
      if (next.phase === 'open' && now - since >= GARAGE_AFTER_MS && !this.state.over.includes(e.entity_id)) this.#start('garage', e, nameOf(e), since, next, now);
      return;
    }
    delete card.lostAt;
    if (JSON.stringify(next) !== JSON.stringify(card.content)) this.#change(card, next, now);
  }

  #age(card: LiveCard, house: House, now: number): void {
    if (card.endedAt) return;
    if (now - card.since >= CARD_LIMIT_MS) {
      // measured from the start of the event, not of the card: a little early is fine, late would be ignored by iOS
      this.state.over.push(card.entityId);
      return this.#end(card, now);
    }
    if (gone(house.entities[card.entityId])) {
      card.lostAt ??= now;
      if (now - card.lostAt >= LOST_AFTER_MS) return this.#end(card, now);
    }
    if (!card.lostAt && now - card.changedAt >= CONFIRM_MS) this.#change(card, card.content, now);
  }
}
