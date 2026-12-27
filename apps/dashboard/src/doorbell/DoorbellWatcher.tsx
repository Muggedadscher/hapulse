/**
 * [fork] Listens for doorbell rings on every page (mounted once in the app frame) and answers them on this device:
 * records the ring (for "missed"), opens the ring window and plays the gong where the admin wants it (Settings → Klingel:
 * wall displays with their volume, other devices at their own volume). Renders the ring window and the list of rings.
 *
 * A ring is a state change of the configured entity (core `doorbellRingAt`): a binary sensor off → on, an event or
 * button with a new time. Read straight from the entity store's updates, so a ring is never lost to a React batch.
 */

import { useEffect } from 'react';
import { doorbellRingAt } from '@hapulse/core';
import { useDeviceStore } from '../stores/deviceStore';
import { useEntityStore } from '../stores/entityStore';
import { useDoorbellUi } from './doorbellStore';
import { useDoorbells, useDoorbellHistory } from './useDoorbells';
import { armChime, doorbellGain, playChime } from './chime';
import { DoorbellSheet } from './DoorbellSheet';
import { DoorbellHistoryModal } from './DoorbellHistoryModal';

export function DoorbellWatcher() {
  const doorbells = useDoorbells();
  useDoorbellHistory(doorbells);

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
        ui.openRing(d.id, at);
        const gain = doorbellGain(d, useDeviceStore.getState().wallDisplay);
        // someone is talking to a door: a second press does not ring into the talk (the camera page has its own button)
        const talks = ui.talker !== null || !!document.querySelector('.nvr-mic[aria-pressed="true"]');
        if (gain > 0 && !talks) playChime(gain);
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
