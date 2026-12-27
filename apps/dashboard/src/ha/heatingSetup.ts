/**
 * [fork] Setting up a room's heating plan with one button (rules: @hapulse/core heatingSetup.ts; plan
 * glas/heizung-zeitplan/PLAN-ETAPPE-4.md in the project files; docs/HEIZPLAN.md).
 *
 * Admins only: helpers, schedules, labels, categories and the entity registry are written over the WebSocket, the
 * automation over REST (`POST /api/config/automation/config/<id>`, HA has no WebSocket command for it). A browser may
 * call HA's REST API only from an allowed CORS origin (HA ≥ 2026.8: Settings → System → Network → HTTP server; before,
 * `http: cors_allowed_origins` in configuration.yaml); `checkHeatingSetup` tries a harmless GET
 * first, so a setup without it never leaves half an entry behind. Every step looks first whether its entry exists:
 * a setup that stopped halfway finishes on the next press without doubles (fixed automation id per area, helpers by
 * their storage id; the room keeps its button until its automation has label and area, heatingCoveredThermostats).
 * A room or a thermostat that got a plan from someone else since the window opened is left alone (`taken`).
 * Saving an automation makes HA send `automation_reloaded`, and every room's automation sets its plan value again;
 * the window says so.
 *
 * In demo mode the setup creates the entries locally (demoHeatingSetup); demoHeating.ts lets the lab checks see one that
 * cannot start or stops at a step.
 */

import {
  demoHeatingSetup,
  findHeatingPlans,
  HEATING_AUTOMATION_CATEGORY,
  HEATING_BLUEPRINT_PATH,
  HEATING_HELPER_CATEGORY,
  HEATING_PLAN_LABEL,
  HEATING_PLAN_LABEL_NAME,
  HEATING_PLAN_SAVE_AUTOMATION,
  HEATING_SKIP_LABEL,
  HEATING_SKIP_LABEL_NAME,
  heatingAutomationConfig,
  heatingCoveredThermostats,
  heatingRelatedIds,
  heatingRoomSlug,
  heatingSetupAutomationId,
  heatingSetupIds,
  heatingSuffixedEntityId,
} from '@hapulse/core';
import type { EntityRegistryEntry, HAConnection, HeatingSetupIds, HeatingStoredItem, Registries } from '@hapulse/core';
import { getLiveConnection, useConnectionStore } from '../stores/connectionStore';
import { useEntityStore } from '../stores/entityStore';
import { demoHeatingProblem, takeDemoHeatingStop } from './demoHeating';

/** Why the window cannot offer the button. */
export type HeatingSetupProblem = 'cors' | 'blueprint' | 'saver' | 'denied' | 'offline' | 'taken';

/** The steps of a setup in their order, for the window's list and the error. */
export const HEATING_SETUP_STEPS = ['prepare', 'helpers', 'schedule', 'automation', 'finish'] as const;
export type HeatingSetupStep = (typeof HEATING_SETUP_STEPS)[number];

export class HeatingSetupError extends Error {
  constructor(
    readonly step: HeatingSetupStep,
    readonly problem: HeatingSetupProblem | null = null,
    cause?: unknown,
  ) {
    super(`heating setup failed at ${step}`, { cause });
  }
}

export interface HeatingSetupRequest {
  areaId: string;
  roomName: string;
  thermostats: string[];
  contacts: string[];
  comfort: number;
  eco: number;
  min: number;
  max: number;
  step: number;
  /** The automation's description (in the UI language, with the thermostats' state before). */
  description: string;
}

/** How long to wait for HA to add a new entry to the entity registry (an automation loads after the POST answers). */
const REGISTRY_WAIT_MS = 15_000;
const REGISTRY_POLL_MS = 400;

const isDemo = () => useConnectionStore.getState().demo;

/** The automations this device has saved for an area while the end of the setup was still missing. */
const unfinished = new Map<string, string>();
let settingUp = false;

