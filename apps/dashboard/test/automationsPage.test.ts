// [fork] The automations page's rules (@hapulse/core automationsPage.ts) and words, the same cases as the native app's
// AutomationsTests: list, names in their group, today's runs with what started them, hours on the days the clock changes.
import { describe, expect, it } from 'vitest';
import {
  automationGroups, automationHours, automationItems, automationsByHour, automationShortName, automationSummary, automationTrigger, automationTriggers,
  busiestAutomation, demoAutomationLog, DEMO_ENTITIES, followAutomationRuns, mergeAutomationRuns, parseAutomationRuns, translate, triggerSymbol,
} from '@hapulse/core';
import type { AutomationRun, HassEntity } from '@hapulse/core';
import de from '../../../packages/core/locales/de.json';
import en from '../../../packages/core/locales/en.json';
import { hourMarks, hourRangeText, hourText, triggerText, whenText } from '../src/components/automation/automationText';
import type { TFunction } from '../src/i18n/useT';

const entity = (entity_id: string, state = 'on', attributes: Record<string, unknown> = {}) =>
  ({ entity_id, state, attributes, last_changed: '', last_updated: '', context: { id: '', parent_id: null, user_id: null } }) as HassEntity;
const words = (texts: Record<string, string>, lang: string) =>
  ((key: string, vars?: Record<string, string | number>) => translate(texts as never, en as never, lang as never, key as never, vars)) as TFunction;
const tDe = words(de, 'de');
const tEn = words(en, 'en');
const local = (h: number, m = 0, day = 15) => new Date(2026, 5, day, h, m).getTime();
const run = (id: string, when: number, trigger: string | null = 'time'): AutomationRun => ({ id: `automation.${id}`, when, trigger });

describe('the list', () => {
  it.each([
    ['Pool – Automatik nachführen', 'Pool', 'Automatik nachführen'], ['Pool - an', 'Pool', 'An'], ['pool: Timer', 'Pool', 'Timer'],
    ['Pool | x', 'Pool', 'X'], ['Pool-Licht', 'Pool', 'Pool-Licht'], ['Pool -5 Grad', 'Pool', 'Pool -5 Grad'],
    ['Poolpumpe – an', 'Pool', 'Poolpumpe – an'], ['Pool Pumpe', 'Pool', 'Pool Pumpe'], ['Pool', 'Pool', 'Pool'],
    ['Pool – ', 'Pool', 'Pool – '], ['Licht an', 'Pool', 'Licht an'], ['Licht', '', 'Licht'],
  ])('"%s" in "%s" is "%s"', (name, category, out) => expect(automationShortName(name, category)).toBe(out));

  it('running and unavailable', () => {
    const items = automationItems([entity('automation.a', 'on', { current: 1 }), entity('automation.b', 'unavailable')], null, {});
    expect(items.map((a) => [a.running, a.state, a.category])).toEqual([[true, 'on', 'General'], [false, 'unavailable', 'General']]);
    expect(automationSummary(items, 'de')).toEqual({ total: 2, active: 1, disabled: 0, categories: 1, last: undefined });
  });

  it('categories that share an id get a number', () => {
    const items = automationItems(['Heizung alt', 'Heizung (alt)', '🌙'].map((category, i) => entity(`automation.x${i}`, 'on', { category })), null, {});
    expect(automationGroups(items, 'de').map((g) => g.id).sort()).toEqual(['cat_', 'cat_heizung_alt', 'cat_heizung_alt_2']);
  });
});

