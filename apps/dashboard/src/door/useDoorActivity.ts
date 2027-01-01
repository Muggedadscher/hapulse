/**
 * [fork] The door page's activity: the lines the activity automation writes into the lock's logbook, the rings, and the
 * openings without such a line, and the times the door stood open (core `buildDoorActivity`, `groupDoorActivity`). Read again after the lock, "Zuletzt
 * geöffnet", the lockout or the automation change (a wrong finger changes only the automation's last run).
 */

import { useEffect, useMemo, useState } from 'react';
import { buildDoorActivity, DOOR_ACTIVITY_DAYS, doorbellRingsFromHistory, doorFingerLog, groupDoorActivity } from '@hapulse/core';
import type { DoorActivityRow, DoorController, DoorFingerLog, RawLogbookRow } from '@hapulse/core';
import { getLiveConnection, useConnectionStore } from '../stores/connectionStore';
import { demoHeld } from '../ha/demoEnergy';
import { useEntityStore } from '../stores/entityStore';
import { useDoorbellUi } from '../doorbell/doorbellStore';
import { findDoorLogAutomation } from './doorActions';
import { doorDemoActivity } from './doorDemo';

const EMPTY: number[] = [];
/** Home Assistant's recorder writes every 5 s: a first look soon, a second one that has everything. */
const READ_AGAIN_MS = [1_500, 7_000];

export interface DoorActivity {
  rows: DoorActivityRow[];
  /** the lines come from the activity automation (names, wrong fingers); false = only openings and rings */
  fromAutomation: boolean;
  /** when which finger opened, for "Zuletzt benutzt" in a finger's window */
  fingers: DoorFingerLog;
  loaded: boolean;
}

export function useDoorActivity(controller: DoorController | null, stem: string | null, doorbellId: string | null, contactId: string | null): DoorActivity {
  const demo = useConnectionStore((s) => s.demo);
  const status = useConnectionStore((s) => s.status);
  // what makes a new line: the lock, "Zuletzt geöffnet", the lockout, the button, the automation
  const tick = useEntityStore((s) => {
    if (!controller) return '';
    const at = (id: string | undefined) => (id ? (s.entities[id]?.last_updated ?? '') : '');
    return [at(controller.lock), at(controller.lastOpened), at(controller.lockout), at(controller.button),
      contactId ? (s.entities[contactId]?.last_changed ?? '') : '',
      stem ? (findDoorLogAutomation(s.entities, stem)?.last_updated ?? '') : ''].join('|');
  });
  const doorbellRings = useDoorbellUi((s) => (doorbellId ? (s.rings[doorbellId] ?? EMPTY) : EMPTY));
  const [lockRows, setLockRows] = useState<RawLogbookRow[]>([]);
  const [lastOpenedRows, setLastOpenedRows] = useState<RawLogbookRow[]>([]);
  const [contactRows, setContactRows] = useState<RawLogbookRow[]>([]);
  const [buttonRings, setButtonRings] = useState<number[]>(EMPTY);
  const [loaded, setLoaded] = useState(false);

  useEffect(() => {
    if (!controller) return;
    if (demo) {
      let shown = true;
      void demoHeld().then(() => {
        if (!shown) return;
        const rows = doorDemoActivity();
        setLockRows(rows.lockRows);
        setContactRows(contactId ? rows.contactRows : []);
        setLoaded(true);
      });
      return () => {
        shown = false;
      };
    }
    if (status !== 'connected') return;
    const conn = getLiveConnection();
    if (!conn) return;
    let alive = true;
    const read = () => {
      const end = new Date();
      const start = new Date(end.getTime() - DOOR_ACTIVITY_DAYS * 86_400_000);
      void Promise.all([
        conn.fetchLogbookRows(controller.lock, start, end),
        conn.fetchLogbookRows(controller.lastOpened, start, end),
        !doorbellId && controller.button
          ? conn.fetchSensorHistory(controller.button, start.toISOString()).then((raw) => doorbellRingsFromHistory(controller.button!, raw))
          : Promise.resolve(EMPTY),
        contactId ? conn.fetchLogbookRows(contactId, start, end) : Promise.resolve([]),
      ]).then(([lock, last, rings, contact]) => {
        if (!alive) return;
        setLockRows(lock as RawLogbookRow[]);
        setLastOpenedRows(last as RawLogbookRow[]);
        setButtonRings(rings);
        setContactRows(contact as RawLogbookRow[]);
        setLoaded(true);
      }).catch((err: unknown) => {
        console.warn('[HAPulse] door: activity failed:', err);
        if (alive) setLoaded(true);
      });
    };
    const timers = (loaded ? READ_AGAIN_MS : [0]).map((ms) => setTimeout(read, ms));
    return () => {
      alive = false;
      timers.forEach(clearTimeout);
    };
    // `loaded` only picks the delays, it must not read again
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [controller, demo, status, tick, doorbellId, contactId]);

  return useMemo(() => {
    const rings = demo ? doorDemoActivity().rings : doorbellId ? doorbellRings : buttonRings;
    const since = Date.now() - DOOR_ACTIVITY_DAYS * 86_400_000;
    const { items, fromAutomation } = buildDoorActivity({ lockRows, rings, lastOpenedRows, contactRows, since });
    return { rows: groupDoorActivity(items), fromAutomation, fingers: doorFingerLog(lockRows), loaded };
  }, [demo, doorbellId, doorbellRings, buttonRings, lockRows, lastOpenedRows, contactRows, loaded]);
}
