/**
 * [fork] The music page's speakers and what its head, rooms and queue show, by the native app's rules
 * (`HAPulseKit/Home/Music.swift`, `MusicCalls.swift`, `MusicText.swift`, `MusicQueueEdit.swift`; docs/GLEICHSTAND.md "Musik").
 * A speaker that Home Assistant knows twice, through its own integration and through Music Assistant, is one.
 */

import type { MAEnqueueMode, MAMediaItem, MAQueueItem } from './musicAssistant.js';
import type { HassEntity, Registries, Room } from './types.js';

const ASSISTANT = 'music_assistant';

/** Bits of a media player's `supported_features`. */
export const MEDIA_FEATURE = {
  seek: 2, volume: 4, mute: 8, previous: 16, next: 32, source: 2048, shuffle: 32768, repeat: 262144, grouping: 524288,
} as const;

/** One entity of a speaker. */
export interface SpeakerMember {
  entity: HassEntity;
  platform: string | undefined;
  /** hidden in the settings */
  hidden: boolean;
}

export interface Speaker {
  /** stays the same whatever plays: Music Assistant's entity first, then by id */
  id: string;
  members: SpeakerMember[];
  name: string;
  roomId: string | null;
  /** hidden in the settings altogether */
  hidden: boolean;
  /**
   * The entity whose state counts and which gets the commands: the one that plays (a Sonos with its own favourite plays
   * without Music Assistant), Music Assistant's when both say the same.
   */
  lead: SpeakerMember;
  /** Where the library plays, also when hidden: people hide the second entity to tidy up. */
  assistant: SpeakerMember | null;
}

export type SpeakerCall = { domain: string; service: string; data: Record<string, unknown>; entityId: string };

const text = (v: unknown): string | null => (typeof v === 'string' && v !== '' ? v : null);
const num = (v: unknown): number | null => (typeof v === 'number' && Number.isFinite(v) ? v : null);
const strings = (v: unknown): string[] => (Array.isArray(v) ? v.filter((x): x is string => typeof x === 'string') : []);
const attr = (s: Speaker, key: string): unknown => s.lead.entity.attributes[key];

export const memberCan = (m: SpeakerMember, feature: keyof typeof MEDIA_FEATURE): boolean =>
  ((num(m.entity.attributes['supported_features']) ?? 0) & MEDIA_FEATURE[feature]) !== 0;
export const speakerCan = (s: Speaker, feature: keyof typeof MEDIA_FEATURE): boolean => memberCan(s.lead, feature);
const answers = (m: SpeakerMember) => m.entity.state !== 'unavailable';

function rank(m: SpeakerMember): number {
  switch (m.entity.state) {
    case 'playing': return 5;
    case 'buffering': return 4;
    case 'paused': return 3;
    case 'unavailable': return 0;
    case 'off': case 'standby': case 'unknown': return 1;
    default: return 2; // idle, on
  }
}

// ---- what a speaker says ----

export const speakerAvailable = (s: Speaker) => answers(s.lead);
export const speakerPlaying = (s: Speaker) => s.lead.entity.state === 'playing';
export const speakerPaused = (s: Speaker) => s.lead.entity.state === 'paused';
/** between two titles, or before the first sound */
export const speakerLoading = (s: Speaker) => s.lead.entity.state === 'buffering';
/** The television's sound through the speaker (Sonos and Music Assistant name it "TV"), not music. */
export const speakerIsTV = (s: Speaker) => attr(s, 'source') === 'TV' || attr(s, 'app_id') === 'tv';
/** In use, as the overview's chip counts: also paused, loading or switched on. */
export const speakerActive = (s: Speaker) => ['playing', 'paused', 'buffering', 'on'].includes(s.lead.entity.state);

/**
 * For its symbol: a television, or a speaker that plays its sound. Music Assistant calls every player a speaker, so the
 * name counts too ("Fernseher Schlafzimmer", "Wohnzimmer TV").
 */