describe("today's runs", () => {
  it.each([
    ['state of binary_sensor.hall_motion', 'binary_sensor.hall_motion'], ['numeric state of sensor.t_1', 'sensor.t_1'],
    ['schedule.heat via template', 'schedule.heat'], ['time change or time set in input_datetime.wake', 'input_datetime.wake'],
    ['time', 'time'], ['time pattern', 'time'], ['sunset', 'sun'], ['sunrise with offset', 'sun'], ['state of sun.sun', 'sun'],
    ['Home Assistant starting', 'system'], ["event 'zha_event'", 'other'], ['mqtt topic a/b.c', 'other'], ['', 'other'], [undefined, 'other'],
  ])('"%s" is %s', (source, out) => expect(automationTrigger(source)).toBe(out));

  it('only runs, newest first', () => {
    const got = parseAutomationRuns([
      { entity_id: 'automation.a', when: 100, source: 'time' }, { entity_id: 'automation.a', when: 200, state: 'off' },
      { entity_id: 'light.a', when: 300 }, { entity_id: 'automation.b', when: 400.5 }, { entity_id: 'automation.b' },
    ]);
    expect(got).toEqual([{ id: 'automation.b', when: 400500, trigger: 'other' }, { id: 'automation.a', when: 100000, trigger: 'time' }]);
    expect(parseAutomationRuns(null)).toEqual([]);
  });

  it('by hour', () => {
    const runs = [run('a', local(21, 59)), run('b', local(21, 10)), run('a', local(21)), run('b', local(20, 59)), run('a', local(0), null)];
    const hours = automationHours(runs);
    expect([hours.length, hours[21], hours[20], hours[0], hours.reduce((a, b) => a + b)]).toEqual([24, 3, 1, 1, 5]);
    const by = automationsByHour(runs);
    expect(by.map((h) => [h.hour, h.count])).toEqual([[21, 3], [20, 1], [0, 1]]);
    expect(by[0]!.rows).toEqual([
      { id: 'automation.a', count: 2, last: runs[0]!.when, trigger: 'time' }, { id: 'automation.b', count: 1, last: runs[1]!.when, trigger: 'time' },
    ]);
    expect(busiestAutomation(by[0]!)?.id).toBe('automation.a');
  });

  it.runIf(process.env.TZ === 'Europe/Berlin')('hour 2 twice and never', () => {
    const twice = [run('a', Date.parse('2026-10-25T01:30:00Z')), run('a', Date.parse('2026-10-25T00:30:00Z'))];
    expect(automationHours(twice)[2]).toBe(2);
    expect(automationsByHour(twice).map((h) => h.count)).toEqual([2]);
    const gap = [run('a', Date.parse('2026-03-29T01:00:00Z')), run('a', Date.parse('2026-03-29T00:59:00Z'))];
    expect(automationsByHour(gap).map((h) => h.hour)).toEqual([3, 1]);
  });

  it('triggers by count, equal ones by the latest run', () => {
    const m = 'binary_sensor.m';
    const runs = [run('a', 5, null), run('a', 4, 'sun'), run('a', 3, m), run('a', 2, m), run('a', 1)];
    expect(automationTriggers(runs)).toEqual([{ trigger: m, count: 2 }, { trigger: 'sun', count: 1 }, { trigger: 'time', count: 1 }]);
  });

  it('symbols', () => {
    expect(triggerSymbol('binary_sensor.m', entity('binary_sensor.m', 'on', { device_class: 'motion' }))).toBe('footprints');
    expect(triggerSymbol('sensor.gone', undefined)).toBe('activity');
    expect([triggerSymbol('time', undefined), triggerSymbol('sun', undefined), triggerSymbol(null, undefined)]).toEqual(['clock', 'sun', 'workflow']);
  });

  it('a run seen live counts once and stays until the logbook has it', () => {
    const start = local(0);
    const known = [run('a', local(9))];
    const now = entity('automation.a', 'on', { last_triggered: new Date(local(10)).toISOString() });
    const live = followAutomationRuns(known, [now], start);
    expect(live).toEqual([run('a', local(10), null), run('a', local(9))]);
    expect(followAutomationRuns(live, [now], start)).toBe(live);
    expect(mergeAutomationRuns(live, known, start)).toEqual(live);
    expect(mergeAutomationRuns(live, [run('a', local(10) + 200, 'sun'), ...known], start).map((r) => r.trigger)).toEqual(['sun', 'time']);
    expect(mergeAutomationRuns(live, [], local(0, 0, 16))).toEqual([]);
  });

  it('the demo home has a day', () => {
    const now = Date.now();
    const start = now - 20 * 3_600_000;
    const runs = parseAutomationRuns(demoAutomationLog(DEMO_ENTITIES, start, now));
    expect(runs.length).toBeGreaterThan(30);
    expect(runs.every((r) => r.when >= start && r.trigger !== 'other')).toBe(true);
  });
});

describe('words', () => {
  it('when', () => {
    const now = local(21, 5);
    expect([local(21), local(0), local(12, 51, 14), local(8, 0, 13), null].map((at) => whenText(at, now, tDe, 'de')))
      .toEqual(['Heute, 21:00', 'Heute, 00:00', 'Gestern, 12:51', '13. Juni', 'Nie']);
    expect(whenText(new Date(2025, 11, 31).getTime(), now, tDe, 'de')).toBe('31. Dez. 2025');
  });

  it('hours', () => {
    const plain = (x: string) => x.replace(/[\u2009\u202f\u00a0]/g, ' ');
    expect([hourText(20, tDe, 'de'), hourRangeText(6, tDe, 'de'), hourRangeText(23, tDe, 'de')]).toEqual(['20 Uhr', '6–7 Uhr', '23–24 Uhr']);
    expect([hourText(20, tEn, 'en'), hourRangeText(6, tEn, 'en'), hourRangeText(11, tEn, 'en'), hourRangeText(23, tEn, 'en')].map(plain))
      .toEqual(['8 PM', '6 – 7 AM', '11 AM – 12 PM', '11 PM – 12 AM']);
    expect(hourMarks(tDe, 'de')).toEqual({ at: ['0', '6', '12', '18'], end: '24 Uhr' });
    expect(hourMarks(tEn, 'en').at.map(plain)).toEqual(['12 AM', '6 AM', '12 PM', '6 PM']);
  });

  it('what started a run', () => {
    const entities = { 'person.a': entity('person.a') };
    const name = (t: string | null) => triggerText(t, entities, () => 'Alice', tDe);
    expect(['person.a', 'sensor.gone', 'time', 'system', null].map(name)).toEqual(['Alice', 'sensor.gone', 'Uhrzeit', 'Home Assistant', null]);
  });
});
