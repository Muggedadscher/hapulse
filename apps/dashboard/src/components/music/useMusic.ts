/**
 * [fork] What the music page remembers while it is open, "Alle" included (as `MusicModel` in the native app): the speaker
 * in its head, the search, the library's lists and the queue. The speakers come from Home Assistant's entities (core
 * music.ts); every change goes out as a service call (ha/music.ts).
 */

import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { useShallow } from 'zustand/react/shallow';
import {
  MA_MEDIA_TYPES, headSpeaker, librarySpeaker, musicCall, musicSpeakers, musicZones, orderSpeakers, speakerAvailable, speakerIsTV,
  speakerPicture, speakerPlaying, speakerTitle,
} from '@hapulse/core';
import type { MAEnqueueMode, MAMediaItem, MAQueueItem, MAQueueSnapshot, MusicZone, Speaker, SpeakerCall } from '@hapulse/core';
import { useMusicAssistant } from '../../ha/hooks';
import { readLibrary, readUpNext, searchMusic, sendSpeakerCall, sendSpeakerCalls } from '../../ha/music';
import type { MusicFinds } from '../../ha/music';
import { useConnectionStore } from '../../stores/connectionStore';
import { useEntityStore } from '../../stores/entityStore';
import { useSettingsStore } from '../../stores/settingsStore';
import { useToastStore } from '../../stores/toastStore';
import { useCoverOf } from './Cover';

/** Titles read ahead of the one that plays, for the tallest layout. */
export const MUSIC_AHEAD = 10;
/** A shelf's first entries; the rest stands behind "Alle". */
const SHELF = 20;
const TYPING_RESTS_MS = 400;

/** All media players as speakers, hidden ones included: groups and the library count them. */
export function useSpeakers(): Speaker[] {
  const players = useEntityStore(useShallow((s) => Object.values(s.entities).filter((e) => e.entity_id.startsWith('media_player.'))));
  const registries = useEntityStore((s) => s.registries);
  const rooms = useEntityStore((s) => s.rooms);
  const demo = useConnectionStore((s) => s.demo);
  const hidden = useSettingsStore((s) => s.customization.hiddenEntities);
  const overrides = useSettingsStore((s) => s.customization.entityOverrides);
  return useMemo(
    () => musicSpeakers(players, registries, rooms, { hidden, demo, ownName: (id) => overrides[id]?.name }),
    [players, registries, rooms, hidden, demo, overrides],
  );
}

/** The ways to play an entry the page offers. */
type PlayHow = Exclude<MAEnqueueMode, 'replace_next'>;

export type LoadPhase = 'loading' | 'ready' | 'failed';

interface QueueState {
  /** the player it belongs to */
  of: string | null;
  queue: MAQueueSnapshot | null;
  upNext: MAQueueItem[];
  /** its first answer is there, or has failed */
  read: boolean;
}
const NO_QUEUE: QueueState = { of: null, queue: null, upNext: [], read: false };

export interface MusicModel {
  all: Speaker[];
  shown: Speaker[];
  head: Speaker | null;
  /**
   * Where the library plays: the speaker the user chose, else the one used last. Never one that is in the head only because
   * it plays: a tap on an album would end what someone else is listening to.
   */
  target: Speaker | null;
  zones: MusicZone[];
  /** the list "Player": all that answer but the one in the head */
  players: Speaker[];
  unreachable: Speaker[];

  choose: (s: Speaker) => void;
  /** Keeps `s` in the head: without it the head would go on to the next speaker that plays after a tap on pause. */
  hold: (s: Speaker) => void;
  send: (calls: SpeakerCall | readonly SpeakerCall[]) => void;
  move: (from: Speaker, to: Speaker) => void;
  play: (item: MAMediaItem, how?: PlayHow) => void;

  queue: QueueState;
  /** titles of the queue that are still on their way: as many as the last time */
  coming: number;
  queueChanges: number;
  queueChanged: () => void;