export function speakerIsTelevision(s: Speaker): boolean {
  if (speakerIsTV(s) || s.members.some((m) => m.entity.attributes['device_class'] === 'tv')) return true;
  return s.name.toLowerCase().split(/[^\p{L}]+/u).some((w) => w === 'tv' || /^(fernseh|televis|télévis)/.test(w));
}

export const speakerTitle = (s: Speaker) => text(attr(s, 'media_title'));
export const speakerArtist = (s: Speaker) => text(attr(s, 'media_artist'));
export const speakerAlbum = (s: Speaker) => text(attr(s, 'media_album_name'));
/** The cover shows while something plays or pauses; the television's sound has none. */
export const speakerShowsCover = (s: Speaker) => (speakerPlaying(s) || speakerPaused(s) || speakerLoading(s)) && !speakerIsTV(s);
export const speakerPicture = (s: Speaker) => (speakerShowsCover(s) ? text(attr(s, 'entity_picture')) : null);

/** 0…1 as reported, also while muted */
const level = (s: Speaker) => num(attr(s, 'volume_level')) ?? 0;
export const speakerMuted = (s: Speaker) => attr(s, 'is_volume_muted') === true;
/** what the slider shows */
export const speakerVolume = (s: Speaker) => (speakerMuted(s) ? 0 : level(s));
export const speakerShuffle = (s: Speaker) => attr(s, 'shuffle') === true;
export function speakerRepeat(s: Speaker): 'off' | 'all' | 'one' {
  const mode = attr(s, 'repeat');
  return mode === 'all' || mode === 'one' ? mode : 'off';
}

export interface SpeakerSource {
  name: string;
  entityId: string;
  /** Sonos lists its favourites as sources */
  favorite: boolean;
}

/**
 * The sources of all its entities, each name once and at the entity that offers it itself: a Sonos keeps its favourites
 * beside Music Assistant's queue.
 */
export function speakerSources(s: Speaker): SpeakerSource[] {
  const own = s.members.filter((m) => m !== s.assistant);
  const out: SpeakerSource[] = [];
  for (const m of s.assistant ? [...own, s.assistant] : own) {
    if (!answers(m) || !memberCan(m, 'source')) continue;
    for (const name of strings(m.entity.attributes['source_list'])) {
      if (!out.some((o) => o.name === name)) out.push({ name, entityId: m.entity.entity_id, favorite: m.platform === 'sonos' });
    }
  }
  return out;
}
export const speakerSource = (s: Speaker) => text(attr(s, 'source'));

// ---- the speakers ----

export interface SpeakerOptions {
  hidden: readonly string[];
  /** the user's own name for an entity (settings) */
  ownName?: (entityId: string) => string | null | undefined;
  /** the demo home: every player is Music Assistant's */
  demo?: boolean;
}

const byName = (a: Speaker, b: Speaker) => {
  const [x, y] = [a.name.toLowerCase(), b.name.toLowerCase()];
  return x < y ? -1 : x > y ? 1 : a.id < b.id ? -1 : 1;
};

/**
 * All media players as speakers, hidden ones included. Two entities are one speaker when Music Assistant's carries the
 * same `unique_id` as the other's: it takes over the id of the integration it plays through.
 */
