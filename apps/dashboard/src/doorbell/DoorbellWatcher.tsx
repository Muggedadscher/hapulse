/**
 * [fork] Listens for doorbell rings on every page (mounted once in the app frame) and answers them on this device:
 * records the ring (for "missed"), opens the ring window and plays the chime when this device wants that
 * (Settings → Klingel), and keeps the screen awake on a wall tablet. Renders the ring window and the list of rings.
 *
 * A ring is a state change of the configured entity (core `doorbellRingAt`): a binary sensor off → on, an event or
 * button with a new time. Read straight from the entity store's updates, so a ring is never lost to a React batch.
 */

import { useEffect } from 'react';
import { doorbellRingAt } from '@hapulse/core';
import { useEntityStore } from '../stores/entityStore';
import { useDoorbellDevice, useDoorbellUi } from './doorbellStore';
import { useDoorbells, useDoorbellHistory } from './useDoorbells';
import { armChime, playChime } from './chime';
import { useWakeLock } from './useWakeLock';
import { DoorbellSheet } from './DoorbellSheet';
import { DoorbellHistoryModal } from './DoorbellHistoryModal';

export function DoorbellWatcher() {
  const doorbells = useDoorbells();
  const keepAwake = useDoorbellDevice((s) => s.keepAwake);
  useDoorbellHistory(doorbells);
  useWakeLock(keepAwake);

  useEffect(() => {
    if (doorbells.length === 0) return undefined;
    armChime();
    return useEntityStore.subscribe((state, prev) => {
      if (state.entities === prev.entities) return;
      const now = Date.now();
      for (const d of doorbells) {
        const at = doorbellRingAt(prev.entities[d.entityId], state.entities[d.entityId], now);
        if (at === null) continue;
        const ui = useDoorbellUi.getState();
        ui.recordRing(d.id, at);
        const dev = useDoorbellDevice.getState();
        if (dev.popup) ui.openRing(d.id, at);
        if (dev.sound) playChime();
      }
    });
  }, [doorbells]);

  if (doorbells.length === 0) return null;
  return (
    <>
      <DoorbellSheet doorbells={doorbells} />
      <DoorbellHistoryModal doorbells={doorbells} />
    </>
  );
}
