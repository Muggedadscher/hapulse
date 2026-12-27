import type { HassEntity, HassEntityMap, Registries } from '@hapulse/core';
import type { ApnsRequest, ApnsResult, ApnsSender } from '../src/apns.js';
import type { House } from '../src/rules.js';
import type { Device } from '../src/store.js';

export const NOW = new Date(2026, 11, 22, 16, 42, 0).getTime();
export const MIN = 60_000;
export const HOUR = 60 * MIN;

export function entity(id: string, state: string, attributes: Record<string, unknown> = {}, at = NOW, userId: string | null = null): HassEntity {
  const iso = new Date(at).toISOString();
  return { entity_id: id, state, attributes, last_changed: iso, last_updated: iso, context: { id: 'c', parent_id: null, user_id: userId } } as HassEntity;
}
export const map = (...list: HassEntity[]): HassEntityMap => Object.fromEntries(list.map((e) => [e.entity_id, e]));

/** Entity id → room name; every room gets its own id. */
export function registries(rooms: Record<string, string>, devices: Record<string, string> = {}): Registries {
  const names = [...new Set(Object.values(rooms))];
  return {
    areas: names.map((name) => ({ area_id: `a-${name}`, name })),
    devices: Object.entries(devices).map(([id, name]) => ({ id: `d-${id}`, name, area_id: null })),
    entities: [
      ...Object.entries(rooms).map(([entity_id, name]) => ({ entity_id, area_id: `a-${name}`, device_id: null })),
      ...Object.keys(devices).map((entity_id) => ({ entity_id, area_id: null, device_id: `d-${entity_id}` })),
    ],
  } as unknown as Registries;
}

export function house(over: Partial<House> = {}): House {
  return { entities: {}, registries: null, doorbells: [], hidden: new Set(), weather: null, ...over };
}

export function device(over: Partial<Device> = {}): Device {
  return {
    id: 'device-0001',
    userId: 'u-anna',
    userName: 'Anna',
    token: 'ab'.repeat(32),
    env: 'production',
    name: 'iPhone von Anna',
    model: 'iphone',
    permission: 'allowed',
    critical: false,
    locale: 'de-DE',
    origin: 'https://haus.example.org',
    seenAt: NOW,
    ...over,
  };
}

export class FakeApns implements ApnsSender {
  sent: ApnsRequest[] = [];
  answers: ApnsResult[] = [];
  keys = new Set(['production', 'sandbox']);
  ready = (env: string) => this.keys.has(env);
  async send(req: ApnsRequest): Promise<ApnsResult> {
    this.sent.push(req);
    return this.answers.shift() ?? { state: 'sent' };
  }
}
