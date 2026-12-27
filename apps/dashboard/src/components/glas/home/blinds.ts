/**
 * [fork] What the overview's blinds card and its window share: the rooms with their blinds and how far they are open in
 * words. The rules are core `overviewControls.ts`.
 */

import { useCallback } from 'react';
import { blindsSummary, formatNumber, isBlind } from '@hapulse/core';
import type { BlindsSummary, HassEntity, HassEntityMap, Room } from '@hapulse/core';
import { useLocale, useT } from '../../../i18n/useT';

export interface BlindRoom {
  id: string;
  name: string;
  covers: HassEntity[];
}

/** The rooms' blinds that Home Assistant reaches, in room order. */
export function blindRooms(rooms: readonly Room[], entities: HassEntityMap): BlindRoom[] {
  return rooms.flatMap((room) => {
    const covers = (room.domains['cover'] ?? []).map((id) => entities[id]).filter((e): e is HassEntity => !!e && isBlind(e) && e.state !== 'unavailable');
    return covers.length > 0 ? [{ id: room.id, name: room.name, covers }] : [];
  });
}

/** The room has one blind only, also counting those without a connection: it goes by the room's name. */
export function hasOneBlind(room: Room, entities: HassEntityMap): boolean {
  return (room.domains['cover'] ?? []).filter((id) => { const e = entities[id]; return e !== undefined && isBlind(e); }).length === 1;
}

export function useBlindWords() {
  const t = useT();
  const locale = useLocale();
  /** "Offen", "Geschlossen", "40 % offen" */
  const at = useCallback(
    (open: number) =>
      open >= 100 ? t('home.blinds.state.open')
      : open <= 0 ? t('home.blinds.state.closed')
      : t('glas.blinds.openPercent', { percent: `${formatNumber(open, locale, { maxDecimals: 0 })} %` }),
    [t, locale],
  );
  const state = useCallback((s: BlindsSummary) => (s.state === 'moving' ? t('home.blinds.state.moving') : at(s.open)), [t, at]);
  const stateOf = useCallback((covers: readonly HassEntity[]) => state(blindsSummary(covers)), [state]);
  /** "3 von 4 offen" */
  const openOf = useCallback(
    (covers: readonly HassEntity[]) => t('glas.blinds.openOf', { open: covers.filter((e) => e.state !== 'closed').length, total: covers.length }),
    [t],
  );
  return { at, state, stateOf, openOf };
}
