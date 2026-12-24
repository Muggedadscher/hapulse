/**
 * [fork] The music page's rules (core `music.ts`), the same cases as the native app's `MusicTests.swift`: a home whose Sonos
 * speakers Home Assistant knows twice, once through Sonos and once through Music Assistant.
 */

import { describe, expect, it } from 'vitest';
import {
  groupLeader, headSpeaker, librarySpeaker, moveQueueTitle, musicCall, musicCompanions, musicMoves, musicPosition, musicRemaining,
  musicSpeakers, musicTime, musicZones, speakerCallRows, speakerVolume,
} from '@hapulse/core';
import type { HassEntity, MAQueueItem, MusicZone, Registries, Room, Speaker } from '@hapulse/core';

const EVERYTHING = 2 | 4 | 8 | 16 | 32 | 2048 | 32768 | 262144 | 524288;
const player = (name: string, state: string, attributes: Record<string, unknown> = {}) =>
  ({ entity_id: `media_player.${name}`, state, attributes: { supported_features: EVERYTHING, volume_level: 0.5, ...attributes } }) as unknown as HassEntity;
/** entity, integration, unique id */
type Entry = [string, string, string];
const TWICE: Entry[] = [['kitchen', 'music_assistant', 'k'], ['kitchen_sonos', 'sonos', 'k'], ['bath', 'music_assistant', 'b'], ['bath_sonos', 'sonos', 'b'], ['tv', 'cast', 't']];
const registries = (entries: Entry[]) =>
  ({ areas: [], devices: [], entities: entries.map(([name, platform, unique_id]) => ({ entity_id: `media_player.${name}`, platform, unique_id })) }) as unknown as Registries;
const room = (id: string, ...names: string[]) => ({ id, name: id, entityIds: names.map((n) => `media_player.${n}`) }) as unknown as Room;
const ROOMS = [room('kitchen', 'kitchen', 'kitchen_sonos', 'tv')];

const speakers = (entities: HassEntity[], hidden: string[] = []) => musicSpeakers(entities, registries(TWICE), ROOMS, { hidden: hidden.map((n) => `media_player.${n}`) });
const named = (list: readonly Speaker[], name: string) => list.find((s) => s.id === `media_player.${name}`)!;
const zone = (list: Speaker[]): MusicZone => musicZones(list, ROOMS)[0]!;
const levels = (calls: { data: Record<string, unknown> }[]) => calls.map((c) => Math.round(Number(c.data['volume_level']) * 100));

describe('speakers', () => {
  it('a speaker known twice stands there once and is led by the entity that plays', () => {
    const list = speakers([player('kitchen', 'idle'), player('kitchen_sonos', 'playing', { source: 'Weihnachten' }), player('tv', 'off')]);
    expect(list.map((s) => s.id)).toEqual(['media_player.kitchen', 'media_player.tv']);
    expect(list[0]!.lead.entity.entity_id).toBe('media_player.kitchen_sonos');
    expect(list[0]!.assistant?.entity.entity_id).toBe('media_player.kitchen');
    expect(musicCall.playPause(list[0]!)).toMatchObject({ service: 'media_pause', entityId: 'media_player.kitchen_sonos' });
  });

  it('hiding one of the two keeps the speaker, and the library still plays on it', () => {
    const list = speakers([player('kitchen', 'idle'), player('kitchen_sonos', 'idle')], ['kitchen']);
    expect(list[0]!.hidden).toBe(false);
    expect(librarySpeaker(list, null)?.id).toBe('media_player.kitchen');
    expect(speakers([player('kitchen', 'idle'), player('kitchen_sonos', 'idle')], ['kitchen', 'kitchen_sonos'])[0]!.hidden).toBe(true);
  });

  it('music goes before the sound of the television, a choice before both', () => {
    const list = speakers([player('bath', 'playing', { media_title: 'Clover' }), player('kitchen', 'playing', { source: 'TV' })]);
    expect(headSpeaker(list, null)?.id).toBe('media_player.bath');
    expect(headSpeaker(list, 'media_player.kitchen')?.id).toBe('media_player.kitchen');
    expect(headSpeaker([], null)).toBeNull();
  });
});