export function musicSpeakers(
  entities: readonly HassEntity[], registries: Registries | null | undefined, rooms: readonly Room[], options: SpeakerOptions,
): Speaker[] {
  const players = entities.filter((e) => e.entity_id.startsWith('media_player.')).sort((a, b) => (a.entity_id < b.entity_id ? -1 : 1));
  const entries = new Map((registries?.entities ?? []).filter((e) => e.entity_id.startsWith('media_player.')).map((e) => [e.entity_id, e]));
  const platformOf = (id: string) => (options.demo ? ASSISTANT : entries.get(id)?.platform);
  const twin = new Map<string, string>(); // unique id → Music Assistant's entity
  for (const { entity_id: id } of players) {
    const unique = entries.get(id)?.unique_id;
    if (platformOf(id) === ASSISTANT && unique && !twin.has(unique)) twin.set(unique, id);
  }
  const groups = new Map<string, SpeakerMember[]>();
  for (const entity of players) {
    const id = entity.entity_id;
    const first = platformOf(id) === ASSISTANT ? id : (twin.get(entries.get(id)?.unique_id ?? '') ?? id);
    const member = { entity, platform: platformOf(id), hidden: options.hidden.includes(id) };
    groups.set(first, [...(groups.get(first) ?? []), member]);
  }
  const roomOf = new Map<string, string>();
  for (const room of rooms) for (const id of room.entityIds) if (!roomOf.has(id)) roomOf.set(id, room.id);

  return [...groups].map(([first, found]): Speaker => {
    const members = [...found.filter((m) => m.entity.entity_id === first), ...found.filter((m) => m.entity.entity_id !== first)];
    const shown = members.filter((m) => !m.hidden);
    const from = shown.length > 0 ? shown : members;
    const pick = <T>(list: SpeakerMember[], of: (id: string) => T | null | undefined) =>
      list.map((m) => of(m.entity.entity_id)).find((v) => v != null) ?? null;
    return {
      id: first,
      members,
      name: pick([...shown, ...members], (id) => options.ownName?.(id) || null) ?? text(from[0]!.entity.attributes['friendly_name']) ?? first,
      roomId: pick(members, (id) => roomOf.get(id)),
      hidden: shown.length === 0,
      lead: from.reduce((a, b) => (rank(b) > rank(a) ? b : a)),
      assistant: members.find((m) => m.platform === ASSISTANT) ?? null,
    };
  }).sort(byName);
}

/** The order of the list: what plays, what is paused, the rest. */
export function orderSpeakers(speakers: readonly Speaker[]): Speaker[] {
  const place = (s: Speaker) => (speakerPlaying(s) ? 0 : speakerPaused(s) ? 1 : 2);
  return [...speakers].sort((a, b) => place(a) - place(b));
}

/**
 * Whom the head shows: the chosen one, else music that plays, then the television's sound, then what is paused, then the
 * one used last, then the first that answers.
 */
export function headSpeaker(speakers: readonly Speaker[], chosen: string | null, remembered: string | null = null): Speaker | null {
  const known = (id: string | null) => (id ? speakers.find((s) => s.members.some((m) => m.entity.entity_id === id)) : undefined);
  const last = known(remembered);
  return known(chosen)
    ?? speakers.find((s) => (speakerPlaying(s) || speakerLoading(s)) && !speakerIsTV(s))
    ?? speakers.find(speakerPlaying)
    ?? speakers.find(speakerPaused)
    ?? (last && speakerAvailable(last) ? last : undefined)
    ?? speakers.find(speakerAvailable) ?? speakers[0] ?? null;
}

/** Where the library plays: the remembered player while it answers, else one that plays, else the first. */
export function librarySpeaker(speakers: readonly Speaker[], remembered: string | null): Speaker | null {
  const able = speakers.filter((s) => s.assistant).sort((a, b) => (a.assistant!.entity.entity_id < b.assistant!.entity.entity_id ? -1 : 1));
  const up = able.filter((s) => answers(s.assistant!));
  const from = up.length > 0 ? up : able;
  return from.find((s) => s.assistant!.entity.entity_id === remembered) ?? from.find((s) => s.assistant!.entity.state === 'playing') ?? from[0] ?? null;
}

// ---- rooms ----

/** A room with its speakers and one volume for all that play there. */
export interface MusicZone {
  roomId: string;
  /** those that answer, in the order of `orderSpeakers` */
  speakers: Speaker[];
  playing: Speaker[];
  /** the playing ones whose volume can be set */
  audible: Speaker[];
  /** the audible ones that can be muted */
  mutable: Speaker[];
  /** every one of them that can be muted is */
  muted: boolean;
  /** the average of those that sound, 0 while muted */
  volume: number;
}

