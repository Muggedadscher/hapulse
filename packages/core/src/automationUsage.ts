/**
 * [fork] The automations' activity list (`AutomationActivityFeed.tsx`): which automations ran, the last one first, and
 * how many of them ran today. Home Assistant keeps only an automation's last run (`last_triggered`), so one that ran
 * five times today counts once, as the list shows it once.
 */

import type { HassEntity } from './types.js';

/** How many automations the activity list shows. */
export const AUTOMATION_ACTIVITY_MAX = 8;

export interface AutomationUsage {
  /** The automations that ran so far, the last one first (same time: as they come). */
  ran: HassEntity[];
  /** How many of them ran today, in the viewer's time zone. */
  today: number;
}

export function automationUsage(automations: readonly HassEntity[], now: number): AutomationUsage {
  const ran = automations
    .map((automation) => ({ automation, at: Date.parse(String(automation.attributes.last_triggered ?? '')) }))
    .filter((x) => Number.isFinite(x.at))
    .sort((a, b) => b.at - a.at);
  const day = new Date(now).toDateString();
  return { ran: ran.map((x) => x.automation), today: ran.filter((x) => new Date(x.at).toDateString() === day).length };
}
