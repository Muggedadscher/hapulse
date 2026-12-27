/**
 * [fork] Writes the Home Assistant automation that plays the doorbell's gong on speakers (rules and the automation in
 * core doorbellSpeakers.ts; Jannick 21.12.2026: "Automation in Home Assistant"). Admins only, from Settings → Klingel.
 *
 * Steps, each looking first whether its part is there already, so a press after a half setup finishes it:
 * 1. the gong file in Home Assistant's local media: `media_source/browse_media` (WebSocket) and, when it is missing,
 *    an upload of HAPulse's own `sounds/klingel.mp3` (REST `POST /api/media_source/local_source/upload`);
 * 2. `validate_config` (WebSocket) on the automation's parts, so a refused action never gets saved;
 * 3. the automation (REST `POST /api/config/automation/config/<id>`; no speakers = `DELETE`).
 * REST from a browser needs HAPulse's address among Home Assistant's allowed CORS origins (the same as the heating
 * plan's setup, ha/heatingSetup.ts); without it the first REST call fails with a network error = problem `cors`.
 * Nothing is played: the automation only runs when the doorbell rings.
 *
 * In demo mode nothing leaves the page: the automation is kept in memory (`demoAutomations`).
 */

import {
  DOORBELL_GONG_FILE,
  DOORBELL_GONG_MEDIA_ID,
  doorbellSpeakerAutomation,
  doorbellSpeakerAutomationId,
  readDoorbellSpeakerAutomation,
} from '@hapulse/core';
import type { DoorbellSpeakerAutomationInput, HAConnection } from '@hapulse/core';
import { getLiveConnection, useConnectionStore } from '../stores/connectionStore';

export type SpeakerSetupProblem = 'cors' | 'denied' | 'offline' | 'invalid' | 'upload';

export class SpeakerSetupError extends Error {
  constructor(readonly problem: SpeakerSetupProblem, readonly detail = '') {
    super(`doorbell speakers: ${problem}${detail ? `: ${detail}` : ''}`);
  }
}

const LOCAL_MEDIA_ROOT = 'media-source://media_source/local/.';
const demoAutomations = new Map<string, Record<string, unknown>>();
const isDemo = () => useConnectionStore.getState().demo;

function liveConnection(): HAConnection {
  const conn = getLiveConnection();
  if (!conn) throw new SpeakerSetupError('offline');
  return conn;
}

async function rest(conn: HAConnection, method: 'GET' | 'POST' | 'DELETE', path: string, body?: BodyInit, json?: unknown): Promise<Response> {
  let auth: Awaited<ReturnType<HAConnection['restAuth']>>;
  try {
    auth = await conn.restAuth();
  } catch {
    throw new SpeakerSetupError('offline');
  }
  if (!auth) throw new SpeakerSetupError('offline');
  const headers: Record<string, string> = { Authorization: `Bearer ${auth.accessToken}` };
  if (json !== undefined) headers['Content-Type'] = 'application/json';
  let res: Response;
  try {
    const payload = json !== undefined ? JSON.stringify(json) : body;
    res = await fetch(`${auth.hassUrl}${path}`, payload === undefined ? { method, headers } : { method, headers, body: payload });
  } catch {
    // the WebSocket is live, so a REST call without any answer is a blocked origin
    throw new SpeakerSetupError('cors');
  }
  if (res.status === 401 || res.status === 403) throw new SpeakerSetupError('denied');
  return res;
}

const automationPath = (doorbellEntityId: string) =>
  `/api/config/automation/config/${encodeURIComponent(doorbellSpeakerAutomationId(doorbellEntityId))}`;