describe('volume', () => {
  it('moving the volume of a muted speaker lets it sound again, after the volume', () => {
    const [muted] = speakers([player('kitchen', 'playing', { is_volume_muted: true })]);
    expect(speakerVolume(muted!)).toBe(0);
    expect(musicCall.volume(muted!, 0.2).map((c) => c.service)).toEqual(['volume_set', 'volume_mute']);
    expect(musicCall.volume(muted!, 0).map((c) => c.service)).toEqual(['volume_set']);
    expect(musicCall.volume(muted!, NaN)).toEqual([]);
  });

  it('a room keeps the difference between its speakers', () => {
    const z = zone(speakers([player('kitchen', 'playing', { volume_level: 0.2 }), player('tv', 'playing', { volume_level: 0.6 })]));
    expect(Math.round(z.volume * 100)).toBe(40);
    expect(levels(musicCall.zoneVolume(z, 0.2))).toEqual([10, 30]);
    expect(levels(musicCall.zoneVolume(z, 0.7))).toEqual([60, 80]);
    expect(levels(musicCall.zoneVolume(z, 1))).toEqual([100, 100]);
    expect(levels(musicCall.zoneVolume(z, 0))).toEqual([0, 0]);
  });

  it('a single muted speaker stays muted, a wholly muted room sounds again', () => {
    const one = zone(speakers([player('kitchen', 'playing', { is_volume_muted: true }), player('tv', 'playing')]));
    expect(musicCall.zoneVolume(one, 0.8).map((c) => c.entityId)).toEqual(['media_player.tv']);
    const all = zone(speakers([player('kitchen', 'playing', { is_volume_muted: true }), player('tv', 'playing', { is_volume_muted: true })]));
    expect(all.volume).toBe(0);
    expect(speakerCallRows(musicCall.zoneVolume(all, 0.3)).map((row) => row.map((c) => c.service))).toEqual([['volume_set', 'volume_mute'], ['volume_set', 'volume_mute']]);
  });
});

describe('together and elsewhere', () => {
  const group = ['media_player.bath', 'media_player.kitchen'];
  it('only speakers of the integration that plays can join, and the group is led by its first', () => {
    const list = speakers([player('kitchen', 'playing', { media_title: 'Clover', group_members: group }), player('bath', 'playing', { group_members: group }), player('bath_sonos', 'idle'), player('tv', 'idle')]);
    const head = named(list, 'kitchen');
    const companions = musicCompanions(head, list);
    expect(companions.map((c) => [c.entityId, c.joined])).toEqual([['media_player.bath', true]]);
    expect(groupLeader(head)).toBe('media_player.bath');
    expect(musicCall.toggleCompanion(companions[0]!, head)).toMatchObject({ service: 'unjoin', entityId: 'media_player.bath' });
    expect(musicMoves(head, list, companions)).toEqual([]); // it plays there already
  });

  it('a paused queue moves paused', () => {
    const list = speakers([player('kitchen', 'paused', { media_title: 'Clover' }), player('bath', 'idle')]);
    const head = named(list, 'kitchen');
    const [to] = musicMoves(head, list, musicCompanions(head, list));
    expect(musicCall.move(head, to!)).toEqual({ domain: 'music_assistant', service: 'transfer_queue', entityId: 'media_player.bath', data: { source_player: 'media_player.kitchen', auto_play: false } });
  });
});

describe('time and queue', () => {
  it('the time goes on while it plays and never past the end', () => {
    const at = { media_position: 170, media_duration: 180, media_position_updated_at: '2026-12-24T10:00:00Z' };
    const now = Date.parse('2026-12-24T10:00:05Z');
    expect(musicPosition(player('kitchen', 'playing', at), now)).toBe(175);
    expect(musicPosition(player('kitchen', 'paused', at), now)).toBe(170);
    expect(musicPosition(player('kitchen', 'playing', at), now + 60_000)).toBe(180);
    expect([musicTime(5), musicTime(9720), musicRemaining(175, 180)]).toEqual(['0:05', '2:42:00', '−0:05']);
  });

  it('a title never goes before one the player holds', () => {
    const titles = ['a', 'b', 'c', 'd'].map((id): MAQueueItem => ({ id, name: id, image: null, artist: null }));
    const order = (from: number, to: number) => moveQueueTitle(titles, 1, from, to)?.titles.map((t) => t.id).join('');
    expect(order(3, 0)).toBe('adbc');
    expect(moveQueueTitle(titles, 1, 3, 0)?.by).toBe(-2);
    expect(order(1, 9)).toBe('acdb');
    expect([moveQueueTitle(titles, 1, 0, 2), moveQueueTitle(titles, 1, 2, 2), moveQueueTitle(titles, null, 2, 3)]).toEqual([null, null, null]);
  });
});
