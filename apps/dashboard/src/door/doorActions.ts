/**
 * [fork] What the door page sends: open with a name, lift the finger lockout, set the light, restart the controller,
 * and set up the activity automation (admins). In the demo the demo controller answers (doorDemo.ts).
 */

import { doorbellOpenService, doorLogAutomation, doorLogAutomationId } from '@hapulse/core';
import type { DoorController, HassEntity } from '@hapulse/core';
import { callService } from '../ha/service';
import { getLiveConnection, useConnectionStore } from '../stores/connectionStore';
import { useEntityStore } from '../stores/entityStore';
import { applyDoorDemo, applyDoorDemoEntity } from './doorDemo';

const isDemo = () => useConnectionStore.getState().demo;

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
