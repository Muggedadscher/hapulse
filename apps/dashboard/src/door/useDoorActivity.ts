/**
 * [fork] The door page's activity: the lines the activity automation writes into the lock's logbook, the rings, and —
 * until that automation exists — the changes of "Zuletzt geöffnet" (core `buildDoorActivity`, `groupDoorActivity`).
 * Read again a moment after the lock, "Zuletzt geöffnet" or the lockout change (Home Assistant writes the logbook line
 * after the event).
 */

import { useEffect, useMemo, useState } from 'react';
import { buildDoorActivity, DOOR_ACTIVITY_DAYS, doorbellRingsFromHistory, groupDoorActivity } from '@hapulse/core';
import type { DoorActivityRow, DoorController, RawLogbookRow } from '@hapulse/core';
import { getLiveConnection, useConnectionStore } from '../stores/connectionStore';
import { useEntityStore } from '../stores/entityStore';
import { useDoorbellUi } from '../doorbell/doorbellStore';
import { doorDemoActivity } from './doorDemo';

const EMPTY: number[] = [];
/** Home Assistant writes the logbook line a moment after the state change. */
const SETTLE_MS = 1_500;

export interface DoorActivity {
  rows: DoorActivityRow[];
  /** the lines come from the activity automation (names, wrong fingers); false = only openings and rings */
  fromAutomation: boolean;
  loaded: boolean;
}

export function useDoorActivity(controller: DoorController | null, doorbellId: string | null): DoorActivity {
  const demo = useConnectionStore((s) => s.demo);
  const status = useConnectionStore((s) => s.status);
  // what makes a new line: the lock, "Zuletzt geöffnet", the lockout, the button
  const tick = useEntityStore((s) => {
    if (!controller) return '';
    const at = (id: string | undefined) => (id ? (s.entities[id]?.last_updated ?? '') : '');
    return [at(controller.lock), at(controller.lastOpened), at(controller.lockout), at(controller.button)].join('|');
  });
  const doorbellRings = useDoorbellUi((s) => (doorbellId ? (s.rings[doorbellId] ?? EMPTY) : EMPTY));
  const [lockRows, setLockRows] = useState<RawLogbookRow[]>([]);
  const [lastOpenedRows, setLastOpenedRows] = useState<RawLogbookRow[]>([]);
  const [buttonRings, setButtonRings] = useState<number[]>(EMPTY);
  const [loaded, setLoaded] = useState(false);

  useEffect(() => {
    if (!controller) return;
    if (demo) {
      setLockRows(doorDemoActivity().lockRows);
      setLoaded(true);
      return;
    }
    if (status !== 'connected') return;
    const conn = getLiveConnection();
    if (!conn) return;
    let alive = true;
    const timer = setTimeout(() => {
      const end = new Date();
      const start = new Date(end.getTime() - DOOR_ACTIVITY_DAYS * 86_400_000);
      void Promise.all([
        conn.fetchLogbookRows(controller.lock, start, end),
        conn.fetchLogbookRows(controller.lastOpened, start, end),
        !doorbellId && controller.button
          ? conn.fetchSensorHistory(controller.button, start.toISOString()).then((raw) => doorbellRingsFromHistory(controller.button!, raw))
          : Promise.resolve(EMPTY),
      ]).then(([lock, last, rings]) => {
        if (!alive) return;
        setLockRows(lock as RawLogbookRow[]);
        setLastOpenedRows(last as RawLogbookRow[]);
        setButtonRings(rings);
        setLoaded(true);
      }).catch((err: unknown) => {
        console.warn('[HAPulse] door: activity failed:', err);
        if (alive) setLoaded(true);
      });
    }, loaded ? SETTLE_MS : 0);
    return () => {
      alive = false;
      clearTimeout(timer);
    };
    // `loaded` only picks the delay, it must not read again
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [controller, demo, status, tick, doorbellId]);

  return useMemo(() => {
    const rings = demo ? doorDemoActivity().rings : doorbellId ? doorbellRings : buttonRings;
    const since = Date.now() - DOOR_ACTIVITY_DAYS * 86_400_000;
    const { items, fromAutomation } = buildDoorActivity({ lockRows, rings, lastOpenedRows, since });
    return { rows: groupDoorActivity(items), fromAutomation, loaded };
  }, [demo, doorbellId, doorbellRings, buttonRings, lockRows, lastOpenedRows, loaded]);
}