/** The speakers and volume of the automation in Home Assistant now; null = there is none. */
export async function readSpeakerAutomation(doorbellEntityId: string): Promise<{ speakers: string[]; volume: number } | null> {
  if (isDemo()) {
    const cfg = demoAutomations.get(doorbellSpeakerAutomationId(doorbellEntityId));
    return cfg ? readDoorbellSpeakerAutomation(cfg) : null;
  }
  const res = await rest(liveConnection(), 'GET', automationPath(doorbellEntityId));
  if (res.status === 404) return null;
  if (!res.ok) throw new SpeakerSetupError('offline', `HTTP ${res.status}`);
  // one that somebody rewrote by hand is there, only not as wanted
  return readDoorbellSpeakerAutomation(await res.json()) ?? { speakers: [], volume: 0 };
}

interface BrowseItem {
  media_content_id?: string;
  children?: BrowseItem[];
}

async function ensureGong(conn: HAConnection): Promise<void> {
  try {
    const root = await conn.sendMessage<BrowseItem>({ type: 'media_source/browse_media', media_content_id: LOCAL_MEDIA_ROOT });
    if ((root.children ?? []).some((c) => c.media_content_id === DOORBELL_GONG_MEDIA_ID)) return;
  } catch (err) {
    throw new SpeakerSetupError('upload', err instanceof Error ? err.message : String((err as { message?: unknown })?.message ?? err));
  }
  const file = await fetch('/sounds/klingel.mp3');
  if (!file.ok) throw new SpeakerSetupError('upload', `sounds/klingel.mp3: HTTP ${file.status}`);
  const form = new FormData();
  form.append('media_content_id', LOCAL_MEDIA_ROOT);
  form.append('file', new File([await file.blob()], DOORBELL_GONG_FILE, { type: 'audio/mpeg' }));
  const res = await rest(conn, 'POST', '/api/media_source/local_source/upload', form);
  if (!res.ok) throw new SpeakerSetupError('upload', `HTTP ${res.status} ${await res.text().catch(() => '')}`.trim());
}

interface Validation {
  valid: boolean;
  error: string | null;
}

async function validate(conn: HAConnection, cfg: Record<string, unknown>): Promise<void> {
  const out = await conn.sendMessage<Record<string, Validation>>({
    type: 'validate_config',
    triggers: cfg['triggers'],
    conditions: cfg['conditions'],
    actions: cfg['actions'],
  });
  const bad = Object.values(out ?? {}).find((v) => v && !v.valid);
  if (bad) throw new SpeakerSetupError('invalid', bad.error ?? '');
}

/**
 * Makes Home Assistant play the gong on `input.speakers` when the doorbell rings (or stops it when there are none).
 * Throws SpeakerSetupError.
 */
export async function applySpeakerAutomation(input: DoorbellSpeakerAutomationInput): Promise<void> {
  const id = doorbellSpeakerAutomationId(input.doorbellEntityId);
  if (isDemo()) {
    if (input.speakers.length === 0) demoAutomations.delete(id);
    else demoAutomations.set(id, doorbellSpeakerAutomation(input));
    return;
  }
  const conn = liveConnection();
  if (input.speakers.length === 0) {
    const res = await rest(conn, 'DELETE', automationPath(input.doorbellEntityId));
    // Home Assistant answers 400 "Resource not found" to an id it does not have
    const gone = res.status === 404 || (res.status === 400 && /not found/i.test(await res.text().catch(() => '')));
    if (!res.ok && !gone) throw new SpeakerSetupError('offline', `HTTP ${res.status}`);
    return;
  }
  // the REST check first: without an allowed origin nothing is uploaded or half set up
  const probe = await rest(conn, 'GET', automationPath(input.doorbellEntityId));
  if (!probe.ok && probe.status !== 404) throw new SpeakerSetupError('offline', `HTTP ${probe.status}`);
  await ensureGong(conn);
  const cfg = doorbellSpeakerAutomation(input);
  await validate(conn, cfg);
  const res = await rest(conn, 'POST', automationPath(input.doorbellEntityId), undefined, cfg);
  if (!res.ok) throw new SpeakerSetupError('invalid', `HTTP ${res.status} ${await res.text().catch(() => '')}`.trim());
}