function liveConnection(): HAConnection {
  const conn = getLiveConnection();
  if (!conn) throw new HeatingSetupError('prepare', 'offline');
  return conn;
}

// ---------------------------------------------------------------------------
// Which thermostats a plan controls
// ---------------------------------------------------------------------------

/**
 * The thermostats an automation from the blueprint uses: one `search/related` for the blueprint, one per automation
 * (every user may ask). Null when HA does not answer, then no room counts as missing a plan.
 */
export async function loadHeatingCoverage(registries: Registries): Promise<Set<string> | null> {
  if (isDemo()) {
    const plans = findHeatingPlans(registries);
    return new Set(Object.values(plans).flatMap((p) => p.thermostats));
  }
  const conn = getLiveConnection();
  if (!conn) return null;
  try {
    return await coveredThermostats(conn, registries);
  } catch (err) {
    console.warn('[HAPulse] heating setup: search/related failed:', err);
    return null;
  }
}

async function coveredThermostats(conn: HAConnection, registries: Registries): Promise<Set<string>> {
  const blueprint = await conn.sendMessage({ type: 'search/related', item_type: 'automation_blueprint', item_id: HEATING_BLUEPRINT_PATH });
  const automations = heatingRelatedIds(blueprint, 'automation');
  const related = await Promise.all(automations.map((id) => conn.sendMessage({ type: 'search/related', item_type: 'automation', item_id: id })));
  return heatingCoveredThermostats(automations, related, registries);
}

// ---------------------------------------------------------------------------
// REST
// ---------------------------------------------------------------------------

async function rest(conn: HAConnection, at: HeatingSetupStep, method: 'GET' | 'POST', path: string, body?: unknown): Promise<Response> {
  let auth: Awaited<ReturnType<HAConnection['restAuth']>>;
  try {
    auth = await conn.restAuth();
  } catch (err) {
    // the token could not be refreshed
    throw new HeatingSetupError(at, 'offline', err);
  }
  if (!auth) throw new HeatingSetupError(at, 'offline');
  const headers: Record<string, string> = { Authorization: `Bearer ${auth.accessToken}` };
  if (body === undefined) return fetch(`${auth.hassUrl}${path}`, { method, headers });
  headers['Content-Type'] = 'application/json';
  return fetch(`${auth.hassUrl}${path}`, { method, headers, body: JSON.stringify(body) });
}

const automationPath = (areaId: string) => `/api/config/automation/config/${encodeURIComponent(heatingSetupAutomationId(areaId))}`;

/**
 * A GET on the room's automation config. Any answer means the browser may call REST (a blocked origin gives no answer,
 * only a network error, while the WebSocket is live); 401/403 = no admin. `exists`: the automation is already saved.
 */
async function probeRest(conn: HAConnection, areaId: string): Promise<{ problem: HeatingSetupProblem | null; exists: boolean }> {
  let res: Response;
  try {
    res = await rest(conn, 'prepare', 'GET', automationPath(areaId));
  } catch (err) {
    return { problem: err instanceof HeatingSetupError ? err.problem : 'cors', exists: false };
  }
  if (res.status === 401 || res.status === 403) return { problem: 'denied', exists: false };
  if (res.ok) return { problem: null, exists: true };
  // HA's answer for an id it does not have; anything else (a proxy, an error) says nothing about the automation
  if (res.status === 404) return { problem: null, exists: false };
  console.warn(`[HAPulse] heating setup: REST answered ${res.status}`);
  return { problem: 'offline', exists: false };
}

/** HA's error for a user without admin rights (home-assistant-js-websocket rejects with `{code, message}`). */
const isUnauthorized = (err: unknown) => (err as { code?: unknown } | null)?.code === 'unauthorized';
/** The connection went away: the library's own errors have a number as code, a fetch without an answer is a TypeError. */
const isConnectionLost = (err: unknown) => err instanceof TypeError || typeof (err as { code?: unknown } | null)?.code === 'number';

