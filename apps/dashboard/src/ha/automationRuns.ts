/**
 * [fork] Today's runs of all automations, from Home Assistant's logbook (demo: made up), kept current while a page asks for
 * them: read anew after a reconnect and at midnight, 30 seconds after a failure; what was read before stays meanwhile. An
 * automation that runs while the page is open counts at once, what started it follows from the logbook (Home Assistant
 * writes that every five seconds).
 */

import { useEffect } from 'react';
import { create } from 'zustand';
import { demoHeld } from './demoEnergy';
import { demoAutomationLog, followAutomationRuns, mergeAutomationRuns, parseAutomationRuns } from '@hapulse/core';
import type { AutomationRun, HassEntity } from '@hapulse/core';
import { getLiveConnection, useConnectionStore } from '../stores/connectionStore';
import { useEntityStore } from '../stores/entityStore';

const RETRY_MS = 30_000;
const LOGBOOK_MS = 6_000;

export interface AutomationDayRuns {
  /** newest first; null until the first answer */
  runs: AutomationRun[] | null;
  /** the last request failed */
  failed: boolean;
  /** the midnight they start at */
  day: number;
}

const useRunsStore = create<AutomationDayRuns>(() => ({ runs: null, failed: false, day: 0 }));

let generation = 0;

async function readLog(ids: string[], start: number, end: number): Promise<unknown> {
  if (useConnectionStore.getState().demo) {
    await demoHeld();
    return demoAutomationLog(useEntityStore.getState().entities, start, end);
  }
  const conn = getLiveConnection();
  if (!conn) throw new Error('not connected');
  return conn.sendMessage({
    type: 'logbook/get_events',
    start_time: new Date(start).toISOString(),
    end_time: new Date(end).toISOString(),
    entity_ids: ids,
  });
}

/** Reads the day from its midnight on; an answer that a newer request overtook is dropped. */
async function load(ids: string[]): Promise<void> {
  const mine = ++generation;
  const now = Date.now();
  const day = new Date(now).setHours(0, 0, 0, 0);
  if (useRunsStore.getState().day !== day) useRunsStore.setState({ day, runs: null, failed: false });
  try {
    const read = parseAutomationRuns(await readLog(ids, day, now + 60_000));
    if (mine === generation) useRunsStore.setState((s) => ({ runs: mergeAutomationRuns(s.runs ?? [], read, day), failed: false }));
  } catch {
    if (mine === generation) useRunsStore.setState({ failed: true });
  }
}

export function useAutomationRuns(automations: HassEntity[]): AutomationDayRuns {
  const connected = useConnectionStore((s) => s.status === 'connected' || s.demo);
  const state = useRunsStore();
  const key = automations.map((e) => e.entity_id).sort().join();

  useEffect(() => {
    if (!connected || key === '') return undefined;
    let gone = false;
    let timer = 0;
    const run = async () => {
      await load(key.split(','));
      if (gone) return;
      const midnight = new Date().setHours(24, 0, 1, 0);
      timer = window.setTimeout(() => void run(), useRunsStore.getState().failed ? RETRY_MS : midnight - Date.now());
    };
    void run();
    return () => {
      gone = true;
      window.clearTimeout(timer);
    };
  }, [connected, key]);

  useEffect(() => {
    const { runs, day } = useRunsStore.getState();
    const next = runs && followAutomationRuns(runs, automations, day);
    if (next && next !== runs) useRunsStore.setState({ runs: next });
  }, [automations, state.runs]);

  const waiting = state.runs?.some((r) => r.trigger === null) ?? false;
  useEffect(() => {
    if (!waiting || !connected) return undefined;
    const timer = window.setTimeout(() => void load(key.split(',')), LOGBOOK_MS);
    return () => window.clearTimeout(timer);
  }, [waiting, connected, key, state.runs]);

  return state;
}
