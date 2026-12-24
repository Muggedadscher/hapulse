/**
 * [fork] The front-door controller in this Home Assistant (core `findDoorControllers`) and the node name of its
 * actions (`doorStemOf`).
 * Plan: docs/hapulse-seite/plan.md in the repo Muggedadscher/tuercontroller.
 */

import { useEffect, useMemo, useState } from 'react';
import { useShallow } from 'zustand/react/shallow';
import { doorContactOf, doorLockState, findDoorControllers } from '@hapulse/core';
import type { DoorController, HassEntity } from '@hapulse/core';
import { useEntityStore } from '../stores/entityStore';
import { useConnectionStore } from '../stores/connectionStore';
import { useSettingsStore } from '../stores/settingsStore';
import { doorStemOf } from './doorActions';
import { DOOR_DEMO_CONTACTS, DOOR_DEMO_STEM } from './doorDemo';

/** Every door controller, by name. Recomputed when the registries change. */
export function useDoorControllers(): DoorController[] {
  const registries = useEntityStore((s) => s.registries);
  return useMemo(() => findDoorControllers(registries), [registries]);
}

/** The door controller of the row on "Sicherheit" and its page (the first by name; a house has one front door). */
export function useDoorController(): DoorController | null {
  return useDoorControllers()[0] ?? null;
}

/**
 * The node name of the controller's actions (`esphome.<stem>_tuer_oeffnen`), null while unknown or when Home
 * Assistant lists no such actions (the page then opens with the lock and leaves the controller's actions out).
 */
export function useDoorStem(controller: DoorController | null): string | null {
  const demo = useConnectionStore((s) => s.demo);
  const status = useConnectionStore((s) => s.status);
  // the controller back online: Home Assistant may list its actions only now
  const online = useEntityStore((s) => !!controller && doorLockState(s.entities[controller.lock]) !== 'offline');
  const [stem, setStem] = useState<string | null>(null);
  useEffect(() => {
    if (demo || status !== 'connected' || !controller) return;
    let alive = true;
    void doorStemOf(controller).then((found) => {
      if (alive) setStem(found);
    });
    return () => {
      alive = false;
    };
  }, [demo, status, controller, online]);
  if (!controller) return null;
  return demo ? DOOR_DEMO_STEM : stem;
}

/** The door contact an admin chose for this controller (Technik), null = none. */
export function useDoorContactId(controller: DoorController | null): string | null {
  const demo = useConnectionStore((s) => s.demo);
  const chosen = useSettingsStore((s) => s.customization.doorContacts);
  if (!controller) return null;
  // the demo house has one from the start; "Keiner" is stored as null and counts there too
  return doorContactOf(controller, demo ? { ...DOOR_DEMO_CONTACTS, ...chosen } : chosen);
}

export function useDoorContact(controller: DoorController | null): HassEntity | undefined {
  const id = useDoorContactId(controller);
  return useEntityStore((s) => (id ? s.entities[id] : undefined));
}

/** The clock while `on`, for what counts down or ages. */
export function useNow(everyMs: number, on: boolean): number {
  const [now, setNow] = useState(() => Date.now());
  useEffect(() => {
    if (!on) return undefined;
    setNow(Date.now());
    const id = setInterval(() => setNow(Date.now()), everyMs);
    return () => clearInterval(id);
  }, [everyMs, on]);
  return now;
}

/** The current names of Home Assistant's persons (`person.alex` → "Alex"): the controller stores residents by id. */
export function usePersonNames(): Record<string, string> {
  return useEntityStore(
    useShallow((s) => {
      const out: Record<string, string> = {};
      for (const e of Object.values(s.entities)) {
        if (e.entity_id.startsWith('person.')) out[e.entity_id] = String(e.attributes['friendly_name'] ?? '');
      }
      return out;
    }),
  );
}