/** What keeps the window from offering the button; empty = ready. */
export async function checkHeatingSetup(areaId: string): Promise<HeatingSetupProblem[]> {
  if (isDemo()) {
    const problem = demoHeatingProblem();
    return problem ? [problem] : [];
  }
  const conn = getLiveConnection();
  if (!conn) return ['offline'];
  const problems: HeatingSetupProblem[] = [];
  if (!useEntityStore.getState().entities[HEATING_PLAN_SAVE_AUTOMATION]) problems.push('saver');
  try {
    const blueprints = await conn.sendMessage<Record<string, { error?: unknown }>>({ type: 'blueprint/list', domain: 'automation' });
    const entry = blueprints?.[HEATING_BLUEPRINT_PATH];
    if (!entry || entry.error !== undefined) problems.push('blueprint');
  } catch (err) {
    problems.push(isUnauthorized(err) ? 'denied' : 'offline');
  }
  const { problem: restProblem } = await probeRest(conn, areaId);
  if (restProblem && !problems.includes(restProblem)) problems.push(restProblem);
  return problems;
}

// ---------------------------------------------------------------------------
// The setup
// ---------------------------------------------------------------------------

interface NamedEntry {
  id: string;
  name: string;
}

async function ensureLabel(conn: HAConnection, id: string, name: string): Promise<string> {
  const labels = await conn.sendMessage<{ label_id: string }[]>({ type: 'config/label_registry/list' });
  if (labels.some((l) => l.label_id === id)) return id;
  const created = await conn.sendMessage<{ label_id: string }>({ type: 'config/label_registry/create', name });
  return created.label_id;
}

async function ensureCategory(conn: HAConnection, scope: string, name: string): Promise<string> {
  const list = await conn.sendMessage<{ category_id: string; name: string }[]>({ type: 'config/category_registry/list', scope });
  const found = list.find((c) => c.name === name);
  if (found) return found.category_id;
  const created = await conn.sendMessage<{ category_id: string }>({ type: 'config/category_registry/create', scope, name });
  return created.category_id;
}

const entityList = (conn: HAConnection) => conn.sendMessage<EntityRegistryEntry[]>({ type: 'config/entity_registry/list' });

/** The stored entries of `platform` with their area, and the YAML ones (in the registry, not in the list). */
function storedItems(items: NamedEntry[], platform: string, entries: readonly EntityRegistryEntry[]): HeatingStoredItem[] {
  const stored = new Set(items.map((item) => item.id));
  return [
    ...items.map((item) => ({
      id: item.id,
      areaId: entries.find((e) => e.platform === platform && e.unique_id === item.id)?.area_id ?? null,
    })),
    ...entries
      .filter((e) => e.platform === platform && e.unique_id && !stored.has(e.unique_id))
      .map((e) => ({ id: e.unique_id as string, areaId: e.area_id ?? null, yaml: true })),
  ];
}

/** The registry entry of `platform`/`uniqueId`; waits while HA is still adding it. */
async function waitForEntry(conn: HAConnection, platform: string, uniqueId: string): Promise<EntityRegistryEntry> {
  const until = Date.now() + REGISTRY_WAIT_MS;
  for (;;) {
    const entry = (await entityList(conn)).find((e) => e.platform === platform && e.unique_id === uniqueId);
    if (entry) return entry;
    if (Date.now() > until) throw new Error(`no registry entry for ${platform} ${uniqueId}`);
    await new Promise((resolve) => setTimeout(resolve, REGISTRY_POLL_MS));
  }
}

/** Area, label and category of a new entry; labels are added to the ones it has. */
async function placeEntry(conn: HAConnection, entry: EntityRegistryEntry, areaId: string, label: string, scope: string, category: string) {
  const labels = [...new Set([...(entry.labels ?? []), label])];
  await conn.sendMessage({ type: 'config/entity_registry/update', entity_id: entry.entity_id, area_id: areaId, labels, categories: { [scope]: category } });
}