export function musicZones(speakers: readonly Speaker[], rooms: readonly Room[]): MusicZone[] {
  const up = orderSpeakers(speakers.filter(speakerAvailable));
  return rooms.flatMap((room) => {
    const own = up.filter((s) => s.roomId === room.id);
    if (own.length === 0) return [];
    const playing = own.filter(speakerPlaying);
    const audible = playing.filter((s) => speakerCan(s, 'volume'));
    const mutable = audible.filter((s) => speakerCan(s, 'mute'));
    const zone = { roomId: room.id, speakers: own, playing, audible, mutable, muted: mutable.length > 0 && mutable.every(speakerMuted) };
    return [{ ...zone, volume: zone.muted ? 0 : zoneLevel(zone) }];
  });
}

/** the audible ones that sound; all of them while the whole room is muted */
const sounding = (z: Pick<MusicZone, 'audible' | 'muted'>) => (z.muted ? z.audible : z.audible.filter((s) => !speakerMuted(s)));
function zoneLevel(z: Pick<MusicZone, 'audible' | 'muted'>): number {
  const list = sounding(z);
  return list.length === 0 ? 0 : list.reduce((sum, s) => sum + level(s), 0) / list.length;
}

// ---- groups ----

/** A speaker that can play along with another one, through the entity of the same integration. */
export interface MusicCompanion {
  speaker: Speaker;
  entityId: string;
  joined: boolean;
}

const groupMembers = (m: SpeakerMember) => strings(m.entity.attributes['group_members']);

/**
 * Who can play together with `speaker`: what answers, groups and belongs to the integration of the entity that plays.
 * Hidden ones too: hiding tidies the page, the speaker still exists.
 */
export function musicCompanions(speaker: Speaker, all: readonly Speaker[]): MusicCompanion[] {
  const { lead } = speaker;
  if (!memberCan(lead, 'grouping')) return [];
  const joined = groupMembers(lead);
  return all.filter((s) => s.id !== speaker.id).flatMap((other) => {
    const m = other.members.find((x) => answers(x) && memberCan(x, 'grouping') && (!lead.platform || !x.platform || x.platform === lead.platform));
    return m ? [{ speaker: other, entityId: m.entity.entity_id, joined: joined.includes(m.entity.entity_id) }] : [];
  });
}

/**
 * The entity that leads the group `speaker` plays in, its own without a group. Both integrations name the leader first; a
 * player that only follows cannot take others in.
 */
export function groupLeader(speaker: Speaker): string {
  const id = speaker.lead.entity.entity_id;
  const group = groupMembers(speaker.lead);
  return group.length > 1 && group.includes(id) ? group[0]! : id;
}

/**
 * Where the queue can go: only Music Assistant's own, while it is what plays or pauses, and not to a speaker that plays
 * along anyway.
 */
export function musicMoves(head: Speaker, shown: readonly Speaker[], companions: readonly MusicCompanion[]): Speaker[] {
  if (head.lead !== head.assistant || speakerIsTV(head) || !speakerTitle(head) || !(speakerPlaying(head) || speakerPaused(head))) return [];
  const along = companions.filter((c) => c.joined).map((c) => c.speaker.id);
  return shown.filter((s) => s.assistant && s.id !== head.id && answers(s.assistant) && !along.includes(s.id));
}

// ---- time ----

/** Seconds played: the last report plus the time since, while it plays; never past the end. */
export function musicPosition(e: HassEntity, now: number): number {
  const at = num(e.attributes['media_position']);
  if (at === null) return 0;
  const since = e.state === 'playing' ? Date.parse(String(e.attributes['media_position_updated_at'])) : NaN;
  const p = Number.isNaN(since) ? at : at + (now - since) / 1000;
  return Math.max(0, Math.min(p, num(e.attributes['media_duration']) ?? 0));
}

/** `3:07`, `1:02:09` */
export function musicTime(seconds: number): string {
  if (!Number.isFinite(seconds) || seconds < 0) return '0:00';
  const s = Math.floor(seconds);
  const two = (n: number) => String(n).padStart(2, '0');
  return s >= 3600 ? `${Math.floor(s / 3600)}:${two(Math.floor((s % 3600) / 60))}:${two(s % 60)}` : `${Math.floor(s / 60)}:${two(s % 60)}`;
}
/** `−1:08` */
export const musicRemaining = (position: number, length: number) => `−${musicTime(Math.max(0, length - position))}`;

