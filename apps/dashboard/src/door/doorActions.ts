/**
 * [fork] What HAPulse sends to the front-door controller: open with a name, lift the finger lockout, set the light,
 * restart the controller, the fingers and guests, and set up the activity automation (admins). In the demo the demo
 * controller answers (doorDemo.ts).
 */

import {
  doorbellOpenService, doorLogAutomation, doorLogAutomationId, doorOpenSource, doorServiceStem, findDoorControllers, mergeDoorFingerParts,
  parseDoorFingerPart,
} from '@hapulse/core';
import type { DoorController, DoorFingerList, DoorFingerPart, HAConnection, HassEntity } from '@hapulse/core';
import { callService, serviceErrorMessage } from '../ha/service';
import { recordDemoCall, takeDemoFailure } from '../ha/demoCalls';
import { getLiveConnection, useConnectionStore } from '../stores/connectionStore';
import { useEntityStore } from '../stores/entityStore';
import { useToastStore } from '../stores/toastStore';
import { linkedPersonName } from '../components/home/greeting';
import { applyDoorDemo, applyDoorDemoEntity, DOOR_DEMO_STEM, doorDemoFingers } from './doorDemo';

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

/** Nothing was sent: HAPulse is not connected, or Home Assistant does not list the controller's actions. */
export class DoorNotConnected extends Error {
  constructor() {
    super('door controller not reachable');
  }
}

/** Home Assistant answered and said no (its errors carry a word as `code`; a lost connection has a number). */
export function doorRefused(err: unknown): boolean {
  return typeof err === 'object' && err !== null && typeof (err as { code?: unknown }).code === 'string';
}

/**
 * While HAPulse reconnects, the connection keeps a call and sends it once it is back. A door must not open and nothing
 * must be enrolled minutes after somebody tapped: the call fails right away instead.
 */
function needConnection(): void {
  if (isDemo() || useConnectionStore.getState().status === 'connected') return;
  useToastStore.getState().push('toast.notConnected');
  throw new DoorNotConnected();
}

async function action(stem: string, name: string, data: Record<string, unknown> = {}): Promise<void> {
  needConnection();
  const service = `${stem}_${name}`;
  try {
    await callService('esphome', service, data);
  } catch (err) {
    throw isDemo() ? Object.assign(new Error('refused'), { code: 'demo' }) : err;
  }
  const refused = isDemo() ? applyDoorDemo(name, data) : null;
  if (refused === null) return;
  const err = Object.assign(new Error(refused), { code: 'demo' });
  useToastStore.getState().push('toast.serviceFailed', { domain: 'esphome', service, message: serviceErrorMessage(err) });
  throw err;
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
  needConnection();
  const lock = useEntityStore.getState().entities[controller.lock];
  await callService('lock', doorbellOpenService(lock), {}, { entity_id: controller.lock });
}

function within<T>(ms: number, p: Promise<T>): Promise<T> {
  return new Promise((resolve, reject) => {
    const id = setTimeout(() => reject(new Error('timeout')), ms);
    p.then(resolve, reject).finally(() => clearTimeout(id));
  });
}

/** The answer of `finger_liste`; one level deeper when Home Assistant names the device. */
function fingerPart(raw: unknown): DoorFingerPart | null {
  const direct = parseDoorFingerPart(raw);
  if (direct || typeof raw !== 'object' || raw === null) return direct;
  for (const [, v] of Object.entries(raw).sort(([a], [b]) => (a < b ? -1 : 1))) {
    const part = parseDoorFingerPart(v);
    if (part) return part;
  }
  return null;
}

/** Reads the fingers and guests from the controller (at most 50 fingers per answer). Throws when it does not answer. */
export async function readDoorFingers(controller: DoorController): Promise<DoorFingerList> {
  const demo = isDemo();
  const stem = await doorStemOf(controller);
  const parts: DoorFingerPart[] = [];
  // 200 slots are 4 answers; more would be a mistake
  for (let n = 1, count = 1; n <= Math.min(count, 12); n++) {
    const conn = getLiveConnection();
    if (!stem || (!demo && (!conn || useConnectionStore.getState().status !== 'connected'))) throw new DoorNotConnected();
    if (demo && takeDemoFailure('esphome', `${stem}_finger_liste`)) throw new Error('demo: no answer');
    const raw: unknown = demo ? doorDemoFingers() : await within(10_000, conn!.callServiceWithResponse('esphome', `${stem}_finger_liste`, { teil: n }));
    const part = fingerPart(raw);
    if (!part) throw new Error('finger list: unexpected answer');
    parts.push(part);
    count = part.parts;
  }
  return mergeDoorFingerParts(parts);
}

/** One of the controller's actions on fingers, guests or an enrolment (firmware docs/02-firmware.md "Aktionen"). */
export async function doorFingerAction(controller: DoorController, name: string, data: Record<string, unknown>): Promise<void> {
  const stem = await doorStemOf(controller);
  if (!stem) {
    useToastStore.getState().push('toast.notConnected');
    throw new DoorNotConnected();
  }
  await action(stem, name, data);
}

/** Calls off an enrolment that waits at the sensor. Without a notice: whoever closed the window does not wait for it. */
export async function cancelDoorEnroll(controller: DoorController): Promise<void> {
  const stem = await doorStemOf(controller);
  if (stem && isDemo()) {
    recordDemoCall('esphome', `${stem}_anlernen_abbrechen`, {}, undefined);
    if (takeDemoFailure('esphome', `${stem}_anlernen_abbrechen`)) throw new Error('demo: no answer');
    applyDoorDemo('anlernen_abbrechen', {});
    return;
  }
  const conn = getLiveConnection();
  if (!stem || !conn || useConnectionStore.getState().status !== 'connected') throw new DoorNotConnected();
  await within(5_000, conn.callService('esphome', `${stem}_anlernen_abbrechen`, {}));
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