async function step<T>(name: HeatingSetupStep, onStep: ((s: HeatingSetupStep) => void) | undefined, run: () => Promise<T>): Promise<T> {
  onStep?.(name);
  try {
    return await run();
  } catch (err) {
    if (err instanceof HeatingSetupError) throw err;
    console.warn(`[HAPulse] heating setup: ${name} failed:`, err);
    throw new HeatingSetupError(name, isUnauthorized(err) ? 'denied' : isConnectionLost(err) ? 'offline' : null, err);
  }
}

const displayName = (kind: 'comfort' | 'eco' | 'schedule', room: string) =>
  kind === 'schedule' ? `Zeitplan Heizung ${room}` : `Heizplan ${room} ${kind === 'comfort' ? 'Komfort' : 'Eco'}`;

/**
 * Create what the room's plan needs (heatingSetup.ts) and refresh the registries, so the room shows its plan card.
 * Throws HeatingSetupError with the step that failed; pressing again continues there.
 */
export async function runHeatingSetup(req: HeatingSetupRequest, onStep?: (s: HeatingSetupStep) => void): Promise<void> {
  if (isDemo()) {
    const stop = takeDemoHeatingStop();
    if (stop) throw new HeatingSetupError(stop);
    runDemoSetup(req);
    return;
  }
  // one at a time: two would look for free ids at the same moment
  if (settingUp) throw new HeatingSetupError('prepare');
  settingUp = true;
  try {
    await createPlan(liveConnection(), req, onStep);
  } finally {
    settingUp = false;
  }
}

