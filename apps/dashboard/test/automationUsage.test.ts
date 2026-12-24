// [fork] "N ran today" on the automations page counts the automations of today, not the rows of the activity list.
import { describe, expect, it } from 'vitest';
import { AUTOMATION_ACTIVITY_MAX, automationUsage } from '@hapulse/core';
import type { HassEntity } from '@hapulse/core';

const auto = (id: string, last?: unknown): HassEntity =>
  ({ entity_id: `automation.${id}`, state: 'on', attributes: { last_triggered: last } }) as unknown as HassEntity;
const iso = (...d: [number, number, number, number, number, number]) => new Date(...d).toISOString(); // local time

describe('automationUsage', () => {
  const now = new Date(2026, 11, 23, 18, 0, 0).getTime();

  it('counts beyond the rows that the list shows', () => {
    const many = Array.from({ length: 14 }, (_, i) => auto(`a${i}`, iso(2026, 11, 23, i, 0, 0)));
    const { ran, today } = automationUsage(many, now);
    expect(today).toBe(14);
    expect(today).toBeGreaterThan(AUTOMATION_ACTIVITY_MAX);
    expect(ran[0]!.entity_id).toBe('automation.a13');
  });

  it('today starts at local midnight; earlier runs stay in the list', () => {
    const { ran, today } = automationUsage([auto('before', iso(2026, 11, 22, 23, 59, 59)), auto('after', iso(2026, 11, 23, 0, 0, 0))], now);
    expect(ran.map((e) => e.entity_id)).toEqual(['automation.after', 'automation.before']);
    expect(today).toBe(1);
  });

  it('never run, no attribute or an unreadable time is no run', () => {
    expect(automationUsage([auto('a', null), auto('b'), auto('c', 'unknown')], now)).toEqual({ ran: [], today: 0 });
  });

  it('days with a clock change are whole days', () => {
    const late = new Date(2026, 9, 25, 23, 30, 0).getTime();
    expect(automationUsage([auto('a', iso(2026, 9, 25, 0, 5, 0))], late).today).toBe(1);
  });
});
