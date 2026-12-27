/**
 * [fork] Keeps the speakers' automation in Home Assistant in step with what is chosen in Settings → Klingel, by the
 * same rules as the app (`DoorbellSettingsService.swift`):
 * - changes in a row go one after the other, only the newest is carried out (two saves at once could land in the wrong
 *   order);
 * - a doorbell that is switched off takes its automation along, it comes back with the doorbell: the speakers stay
 *   chosen, but nothing rings;
 * - without a chosen speaker Home Assistant must have none: one left behind would go on ringing, so it is reported.
 */

import { create } from 'zustand';
import type { DoorbellSetting, DoorbellSpeakerAutomationInput } from '@hapulse/core';
import { useToastStore } from '../stores/toastStore';
import { applySpeakerAutomation, readSpeakerAutomation, SpeakerSetupError } from './speakers';
import type { SpeakerSetupProblem } from './speakers';

export type SpeakerStatus =
  | { kind: 'idle' }
  | { kind: 'checking' }
  | { kind: 'saving' }
  | { kind: 'ok' }
  | { kind: 'missing' }
  | { kind: 'error'; problem: SpeakerSetupProblem; detail: string };

export const SPEAKERS_IDLE: SpeakerStatus = { kind: 'idle' };

/** What Home Assistant shall have for a doorbell. `enabled: false` = the doorbell is off, nothing may ring. */
export interface SpeakerPlan extends DoorbellSpeakerAutomationInput {
  enabled: boolean;
}

export const useSpeakerStatus = create<{ of: Record<string, SpeakerStatus> }>()(() => ({ of: {} }));

const tell = (id: string, status: SpeakerStatus) => useSpeakerStatus.setState((s) => ({ of: { ...s.of, [id]: status } }));

const failed = (err: unknown): SpeakerStatus => {
  const e = err instanceof SpeakerSetupError ? err : new SpeakerSetupError('offline', err instanceof Error ? err.message : String(err));
  return { kind: 'error', problem: e.problem, detail: e.detail };
};

/** The newest plan of each doorbell that is being written now. */
const writes = new Map<string, SpeakerPlan>();
/** Counts the checks of a doorbell: only the last one may tell. */
const checks = new Map<string, number>();

const sameSet = (a: readonly string[], b: readonly string[]) => a.length === b.length && a.every((x) => b.includes(x));

/** Does Home Assistant have what is chosen? Asked when the page opens and when another admin changed it. */
export async function checkDoorbellSpeakers(want: Pick<DoorbellSetting, 'entityId' | 'speakers' | 'speakerVolume'>): Promise<void> {
  const id = want.entityId;
  if (writes.has(id)) return;
  const mine = (checks.get(id) ?? 0) + 1;
  checks.set(id, mine);
  const none = want.speakers.length === 0;
  tell(id, none ? SPEAKERS_IDLE : { kind: 'checking' });
  let result: SpeakerStatus;
  try {
    const now = await readSpeakerAutomation(id);
    if (none) result = now ? { kind: 'missing' } : SPEAKERS_IDLE;
    else result = { kind: now && sameSet(now.speakers, want.speakers) && now.volume === want.speakerVolume ? 'ok' : 'missing' };
  } catch (err) {
    result = none ? SPEAKERS_IDLE : failed(err);
  }
  if (checks.get(id) === mine && !writes.has(id)) tell(id, result);
}

/** Writes the plan to Home Assistant; while an earlier one is on its way, it follows that one. */
export async function writeDoorbellSpeakers(plan: SpeakerPlan): Promise<void> {
  const id = plan.doorbellEntityId;
  const running = writes.has(id);
  writes.set(id, plan);
  checks.set(id, (checks.get(id) ?? 0) + 1); // a check on its way tells the state before this change
  tell(id, { kind: 'saving' });
  if (running) return;
  let result: SpeakerStatus = SPEAKERS_IDLE;
  for (;;) {
    const next = writes.get(id)!;
    const { enabled, ...input } = next;
    const speakers = enabled ? input.speakers : [];
    try {
      await applySpeakerAutomation({ ...input, speakers });
      result = speakers.length ? { kind: 'ok' } : SPEAKERS_IDLE;
    } catch (err) {
      result = failed(err);
    }
    if (writes.get(id) !== next) continue;
    // a doorbell that is off has no line that could say it
    if (!enabled && result.kind === 'error') useToastStore.getState().push('energy.battery.notSaved');
    break;
  }
  writes.delete(id);
  tell(id, result);
}