async function createPlan(conn: HAConnection, req: HeatingSetupRequest, onStep?: (s: HeatingSetupStep) => void): Promise<void> {
  const slug = heatingRoomSlug(req.roomName);

  const prep = await step('prepare', onStep, async () => {
    const { problem, exists } = await probeRest(conn, req.areaId);
    if (problem) throw new HeatingSetupError('prepare', problem);
    // Another admin may have given the room or one of the thermostats a plan since the window opened, and changed it
    // since: saving over it would undo that. A setup that stopped halfway has neither label nor area on its automation.
    const fresh = await conn.fetchRegistries();
    const plan = findHeatingPlans(fresh)[req.areaId];
    if (plan && plan.automation === unfinished.get(req.areaId)) return null; // made here, only the end is missing
    const covered = plan ? null : await coveredThermostats(conn, fresh);
    if (!covered || req.thermostats.some((id) => covered.has(id))) {
      useEntityStore.getState().setRegistries(fresh); // the room shows the plan it has
      throw new HeatingSetupError('prepare', 'taken');
    }
    const label = await ensureLabel(conn, HEATING_PLAN_LABEL, HEATING_PLAN_LABEL_NAME);
    const automationCategory = await ensureCategory(conn, 'automation', HEATING_AUTOMATION_CATEGORY);
    const helperCategory = await ensureCategory(conn, 'helpers', HEATING_HELPER_CATEGORY);
    const [numbers, schedules, entries] = await Promise.all([
      conn.sendMessage<NamedEntry[]>({ type: 'input_number/list' }),
      conn.sendMessage<NamedEntry[]>({ type: 'schedule/list' }),
      entityList(conn),
    ]);
    const ids: HeatingSetupIds = heatingSetupIds(slug, req.areaId, storedItems(numbers, 'input_number', entries), storedItems(schedules, 'schedule', entries));
    return {
      label,
      automationCategory,
      helperCategory,
      ids,
      automationExists: exists,
      numbers: new Map(numbers.map((n) => [n.id, n])),
      schedules: new Map(schedules.map((s) => [s.id, s])),
    };
  });

  if (!prep) {
    await step('finish', onStep, () => finishPlan(conn, req));
    return;
  }

  // Helpers: created with the id as name (umlauts as ae/…), then named. The start value as long as the room's automation
  // is not saved yet (nothing reads the helper before; a helper created without `initial` starts at its minimum, also
  // when an earlier setup stopped before setting it)
  const helperIds = await step('helpers', onStep, async () => {
    const out: Record<'comfort' | 'eco', string> = { comfort: '', eco: '' };
    for (const kind of ['comfort', 'eco'] as const) {
      let id = prep.ids[kind];
      const fields = { min: req.min, max: req.max, step: req.step, mode: 'slider', unit_of_measurement: '°C', icon: kind === 'comfort' ? 'mdi:sun-thermometer' : 'mdi:leaf' };
      const existing = prep.numbers.get(id);
      // still named by its id: an earlier setup stopped before naming it
      if (!existing || existing.name === id) {
        const item = existing ?? (await conn.sendMessage<NamedEntry>({ type: 'input_number/create', name: id, ...fields }));
        id = item.id;
        await conn.sendMessage({ type: 'input_number/update', input_number_id: id, name: displayName(kind, req.roomName), ...fields });
      }
      let entry = await waitForEntry(conn, 'input_number', id);
      const suffix = kind === 'comfort' ? '_komfort' : '_eco';
      // also the states: a YAML entity has no registry entry but holds its id
      const taken = new Set([...(await entityList(conn)).map((e) => e.entity_id), ...Object.keys(useEntityStore.getState().entities)]);
      const rename = heatingSuffixedEntityId(entry.entity_id, suffix, taken);
      if (rename) {
        await conn.sendMessage({ type: 'config/entity_registry/update', entity_id: entry.entity_id, new_entity_id: rename });
        entry = { ...entry, entity_id: rename };
      }
      await placeEntry(conn, entry, req.areaId, prep.label, 'helpers', prep.helperCategory);
      if (!prep.automationExists) await conn.callService('input_number', 'set_value', { value: kind === 'comfort' ? req.comfort : req.eco }, { entity_id: entry.entity_id });
      out[kind] = entry.entity_id;
    }
    return out;
  });

  const scheduleId = await step('schedule', onStep, async () => {
    let id = prep.ids.schedule;
    const existing = prep.schedules.get(id);
    if (!existing || existing.name === id) {
      const item = existing ?? (await conn.sendMessage<NamedEntry>({ type: 'schedule/create', name: id, icon: 'mdi:calendar-clock' }));
      id = item.id;
      // a schedule's update takes the whole schedule (missing days become empty): its periods go along
      const { id: _id, name: _name, ...periods } = item as NamedEntry & Record<string, unknown>;
      await conn.sendMessage({ type: 'schedule/update', ...periods, schedule_id: item.id, name: displayName('schedule', req.roomName), icon: 'mdi:calendar-clock' });
    }
    const entry = await waitForEntry(conn, 'schedule', id);
    await placeEntry(conn, entry, req.areaId, prep.label, 'helpers', prep.helperCategory);
    return entry.entity_id;
  });

  await step('automation', onStep, async () => {
    const config = heatingAutomationConfig({
      roomName: req.roomName,
      description: req.description,
      thermostats: req.thermostats,
      contacts: req.contacts,
      schedule: scheduleId,
      comfort: helperIds.comfort,
      eco: helperIds.eco,
      comfortValue: req.comfort,
      ecoValue: req.eco,
    });
    const res = await rest(conn, 'automation', 'POST', automationPath(req.areaId), config);
    if (res.status === 401 || res.status === 403) throw new HeatingSetupError('automation', 'denied');
    if (!res.ok) throw new Error(`automation config: HTTP ${res.status} ${await res.text().catch(() => '')}`);
    const entry = await waitForEntry(conn, 'automation', heatingSetupAutomationId(req.areaId));
    unfinished.set(req.areaId, entry.entity_id); // before: the answer to the placing may get lost
    await placeEntry(conn, entry, req.areaId, prep.label, 'automation', prep.automationCategory);
  });

  await step('finish', onStep, () => finishPlan(conn, req));
}