// ---- words ----

type Translate = (key: string, vars?: Record<string, string | number>) => string;
const joinedWords = (parts: (string | null)[]) => parts.filter(Boolean).join(' · ');

/** The state in one word ("Bereit"); what plays only says so when it has no title. */
export function speakerState(s: Speaker, t: Translate): string {
  switch (s.lead.entity.state) {
    case 'playing': return speakerIsTV(s) ? 'TV' : t('music.state.playing');
    case 'paused': return t('music.state.paused');
    case 'buffering': return t('music.state.loading');
    case 'off': case 'standby': return t('music.state.off');
    case 'unavailable': return t('music.state.unreachable');
    default: return t('music.state.ready');
  }
}

/**
 * The line under a speaker's name: what plays ("Champagne Poetry · Drake", "TV"), else its state, paused with the title. A
 * speaker without a room says so, so that two of one name can be told apart.
 */
export function speakerLine(s: Speaker, t: Translate): string {
  const title = speakerIsTV(s) ? null : speakerTitle(s);
  const what = speakerPlaying(s) && title ? [title, speakerArtist(s)]
    : speakerPaused(s) && !speakerIsTV(s) ? [speakerState(s, t), title, speakerArtist(s)]
      : [speakerState(s, t)];
  return joinedWords([s.roomId === null ? t('music.noRoom') : null, ...what]);
}

/**
 * The line under a room's name: the title, how many play when they play different things, else the state of the speaker
 * that comes first.
 */
export function zoneLine(z: MusicZone, t: Translate): string {
  const first = z.speakers[0]!;
  if (z.playing.length === 0) return speakerState(first, t);
  const titles = new Set(z.playing.map(speakerTitle).filter((x) => x !== null));
  if (titles.size === 1 && !z.playing.some(speakerIsTV)) return [...titles][0]!;
  return z.playing.length === 1 ? speakerState(first, t) : t('music.zones.playingCount', { count: z.playing.length });
}

/**
 * How strongly the blurred cover may shine through the head's card, so that its text stays readable on every cover: at most
 * the design's strength (34 % light, 50 % dark), less on covers that are very dark in light mode or very light in dark
 * mode. `darkest`, `lightest`: the extremes of the blurred cover, 0…1.
 */
export function backdropOpacity(darkest: number, lightest: number, dark: boolean): number {
  // the card's grey, and the grey it may reach at most: secondary text keeps 4.5:1 there
  const [card, limit, full] = dark ? [0.11, 0.33, 0.5] : [1, 0.75, 0.34];
  const far = dark ? lightest : darkest;
  const distance = Math.abs(far - card);
  if (!(distance > 0) || (dark ? far <= card : far >= card)) return full;
  return Math.min(full, Math.abs(limit - card) / distance);
}

// ---- service calls: every change the page makes in Home Assistant ----

const call = (service: string, entityId: string, data: Record<string, unknown> = {}, domain = 'media_player'): SpeakerCall =>
  ({ domain, service, data, entityId });
const leadCall = (service: string, s: Speaker, data?: Record<string, unknown>) => call(service, s.lead.entity.entity_id, data);
const unit = (v: number) => Math.min(1, Math.max(0, v));

const NEXT_REPEAT = { off: 'all', all: 'one', one: 'off' } as const;