  /** Music Assistant's library is there and shown */
  library: boolean;
  configEntryId: string | null;
  shelves: MusicFinds | null;
  libraryPhase: LoadPhase;
  favorites: boolean;
  setFavorites: (on: boolean) => void;
  query: string;
  setQuery: (q: string) => void;
  found: MusicFinds | null;
  /** what `found` was searched for */
  foundFor: string;
  searchPhase: LoadPhase;
  retry: () => void;
}

/** The library's shelves as last read (not the favorites), for the time until they are read again. */
let keptShelves: { of: string; shelves: MusicFinds } | null = null;
export const lastShelves = (configEntryId: string | null): MusicFinds | null => (keptShelves && keptShelves.of === configEntryId ? keptShelves.shelves : null);

/** How many titles were ahead in a player's queue, for their places until it is read again. */
const keptAhead = new Map<string, number>();

/** `wants`: the parts of the page that need Music Assistant and are shown. */
export function useMusic(wants: { library: boolean; queue: boolean }): MusicModel {
  const all = useSpeakers();
  const rooms = useEntityStore((s) => s.rooms);
  const remembered = useSettingsStore((s) => s.customization.libraryPlayerId);
  const updateCustomization = useSettingsStore((s) => s.updateCustomization);
  const say = useToastStore((s) => s.say);
  const configEntryId = useMusicAssistant()?.configEntryId ?? null;

  const [chosen, setChosen] = useState<string | null>(null);
  const [held, setHeld] = useState<string | null>(null);
  /** counts choices and plays: an answer that comes late does not undo what was chosen after it */
  const choices = useRef(0);

  const speakers = useMemo(() => {
    const shown = all.filter((s) => !s.hidden);
    const head = headSpeaker(shown, held, remembered);
    const own = shown.find((s) => s.id === chosen && s.assistant && s.assistant.entity.state !== 'unavailable');
    return {
      all,
      shown,
      head,
      target: own ?? librarySpeaker(all, remembered),
      zones: musicZones(shown, rooms),
      players: orderSpeakers(shown.filter((s) => speakerAvailable(s) && s.id !== head?.id)),
      unreachable: shown.filter((s) => !speakerAvailable(s)),
    };
  }, [all, rooms, held, chosen, remembered]);
  const { head, target } = speakers;

  /** It is also where the library plays from now on, on all of the user's devices. */
  const choose = useCallback((s: Speaker) => {
    choices.current += 1;
    setChosen(s.id);
    setHeld(s.id);
    const player = s.assistant?.entity.entity_id;
    if (player && player !== useSettingsStore.getState().customization.libraryPlayerId) updateCustomization({ libraryPlayerId: player });
  }, [updateCustomization]);
  const hold = useCallback((s: Speaker) => setHeld(s.id), []);
  const send = useCallback((calls: SpeakerCall | readonly SpeakerCall[]) => sendSpeakerCalls([calls].flat()), []);

  // ---- queue ----
  const [queueChanges, setQueueChanges] = useState(0);
  const [refreshes, setRefreshes] = useState(0);
  const [queue, setQueue] = useState<QueueState>(NO_QUEUE);
  // only Music Assistant's own queue, and only while it is what plays: a Sonos with the television's sound still has an old one
  const lead = wants.queue && head && head.lead === head.assistant && !speakerIsTV(head) && speakerAvailable(head) ? head.lead.entity : null;
  const queuePlayer = lead?.entity_id ?? null;
  const playing = lead ? ['media_title', 'media_content_id', 'shuffle', 'repeat'].map((k) => String(lead.attributes[k])).join('\u0000') : '';
  useEffect(() => {
    if (!queuePlayer) {
      setQueue(NO_QUEUE);
      return undefined;
    }
    let current = true;
    setQueue((q) => (q.of === queuePlayer ? q : { ...NO_QUEUE, of: queuePlayer }));
    readUpNext(queuePlayer, MUSIC_AHEAD).then(
      (answer) => {
        if (!current) return;
        keptAhead.set(queuePlayer, answer?.titles.length ?? 0);
        setQueue({ of: queuePlayer, queue: answer?.queue ?? null, upNext: answer?.titles ?? [], read: true });
      },
      (err: unknown) => {
        console.warn('[HAPulse] music assistant: get_queue failed:', err);
        if (current) setQueue((q) => ({ ...q, read: true })); // what is shown stays
      },
    );
    return () => {
      current = false;
    };
  }, [queuePlayer, playing, queueChanges, refreshes]);
  const coming = queuePlayer && !(queue.of === queuePlayer && queue.read) ? keptAhead.get(queuePlayer) ?? MUSIC_AHEAD : 0;
  const queueChanged = useCallback(() => setQueueChanges((n) => n + 1), []);

  // ---- library ----
  const library = wants.library && configEntryId !== null;
  const [shelves, setShelves] = useState<MusicFinds | null>(null);
  const [libraryPhase, setLibraryPhase] = useState<LoadPhase>('loading');
  const [favorites, setFavorites] = useState(false);
  useEffect(() => {
    if (!library) return undefined;
    let current = true;
    void Promise.all(MA_MEDIA_TYPES.map((kind) => readLibrary(configEntryId!, kind, { limit: SHELF, favorite: favorites }))).then((lists) => {
      if (!current) return;
      // one kind that fails (a provider that is offline) does not take the others away
      setLibraryPhase(lists.every((l) => l === null) ? 'failed' : 'ready');
      const read = Object.fromEntries(MA_MEDIA_TYPES.map((kind, i) => [kind, lists[i] ?? []])) as MusicFinds;
      if (!favorites && lists.every((l) => l !== null)) keptShelves = { of: configEntryId!, shelves: read };
      setShelves(read);
    });
    return () => {
      current = false;
    };
  }, [library, configEntryId, favorites, refreshes]);

  // ---- search ----
  const [query, setQuery] = useState('');
  const name = library ? query.trim() : '';
  const [search, setSearch] = useState<{ found: MusicFinds | null; for: string; phase: LoadPhase }>({ found: null, for: '', phase: 'ready' });
  useEffect(() => {
    if (name === '') {
      setSearch({ found: null, for: '', phase: 'ready' });
      return undefined;
    }
    let current = true;
    setSearch((s) => ({ ...s, phase: 'loading' })); // while a longer word is searched the last answer stays
    const timer = setTimeout(() => {
      void searchMusic(configEntryId!, name).then((found) => {
        if (current) setSearch({ found, for: name, phase: found ? 'ready' : 'failed' });
      });
    }, TYPING_RESTS_MS);
    return () => {
      current = false;
      clearTimeout(timer);
    };
  }, [name, configEntryId, refreshes]);

  // ---- playing and moving ----
  const coverOf = useCoverOf();
  const play = useCallback((item: MAMediaItem, how: PlayHow = 'play') => {
    const c = target && musicCall.play(item, target, how);
    if (!c) return;
    const starts = how === 'play' || how === 'replace';
    if (starts) choices.current += 1;
    const mine = choices.current;
    sendSpeakerCall(c).then(() => {
      if (starts && mine === choices.current) choose(target);
      queueChanged();
      say(`music.toast.${how}`, { player: target.name }, coverOf(item.image, item.name));
    }, () => undefined); // callService has shown the notice
  }, [target, choose, queueChanged, say, coverOf]);

  /** The music goes on at another speaker, which comes into the head once Home Assistant has moved it. */
  const move = useCallback((from: Speaker, to: Speaker) => {
    const c = musicCall.move(from, to);
    if (!c) return;
    const plays = speakerPlaying(from);
    const cover = coverOf(speakerPicture(from), speakerTitle(from) ?? from.name);
    const mine = ++choices.current;
    sendSpeakerCall(c).then(() => {
      if (mine === choices.current) choose(to);
      queueChanged();
      if (plays) say('music.toast.play', { player: to.name }, cover);
    }, () => undefined);
  }, [choose, queueChanged, say, coverOf]);

  return {
    ...speakers, choose, hold, send, move, play,
    queue, coming, queueChanges, queueChanged,
    library, configEntryId, shelves, libraryPhase, favorites, setFavorites,
    query, setQuery, found: search.found, foundFor: search.for, searchPhase: search.phase,
    retry: useCallback(() => setRefreshes((n) => n + 1), []),
  };
}
