/**
 * [fork] Home hints (docs/GLAS-PLAN.md §2.11, docs/glas/PLAN-ETAPPE-4.md K76): collects the inputs — the entities
 * without the hidden ones, the waste bins, the Sentinel cameras that should record but don't (only while Sentinel is
 * the camera source), for admins the rooms without a heating plan, the doorbell rings not seen on this device, the front-door controllers, a sign-in with the password alone — and asks core's `collectHints`. A door that is not yet open long enough re-evaluates itself
 * when it gets there, a bin's "today"/"tomorrow" at local midnight.
 */

import { useEffect, useMemo, useState } from 'react';
import { collectHints, detectWasteBins, doorGuests } from '@hapulse/core';
import type { Hint } from '@hapulse/core';
import { sentinelRecordingState } from '@sentinel-nvr/web/api';
import { useCustomization, useOverviewEntities, useOverviewExtra } from '../../ha/hooks';
import { useSentinelCameras } from '../../nvr/cameraSource';
import { useHeatingSetupRooms } from '../heating/useHeatingSetup';
import { useConnectionStore } from '../../stores/connectionStore';
import { useDeviceStore } from '../../stores/deviceStore';
import { useDoorbells, useMissedRings } from '../../doorbell/useDoorbells';
import { useDoorControllers } from '../../door/useDoor';
import { useDoorFingers } from '../../door/doorFingersStore';

/** A timer takes at most 24.8 days; a guest may stay for years. */
const MAX_WAIT_MS = 86_400_000;

export interface HomeHints {
  hints: Hint[];
  /** Names of the cameras that do not record (the camera hint's second line). */
  cameraNames: string[];
}

export function useHints(): HomeHints {
  const entities = useOverviewEntities(useOverviewExtra());
  const { hiddenEntities } = useCustomization();
  const sentinel = useSentinelCameras();
  // admins only (empty otherwise): rooms with a thermostat but no heating plan, without "Nicht nötig"
  const setupRooms = useHeatingSetupRooms();
  const heatingMissing = useMemo(() => setupRooms.filter((r) => !r.skipped), [setupRooms]);
  // the time of the last scheduled re-evaluation; the time itself is read fresh on every run
  const [now, setNow] = useState(() => Date.now());
  // rings not seen on this device (doorbell/)
  const doorbells = useDoorbells();
  const missed = useMissedRings(doorbells);
  const doorbellMissed = useMemo(
    () => (missed.length > 0 ? { rings: missed.map((m) => m.at), entityIds: [...new Set(missed.map((m) => m.doorbell.entityId))] } : undefined),
    [missed],
  );

  // front-door controllers: their lock buzzes on every opening (no open lock); offline and the finger lockout are hints
  const controllers = useDoorControllers();
  const doorControllers = useMemo(() => controllers.map((c) => ({ lock: c.lock, lockout: c.lockout })), [controllers]);

  // nobody signs in on a wall display
  const passwordOnly = useConnectionStore((s) => s.currentUser?.twoFactor === 'off');
  const wall = useDeviceStore((s) => s.wallDisplay);
  const twoFactorMissing = passwordOnly && !wall;

  // guests of the front door whose time is over; again when the next one's ends (the list alone does not change then)
  const doorList = useDoorFingers((s) => s.list);

  // Offline or stalled; a camera whose recording is switched off is not a deviation.
  const notRecording = useMemo(
    () =>
      sentinel
        ? sentinel.cameras
            .filter((c) => {
              const s = sentinelRecordingState(c);
              return s === 'offline' || s === 'stalled';
            })
            .map((c) => c.name)
        : [],
    [sentinel],
  );
  const camerasKey = notRecording.join('\n');

  const result = useMemo(() => {
    const at = Math.max(now, Date.now());
    const waste = detectWasteBins(entities, { hidden: hiddenEntities, nowMs: at });
    const guests = doorGuests(doorList, at);
    const r = collectHints(Object.values(entities), {
      now: at,
      hidden: hiddenEntities,
      waste,
      camerasNotRecording: camerasKey ? camerasKey.split('\n').length : 0,
      heatingMissing,
      doorbellMissed,
      doorControllers,
      doorGuestsExpired: guests.filter((g) => g.expired).map((g) => g.name),
      twoFactorMissing,
    });
    // a bin's day moves at local midnight, also without an entity update (a sensor without its own `daysTo`)
    const midnight = waste.length > 0 ? new Date(at).setHours(24, 0, 0, 0) : null;
    const soon = [r.recheckAt, midnight, ...guests.map((g) => (g.expired ? null : g.until))].filter((x) => x !== null);
    const recheckAt = soon.length > 0 ? Math.min(...soon) : null;
    return { hints: r.hints, recheckAt };
  }, [entities, hiddenEntities, now, camerasKey, heatingMissing, doorbellMissed, doorControllers, doorList, twoFactorMissing]);

  useEffect(() => {
    if (result.recheckAt === null) return undefined;
    const id = setTimeout(() => setNow(Date.now()), Math.min(MAX_WAIT_MS, Math.max(0, result.recheckAt - Date.now()) + 50));
    return () => clearTimeout(id);
    // `now`: a time more than a day ahead stays the same, the next part of the wait begins
  }, [result.recheckAt, now]);

  return useMemo(() => ({ hints: result.hints, cameraNames: camerasKey ? camerasKey.split('\n') : [] }), [result.hints, camerasKey]);
}
