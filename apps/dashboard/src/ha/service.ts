/**
 * Service call facade.
 *
 * Routes calls to the real HA connection OR to applyDemoService when in demo mode.
 * Components must import callService from here — never touch the HAConnection directly.
 */

import {
  applyDemoService,
  DEMO_NOTIFICATIONS,
  generateDemoHistory,
  demoLogbookFromHistory,
} from '@hapulse/core';
import type {
  HistoryPoint,
  LogbookEntry,
} from '@hapulse/core';
import type { PersistentNotification, UnsubscribeFunc } from '@hapulse/core';
import { useConnectionStore, getLiveConnection } from '../stores/connectionStore';
import { demoHeld } from './demoEnergy'; // [fork]
import { useEntityStore } from '../stores/entityStore';
import { useToastStore } from '../stores/toastStore'; // [fork]
import { recordDemoCall, takeDemoFailure } from './demoCalls'; // [fork]
import { applyDemoMusic } from './demoMusic'; // [fork]

// ---------------------------------------------------------------------------
// Demo persistent notifications — in-memory, since demo mode has no live conn.
// ---------------------------------------------------------------------------

let demoNotifications: PersistentNotification[] = [...DEMO_NOTIFICATIONS];
const demoNotifSubscribers = new Set<(list: PersistentNotification[]) => void>();

function emitDemoNotifications(): void {
  const snapshot = [...demoNotifications];
  for (const cb of demoNotifSubscribers) cb(snapshot);
}

/**
 * Call a Home Assistant service.
 *
 * In demo mode: applies the service mutation locally to entityStore.
 * In live mode: delegates to the HAConnection instance.
 */
export async function callService(
  domain: string,
  service: string,
  data?: Record<string, unknown>,
  target?: { entity_id?: string | string[] }
): Promise<void> {
  const { demo } = useConnectionStore.getState();

  if (demo) {
    recordDemoCall(domain, service, data, target); // [fork] the lab checks read what a control sent (demoCalls.ts)
    // [fork] a lab check makes this call fail, as Home Assistant refusing it would (demoCalls.ts)
    if (takeDemoFailure(domain, service)) {
      useToastStore.getState().push('toast.serviceFailed', { domain, service, message: 'demo' });
      throw new Error('demo: refused');
    }
    // Persistent notifications aren't entities — handle them against the
    // in-memory demo list so dismiss / dismiss-all work in demo mode.
    if (domain === 'persistent_notification') {
      if (service === 'dismiss') {
        const id = data?.['notification_id'];
        demoNotifications = demoNotifications.filter((n) => n.notification_id !== id);
      } else if (service === 'dismiss_all') {
        demoNotifications = [];
      }
      emitDemoNotifications();
      return;
    }

    const { entities } = useEntityStore.getState();
    const updated = applyDemoMusic(entities, domain, service, data ?? {}, target ?? {}) // [fork] queues, titles, groups
      ?? applyDemoService(entities, domain, service, data ?? {}, target ?? {});
    useEntityStore.getState().setEntities(updated);
    return;
  }

  const conn = getLiveConnection();
  if (!conn) {
    // [fork] visible + thrown: a lock/alarm action must never look done when nothing was sent
    console.warn('[service] callService called with no active connection');
    useToastStore.getState().push('toast.notConnected');
    throw new Error('No connection to Home Assistant');
  }

  try {
    await conn.callService(domain, service, data, target);
  } catch (e) {
    // [fork] HA rejects e.g. a wrong alarm code or an unknown option: show it, and rethrow
    // so callers that wait for the result (alarm numpad, locks) can keep their UI open.
    useToastStore.getState().push('toast.serviceFailed', { domain, service, message: serviceErrorMessage(e) });
    throw e;
  }
}

/** [fork] Readable message from an HA service error (home-assistant-js-websocket rejects with {code, message}). */
export function serviceErrorMessage(e: unknown): string {
  if (e && typeof e === 'object' && 'message' in e && typeof (e as { message: unknown }).message === 'string') {
    return (e as { message: string }).message;
  }
  return typeof e === 'string' ? e : 'unknown error';
}

/**
 * Subscribe to Home Assistant persistent notifications.
 *
 * In demo mode: serves the in-memory demo list (and reflects dismissals).
 * In live mode: delegates to HAConnection.subscribeNotifications, which uses the
 * `persistent_notification/subscribe` WebSocket command. These are NOT entities,
 * so they never come through subscribeEntities / the entity store.
 *
 * `cb` is always invoked at least once with the current list. Returns an
 * unsubscribe function.
 */
export function subscribeNotifications(
  cb: (list: PersistentNotification[]) => void
): UnsubscribeFunc {
  const { demo } = useConnectionStore.getState();

  if (demo) {
    demoNotifSubscribers.add(cb);
    cb([...demoNotifications]);
    return () => {
      demoNotifSubscribers.delete(cb);
    };
  }

  const conn = getLiveConnection();
  if (!conn) {
    cb([]);
    return () => {};
  }

  return conn.subscribeNotifications(cb);
}

// ---------------------------------------------------------------------------
// Entity history + logbook (detail modal)
// ---------------------------------------------------------------------------

/**
 * Fetch an entity's state history for the last `hours`.
 * Demo mode fabricates a deterministic series ending on the current state, so
 * the modal is fully explorable without a Home Assistant.
 */
export async function getEntityHistory(entityId: string, hours: number): Promise<HistoryPoint[]> {
  const end = Date.now();
  const start = end - hours * 3_600_000;
  const { demo } = useConnectionStore.getState();
  if (demo) {
    await demoHeld(); // [fork] demoEnergy.ts
    const entity = useEntityStore.getState().entities[entityId];
    return entity ? generateDemoHistory(entity, start, end) : [];
  }
  const conn = getLiveConnection();
  return conn ? conn.fetchHistory(entityId, new Date(start), new Date(end)) : [];
}

/** Fetch an entity's activity (state changes) for the last `hours`, newest first. */
export async function getEntityLogbook(entityId: string, hours: number): Promise<LogbookEntry[]> {
  const end = Date.now();
  const start = end - hours * 3_600_000;
  const { demo } = useConnectionStore.getState();
  if (demo) {
    await demoHeld(); // [fork] demoEnergy.ts
    const entity = useEntityStore.getState().entities[entityId];
    return entity ? demoLogbookFromHistory(generateDemoHistory(entity, start, end)) : [];
  }
  const conn = getLiveConnection();
  return conn ? conn.fetchLogbook(entityId, new Date(start), new Date(end)) : [];
}

// [fork] Music Assistant's calls: ./music.ts