/** The room holds its value at once, its thermostats lose the label "Ohne Heizplan", and HAPulse reads the new entries. */
async function finishPlan(conn: HAConnection, req: HeatingSetupRequest): Promise<void> {
  const automation = unfinished.get(req.areaId);
  // at once instead of at the next change
  if (automation) await conn.callService('automation', 'trigger', undefined, { entity_id: automation });
  const entries = await entityList(conn);
  for (const id of req.thermostats) {
    const entry = entries.find((e) => e.entity_id === id);
    if (entry?.labels?.includes(HEATING_SKIP_LABEL)) {
      await conn.sendMessage({ type: 'config/entity_registry/update', entity_id: id, labels: entry.labels.filter((l) => l !== HEATING_SKIP_LABEL) });
    }
  }
  await refreshRegistries(conn);
  unfinished.delete(req.areaId);
}

/** "Nicht nötig" (skip = true) or its undo: the label "Ohne Heizplan" on the room's thermostats. */
export async function setHeatingSetupSkipped(thermostats: readonly string[], skip: boolean): Promise<void> {
  if (isDemo()) {
    const { registries, setRegistries } = useEntityStore.getState();
    if (!registries) return;
    setRegistries({ ...registries, entities: registries.entities.map((e) => (thermostats.includes(e.entity_id) ? withLabel(e, skip) : e)) });
    return;
  }
  const conn = liveConnection();
  const label = skip ? await ensureLabel(conn, HEATING_SKIP_LABEL, HEATING_SKIP_LABEL_NAME) : HEATING_SKIP_LABEL;
  const entries = await entityList(conn);
  for (const id of thermostats) {
    const entry = entries.find((e) => e.entity_id === id);
    if (!entry) continue;
    const labels = skip ? [...new Set([...(entry.labels ?? []), label])] : (entry.labels ?? []).filter((l) => l !== label);
    await conn.sendMessage({ type: 'config/entity_registry/update', entity_id: id, labels });
  }
  await refreshRegistries(conn);
}

function withLabel(entry: EntityRegistryEntry, on: boolean): EntityRegistryEntry {
  const labels = (entry.labels ?? []).filter((l) => l !== HEATING_SKIP_LABEL);
  return { ...entry, labels: on ? [...labels, HEATING_SKIP_LABEL] : labels };
}

/** The registries are read once per connection; after a setup HAPulse needs the new entries. */
async function refreshRegistries(conn: HAConnection): Promise<void> {
  const registries: Registries = await conn.fetchRegistries();
  useEntityStore.getState().setRegistries(registries);
}

function runDemoSetup(req: HeatingSetupRequest): void {
  const { entities, registries, setEntities, setRegistries } = useEntityStore.getState();
  if (!registries) return;
  const slug = heatingRoomSlug(req.roomName);
  const stored = (platform: string) =>
    registries.entities.filter((e) => e.platform === platform).map((e) => ({ id: e.entity_id.split('.')[1] ?? '', areaId: e.area_id }));
  const ids = heatingSetupIds(slug, req.areaId, stored('input_number'), stored('schedule'));
  const next = demoHeatingSetup(
    entities,
    registries.entities.map((e) => (req.thermostats.includes(e.entity_id) ? withLabel(e, false) : e)),
    {
      areaId: req.areaId,
      roomName: req.roomName,
      automation: `automation.advanced_heating_${slug}`,
      schedule: `schedule.${ids.schedule}`,
      comfort: `input_number.${ids.comfort}`,
      eco: `input_number.${ids.eco}`,
      comfortValue: req.comfort,
      ecoValue: req.eco,
      min: req.min,
      max: req.max,
      step: req.step,
    },
    new Date(),
  );
  setEntities(next.entities);
  setRegistries({ ...registries, entities: next.entries });
}
