/**
 * [fork] The doorbell's gong on speakers (Jannick 21.12.2026: "Automation in Home Assistant"). The speakers do not
 * listen to HAPulse: a Home Assistant automation per doorbell plays the gong the moment the doorbell's entity rings,
 * also when no HAPulse is open, without a detour over a device. HAPulse writes that automation from the admin's choice
 * under Settings → Klingel (apps/dashboard/src/doorbell/speakers.ts); this file holds the pure rules: which
 * `media_player`s can play the gong, and the automation itself.
 *
 * The gong is HAPulse's own "ding-dong" as a file in Home Assistant's local media (`DOORBELL_GONG_MEDIA_ID`, uploaded by
 * the setup), played as an announcement (`announce: true`): Sonos lowers running music and brings it back afterwards.
 * The volume goes as `extra.volume`, which Sonos honours; other integrations may play at their own announcement volume.
 */

import type { HassEntity, Registries } from './types.js';
import { doorbellDomain } from './doorbell.js';

/** MediaPlayerEntityFeature.PLAY_MEDIA and .MEDIA_ANNOUNCE. */
const PLAY_MEDIA = 512;
const ANNOUNCE = 1_048_576;

/** The gong's file name in Home Assistant's local media (`/media`), and the id to play it. */
export const DOORBELL_GONG_FILE = 'hapulse-klingel.mp3';
export const DOORBELL_GONG_MEDIA_ID = `media-source://media_source/local/${DOORBELL_GONG_FILE}`;

/** A speaker that can play the gong as an announcement. */
export interface DoorbellSpeaker {
  entityId: string;
  name: string;
  area: string | null;
  /** True where the volume is known to be honoured (Sonos, Music Assistant); elsewhere the speaker's own volume. */
  exactVolume: boolean;
  available: boolean;
}

/**
 * The speakers that can announce, one per real speaker. Music Assistant adds a second entity for a speaker that its
 * own integration already has (same unique id, e.g. Sonos `RINCON_…`): the integration's own wins, it plays sooner and
 * knows the volume. Disabled and hidden entities are left out; sorted by area, then name.
 */
export function findDoorbellSpeakers(entities: readonly HassEntity[], registries: Registries | null | undefined): DoorbellSpeaker[] {
  const reg = new Map((registries?.entities ?? []).map((r) => [r.entity_id, r]));
  const areas = new Map((registries?.areas ?? []).map((a) => [a.area_id, a.name]));
  const devices = new Map((registries?.devices ?? []).map((d) => [d.id, d]));
  const candidates = entities.filter((e) => {
    if (!e.entity_id.startsWith('media_player.')) return false;
    const f = Number(e.attributes['supported_features'] ?? 0);
    if (!Number.isFinite(f) || (f & PLAY_MEDIA) === 0 || (f & ANNOUNCE) === 0) return false;
    const r = reg.get(e.entity_id);
    return !r || (!r.disabled_by && !r.hidden_by);
  });
  // unique ids that the speaker's own integration (not Music Assistant) also has
  const own = new Set<string>();
  for (const e of candidates) {
    const r = reg.get(e.entity_id);
    if (r?.unique_id && r.platform && r.platform !== 'music_assistant') own.add(r.unique_id);
  }
  const out: DoorbellSpeaker[] = [];
  for (const e of candidates) {
    const r = reg.get(e.entity_id);
    if (r?.platform === 'music_assistant' && r.unique_id && own.has(r.unique_id)) continue;
    const dev = r?.device_id ? devices.get(r.device_id) : undefined;
    const areaId = r?.area_id ?? dev?.area_id ?? null;
    const name = typeof e.attributes['friendly_name'] === 'string' && e.attributes['friendly_name'].trim()
      ? e.attributes['friendly_name'].trim()
      : e.entity_id;
    out.push({
      entityId: e.entity_id,
      name,
      area: areaId ? (areas.get(areaId) ?? null) : null,
      exactVolume: r?.platform === 'sonos' || r?.platform === 'music_assistant',
      available: e.state !== 'unavailable' && e.state !== 'unknown',
    });
  }
  return out.sort((a, b) => (a.area ?? '\uffff').localeCompare(b.area ?? '\uffff') || a.name.localeCompare(b.name));
}

/** The automation's id in Home Assistant (`automations.yaml`), fixed per doorbell entity. */
export function doorbellSpeakerAutomationId(doorbellEntityId: string): string {
  return `hapulse_klingel_${doorbellEntityId.toLowerCase().replace(/[^a-z0-9]+/g, '_').replace(/^_+|_+$/g, '')}`;
}

/** What the automation is made of. */
export interface DoorbellSpeakerAutomationInput {
  doorbellEntityId: string;
  alias: string;
  description: string;
  speakers: readonly string[];
  /** 0–100. */
  volume: number;
}

/**
 * The automation: rings → every chosen speaker plays the gong at once (in parallel; one that fails does not stop the
 * others). A binary sensor rings on off → on; an event or button on a new time (not coming back from unavailable).
 * A second ring while the gong plays is dropped silently.
 */
export function doorbellSpeakerAutomation(input: DoorbellSpeakerAutomationInput): Record<string, unknown> {
  const domain = doorbellDomain(input.doorbellEntityId);
  const trigger = domain === 'binary_sensor'
    ? { trigger: 'state', entity_id: input.doorbellEntityId, from: 'off', to: 'on' }
    : { trigger: 'state', entity_id: input.doorbellEntityId, not_from: ['unavailable', 'unknown'], not_to: ['unavailable', 'unknown'] };
  // Sonos reads extra.volume, Music Assistant extra.announce_volume, both 0–100 (HA 2026.12 source); 0 would mean "as set"
  const volume = Math.round(Math.min(100, Math.max(1, Number.isFinite(input.volume) ? input.volume : 30)));
  const play = (entityId: string) => ({
    action: 'media_player.play_media',
    target: { entity_id: entityId },
    data: {
      media_content_id: DOORBELL_GONG_MEDIA_ID,
      media_content_type: 'music',
      announce: true,
      extra: { volume, announce_volume: volume },
    },
    continue_on_error: true,
  });
  return {
    alias: input.alias,
    description: input.description,
    mode: 'single',
    max_exceeded: 'silent',
    triggers: [trigger],
    conditions: [],
    actions: [{ parallel: input.speakers.map(play) }],
  };
}

/** The chosen speakers and volume as the automation in Home Assistant has them, or null when it is not HAPulse's. */
export function readDoorbellSpeakerAutomation(config: unknown): { speakers: string[]; volume: number } | null {
  if (!config || typeof config !== 'object') return null;
  const actions = (config as { actions?: unknown }).actions;
  const first = Array.isArray(actions) ? (actions[0] as { parallel?: unknown } | undefined) : undefined;
  if (!first || !Array.isArray(first.parallel)) return null;
  const speakers: string[] = [];
  let volume = 0;
  for (const step of first.parallel as { target?: { entity_id?: unknown }; data?: { extra?: { volume?: unknown } } }[]) {
    const id = step?.target?.entity_id;
    if (typeof id === 'string') speakers.push(id);
    const v = Number(step?.data?.extra?.volume);
    if (Number.isFinite(v)) volume = Math.round(v);
  }
  return { speakers, volume };
}
