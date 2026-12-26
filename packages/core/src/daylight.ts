/**
 * [fork] The overview's head (docs/GLAS-DESIGN.md §7.4; the native app's `DayPart.swift`, which leads): the part of the
 * day it greets by, whom it greets, the sky over the page's top and what the climate chip says. DOM-free; tested in
 * scripts/smoke.mjs. The sky is not in glasTokens.ts: that file is copied verbatim into the shared camera package.
 */

import type { HassEntity, HassEntityMap } from './types.js';

export type DayPart = 'morning' | 'day' | 'evening';

/** @param hour the local hour, 0…23. The night still belongs to the evening. */
export function dayPart(hour: number): DayPart {
  if (hour >= 5 && hour < 12) return 'morning';
  return hour >= 12 && hour < 17 ? 'day' : 'evening';
}

/** "Jannick Muster" is greeted as "Jannick"; null for an empty name. */
export function firstName(name: string | null | undefined): string | null {
  return name?.trim().split(/\s+/)[0] || null;
}

/** The first name to greet: the person linked to the account, else the account itself. */
export function greetingName(user: { id: string; name: string } | null | undefined, entities: HassEntityMap): string | null {
  if (!user) return null;
  // several persons can carry the same user: the first id in order, so the choice never flips
  const id = Object.keys(entities)
    .filter((x) => x.startsWith('person.') && entities[x]?.attributes['user_id'] === user.id)
    .sort()[0];
  const linked = id ? entities[id]?.attributes['friendly_name'] : null;
  return firstName(typeof linked === 'string' ? linked : null) ?? firstName(user.name);
}

export interface SkyColors {
  /** at the page's very top */
  top: string;
  /** further down, before it runs out into the page's ground */
  middle: string;
}

/** The sky over the page's top; `label2` keeps 4.5:1 on both colours (smoke.mjs). */
export const DAY_SKY: Record<'light' | 'dark', Record<DayPart, SkyColors>> = {
  light: {
    morning: { top: '#FFD9A8', middle: '#FFE9D0' },
    day: { top: '#C9E2FA', middle: '#E2EFFB' },
    evening: { top: '#D6DCF3', middle: '#E6EAF6' },
  },
  dark: {
    morning: { top: '#4A3420', middle: '#281D14' },
    day: { top: '#1D3A57', middle: '#121F2E' },
    evening: { top: '#27305E', middle: '#171B38' },
  },
};

export interface ClimateSpan {
  low: number;
  high: number;
  heating: boolean;
  cooling: boolean;
}

/** From the coldest to the warmest room with a thermostat, and whether one heats or cools; null without a known temperature. */
export function climateSpan(rooms: readonly { entity: HassEntity; temperature: number | null }[]): ClimateSpan | null {
  const values = rooms.flatMap((r) => (r.temperature === null ? [] : [r.temperature]));
  if (values.length === 0) return null;
  const actions = rooms.map((r) => r.entity.attributes['hvac_action']);
  return {
    low: Math.min(...values),
    high: Math.max(...values),
    heating: actions.some((a) => a === 'heating' || a === 'preheating'),
    cooling: actions.includes('cooling'),
  };
}
