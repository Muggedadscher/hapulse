/**
 * [fork] The front-door controller in this Home Assistant (core `findDoorControllers`), the node name of its actions
 * (`doorServiceStem`, from Home Assistant's action list) and the name it opens with ("Georg (HAPulse)").
 * Plan: docs/hapulse-seite/plan.md in the repo Muggedadscher/tuercontroller.
 */

import { useEffect, useMemo, useState } from 'react';
import { useShallow } from 'zustand/react/shallow';
import { doorOpenSource, doorServiceStem, findDoorControllers } from '@hapulse/core';
import type { DoorController, HAConnection } from '@hapulse/core';
import { useEntityStore } from '../stores/entityStore';
import { getLiveConnection, useConnectionStore } from '../stores/connectionStore';
import { linkedPersonName } from '../components/home/greeting';
import { DOOR_DEMO_STEM } from './doorDemo';

/** Every door controller, by name. Recomputed when the registries change. */
export function useDoorControllers(): DoorController[] {
  const registries = useEntityStore((s) => s.registries);
  return useMemo(() => findDoorControllers(registries), [registries]);
}

/** The door controller the page shows (the first by name; a house has one front door). */
export function useDoorController(): DoorController | null {
  return useDoorControllers()[0] ?? null;
}

/** ESPHome's action names, read once per connection (a reconnect after an ESPHome restart reads them again). */
const actionNames = new WeakMap<HAConnection, Promise<string[]>>();

function esphomeActions(conn: HAConnection): Promise<string[]> {
  let p = actionNames.get(conn);
  if (!p) {
    p = conn.fetchServiceNames('esphome').catch((err: unknown) => {
      console.warn('[HAPulse] door: get_services failed:', err);
      actionNames.delete(conn);
      return [];
    });
    actionNames.set(conn, p);
  }
  return p;
}

/**
 * The node name of the controller's actions (`esphome.<stem>_tuer_oeffnen`), null while unknown or when Home
 * Assistant lists no such actions (the page then opens with the lock and leaves the controller's actions out).
 */
export function useDoorStem(controller: DoorController | null): string | null {
  const demo = useConnectionStore((s) => s.demo);
  const status = useConnectionStore((s) => s.status);
  const [names, setNames] = useState<string[] | null>(null);
  useEffect(() => {
    if (demo || status !== 'connected' || !controller) return;
    const conn = getLiveConnection();
    if (!conn) return;
    let alive = true;
    void esphomeActions(conn).then((list) => {
      if (alive) setNames(list);
    });
    return () => {
      alive = false;
    };
  }, [demo, status, controller]);
  if (!controller) return null;
  if (demo) return DOOR_DEMO_STEM;
  return names ? doorServiceStem(controller, names) : null;
}

/** The name the door opens with: the person linked to this account, else the account's name, plus "(HAPulse)". */
export function useDoorSource(): string {
  const user = useConnectionStore((s) => s.currentUser);
  const person = useEntityStore(
    useShallow((s) => (user ? linkedPersonName(Object.values(s.entities), user.id) : undefined)),
  );
  return doorOpenSource(person || user?.name || '');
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