export const musicCall = {
  playPause: (s: Speaker) => leadCall(speakerPlaying(s) ? 'media_pause' : 'media_play', s),
  previous: (s: Speaker) => leadCall('media_previous_track', s),
  next: (s: Speaker) => leadCall('media_next_track', s),
  seek: (s: Speaker, seconds: number) => leadCall('media_seek', s, { seek_position: Math.max(0, seconds) }),
  toggleShuffle: (s: Speaker) => leadCall('shuffle_set', s, { shuffle: !speakerShuffle(s) }),
  nextRepeat: (s: Speaker) => leadCall('repeat_set', s, { repeat: NEXT_REPEAT[speakerRepeat(s)] }),
  select: (source: SpeakerSource) => call('select_source', source.entityId, { source: source.name }),
  toggleMute: (s: Speaker) => mute(s, !speakerMuted(s)),
  toggleZoneMute: (z: MusicZone) => z.mutable.map((s) => mute(s, !z.muted)),

  /**
   * What moving a volume line does: the new volume, and a muted speaker sounds again (as on an iPhone), after the volume,
   * so that it never comes back at the old loudness.
   */
  volume(s: Speaker, volume: number): SpeakerCall[] {
    if (!speakerCan(s, 'volume') || !Number.isFinite(volume)) return [];
    const set = leadCall('volume_set', s, { volume_level: unit(volume) });
    return speakerMuted(s) && speakerCan(s, 'mute') && volume > 0 ? [set, mute(s, false)] : [set];
  },

  /**
   * A new volume for the room: every speaker keeps its place among the others, quieter ones stay quieter (as Apple's
   * AirPlay does). The room sounds again when all of it was muted; a single muted speaker is left alone.
   */
  zoneVolume(z: MusicZone, volume: number): SpeakerCall[] {
    if (!Number.isFinite(volume)) return [];
    const to = unit(volume), from = zoneLevel(z);
    const calls = sounding(z).map((s) => {
      const v = to <= from ? (from > 0 ? (level(s) * to) / from : 0) : level(s) + ((1 - level(s)) * (to - from)) / (1 - from);
      return leadCall('volume_set', s, { volume_level: unit(v) });
    });
    return z.muted && volume > 0 ? [...calls, ...z.mutable.map((s) => mute(s, false))] : calls;
  },

  /** Lets `companion` play along with `leader`, or takes it out again. */
  toggleCompanion: (c: MusicCompanion, leader: Speaker) =>
    c.joined ? call('unjoin', c.entityId) : call('join', groupLeader(leader), { group_members: [c.entityId] }),

  /** Moves the queue, which goes on there as it was here, playing or paused; null when one of the two is not Music Assistant's. */
  move(from: Speaker, to: Speaker): SpeakerCall | null {
    const [a, b] = [from.assistant?.entity.entity_id, to.assistant?.entity.entity_id];
    return !a || !b || a === b ? null : call('transfer_queue', b, { source_player: a, auto_play: speakerPlaying(from) }, ASSISTANT);
  },

  play: (item: MAMediaItem, s: Speaker, enqueue: MAEnqueueMode): SpeakerCall | null =>
    s.assistant && call('play_media', s.assistant.entity.entity_id, { media_id: item.uri, media_type: item.media_type, enqueue }, ASSISTANT),
};

function mute(s: Speaker, on: boolean): SpeakerCall {
  return leadCall('volume_mute', s, { is_volume_muted: on });
}

/**
 * The calls of one tap as one row per player: the players do not wait for each other, and what one refuses ends only its
 * own row (no unmuting when the volume before it failed).
 */
export function speakerCallRows(calls: readonly SpeakerCall[]): SpeakerCall[][] {
  const rows = new Map<string, SpeakerCall[]>();
  for (const c of calls) rows.set(c.entityId, [...(rows.get(c.entityId) ?? []), c]);
  return [...rows.values()];
}

// ---- the queue's window ----

/**
 * What the queue's window may change: the titles after the one that plays, as far as the player does not hold them yet.
 * `first`: the first index of the list that can be changed; null: nothing can.
 */
export const queueAllows = (first: number | null, index: number, item: MAQueueItem | undefined): boolean =>
  first !== null && index >= first && !!item?.id;

/** Moves the title at `from` to `to`, never before a held one; `by`: how far it went. Null: it stays where it is. */
export function moveQueueTitle(titles: readonly MAQueueItem[], first: number | null, from: number, to: number): { titles: MAQueueItem[]; id: string; by: number } | null {
  const item = titles[from];
  if (first === null || !item?.id || !queueAllows(first, from, item)) return null;
  const target = Math.min(Math.max(to, first), titles.length - 1);
  if (target === from) return null;
  const next = titles.filter((_, i) => i !== from);
  next.splice(target, 0, item);
  return { titles: next, id: item.id, by: target - from };
}
