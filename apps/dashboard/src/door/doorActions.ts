/**
 * [fork] What HAPulse sends to the front-door controller: open with a name, lift the finger lockout, set the light,
 * restart the controller, and set up the activity automation (admins). In the demo the demo controller answers
 * (doorDemo.ts).
 */

import { doorbellOpenService, doorLogAutomation, doorLogAutomationId, doorOpenSource, doorServiceStem, findDoorControllers } from '@hapulse/core';
import type { DoorController, HAConnection, HassEntity } from '@hapulse/core';
import { callService } from '../ha/service';
import { getLiveConnection, useConnectionStore } from '../stores/connectionStore';
import { useEntityStore } from '../stores/entityStore';
import { linkedPersonName } from '../components/home/greeting';
import { applyDoorDemo, applyDoorDemoEntity, DOOR_DEMO_STEM } from './doorDemo';

/**
 * ESPHome's action names, read once and again after every reconnect (the connection object stays the same) and while the
 * controller's actions are missing (Home Assistant still starting).
 */
let actionNames = new WeakMap<HAConnection, Promise<string[]>>();
useConnectionStore.subscribe((s, before) => {
  if (s.status !== before.status && s.status !== 'connected') actionNames = new WeakMap();
});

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
 * The node name of the controller's actions (`esphome.<stem>_tuer_oeffnen`), null when Home Assistant lists no such
 * actions (the door then opens with the lock, the controller's own actions are left out).
 */
export async function doorStemOf(controller: DoorController): Promise<string | null> {
  if (isDemo()) return DOOR_DEMO_STEM;
  const conn = getLiveConnection();
  if (!conn) return null;
  const names = await esphomeActions(conn);
  const stem = doorServiceStem(controller, names, findDoorControllers(useEntityStore.getState().registries).length);
  if (!stem) actionNames.delete(conn);
  return stem;
}

/** The name this account opens with: the person linked to it, else the account's name, plus "(HAPulse)". */
export function doorSourceNow(): string {
  const user = useConnectionStore.getState().currentUser;
  const person = user ? linkedPersonName(Object.values(useEntityStore.getState().entities), user.id) : undefined;
  return doorOpenSource(person || user?.name || '');
}

/**
 * Every "Öffnen" and "Entriegeln" of one lock comes by here (LockConfirm): when the lock is a door controller's opener,
 * the door opens through the controller's own action, so the activity says who. null = any other lock, nothing sent;
 * the caller goes on with Home Assistant's lock action as always.
 */
export function openDoorLock(lockId: string): Promise<void> | null {
  const controller = findDoorControllers(useEntityStore.getState().registries).find((c) => c.lock === lockId);
  if (!controller) return null;
  return doorStemOf(controller).then((stem) => openDoor(controller, stem, doorSourceNow()));
}

function isDemo(): boolean {
  return useConnectionStore.getState().demo;
}

async function action(stem: string, name: string, data: Record<string, unknown> = {}): Promise<void> {
  await callService('esphome', `${stem}_${name}`, data);
  if (isDemo()) applyDoorDemo(name, data);
}

/**
 * Opens the door: with the controller's action and the opener's name when its actions are known ("Zuletzt geöffnet"
 * and the activity then say who), else with the lock like the ring window does.
 */
export async function openDoor(controller: DoorController, stem: string | null, source: string): Promise<void> {
  if (stem) {
    await action(stem, 'tuer_oeffnen', { quelle: source });
    return;
  }
  const lock = useEntityStore.getState().entities[controller.lock];
  await callService('lock', doorbellOpenService(lock), {}, { entity_id: controller.lock });
}

export function resetLockout(stem: string): Promise<void> {
  return action(stem, 'sperre_aufheben');
}

/** The controller previews every new brightness for 5 s itself (docs/02-firmware.md "Licht"). */
export async function setDoorBrightness(entityId: string, value: number): Promise<void> {
  await callService('number', 'set_value', { value }, { entity_id: entityId });
  if (isDemo()) applyDoorDemoEntity(entityId, value);
}

export function restartDoorController(buttonId: string): Promise<void> {
  return callService('button', 'press', {}, { entity_id: buttonId });
}

/** The activity automation, switched off in Home Assistant. */
export function switchOnDoorLog(automation: HassEntity): Promise<void> {
  return callService('automation', 'turn_on', {}, { entity_id: automation.entity_id });
}

/** The automation entity that writes the activity (`attributes.id` = its config id), if Home Assistant has it. */
export function findDoorLogAutomation(entities: Record<string, HassEntity>, stem: string): HassEntity | undefined {
  const id = doorLogAutomationId(stem);
  return Object.values(entities).find((e) => e.entity_id.startsWith('automation.') && e.attributes['id'] === id);
}

export type DoorLogSetupProblem = 'cors' | 'denied' | 'invalid' | 'offline';

export class DoorLogSetupError extends Error {
  constructor(readonly problem: DoorLogSetupProblem, cause?: unknown) {
    super(`door activity setup: ${problem}`, cause === undefined ? undefined : { cause });
  }
}

/**
 * Writes the activity automation (`doorLogAutomation`) through Home Assistant's REST API, like the heating plan's
 * setup: admins only, the HAPulse address must be among Home Assistant's CORS origins. Home Assistant reloads its
 * automations itself; the entity then shows up.
 */
export async function setUpDoorLog(controller: DoorController, stem: string): Promise<void> {
  if (isDemo()) return;
  const conn = getLiveConnection();
  if (!conn) throw new DoorLogSetupError('offline');
  let auth: Awaited<ReturnType<typeof conn.restAuth>>;
  try {
    auth = await conn.restAuth();
  } catch (err) {
    throw new DoorLogSetupError('offline', err);
  }
  if (!auth) throw new DoorLogSetupError('offline');
  let res: Response;
  try {
    res = await fetch(`${auth.hassUrl}/api/config/automation/config/${encodeURIComponent(doorLogAutomationId(stem))}`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${auth.accessToken}`, 'Content-Type': 'application/json' },
      body: JSON.stringify(doorLogAutomation(controller, stem)),
    });
  } catch (err) {
    // a blocked origin gives no answer at all, only a network error, while the WebSocket is live
    throw new DoorLogSetupError('cors', err);
  }
  if (res.status === 401 || res.status === 403) throw new DoorLogSetupError('denied');
  if (!res.ok) throw new DoorLogSetupError('invalid', await res.text().catch(() => ''));
}
