// [fork] The system page's rules (packages/core systemPage.ts), as in the native app's SystemPageTests.
import { describe, expect, it } from 'vitest';
import {
  batteryTrendLines, changeDays, changeSymbol, deviceBatteries, fastBatteryDrop, monitorRows, parseBatteryWeeks, recentChanges, systemCardOrder,
  systemMetrics, systemTafel, unavailableReport,
} from '@hapulse/core';
import type { BatteryWeek, HassEntity, Registries } from '@hapulse/core';
import { changeTime, dayTitle } from '../src/components/system/systemText';

const NOW = new Date(2026, 11, 22, 21, 15).getTime();
const entity = (entity_id: string, state: string, attributes: Record<string, unknown> = {}, changed = NOW): HassEntity =>
  ({ entity_id, state, attributes, last_changed: new Date(changed).toISOString(), last_updated: new Date(changed).toISOString() }) as unknown as HassEntity;
const home = (...list: HassEntity[]) => Object.fromEntries(list.map((e) => [e.entity_id, e]));
const registries = (r: { areas?: object[]; devices?: object[]; entities?: object[] }) =>
  ({ areas: [], devices: [], entities: [], ...r }) as unknown as Registries;
const WEEK = 7 * 86_400_000;

describe('tafel and monitor', () => {
  const values: [string, string, string][] = [
    ['processor_use', '1', '%'], ['memory_use_percent', '45.7', '%'], ['disk_use_percent', '91', '%'], ['memory_free', '3215.6', 'MiB'],
  ];
  const entities = home(...values.map(([k, state, unit]) => entity(`sensor.${k}`, state, { friendly_name: k, unit_of_measurement: unit })));
  const reg = registries({ entities: values.map(([k]) => ({ entity_id: `sensor.${k}`, platform: 'systemmonitor' })) });

  it('takes the health from the three figures alone', () => {
    const { level, gauges } = systemTafel(entities, reg);
    expect(level).toBe('critical');
    expect(gauges.map((g) => `${g.kind} ${g.value} ${g.load}`)).toEqual(['cpu 1 ok', 'ram 45.7 ok', 'disk 91 critical']);
    expect(systemTafel(entities, null)).toEqual({ level: 'unknown', gauges: [] });
  });

  it('does not repeat the rings in the monitor', () => {
    const { gauges } = systemTafel(entities, reg);
    const metrics = systemMetrics(entities, reg, NOW);
    expect(monitorRows(metrics, gauges, true).map((m) => m.id)).toEqual(['sensor.memory_free']);
    expect(monitorRows(metrics, gauges, false)).toHaveLength(4);
    // only the rings' values, or nothing that answers: no card, except while editing
    const rest = metrics.filter((m) => m.id !== 'sensor.memory_free');
    expect(monitorRows(rest, gauges, true)).toEqual([]);
    expect(monitorRows(rest, gauges, true, true)).toHaveLength(3);
    const silent = systemMetrics(home(...values.map(([k]) => entity(`sensor.${k}`, 'unavailable'))), reg, NOW);
    expect(monitorRows(silent, [], false)).toEqual([]);
  });

  it('says when the machine started and leaves an address whole', () => {
    const list = systemMetrics(
      home(entity('sensor.last_boot', new Date(NOW - 5.2 * 86_400_000).toISOString()), entity('sensor.ipv4_address', '192.0.2.7')),
      registries({ entities: ['last_boot', 'ipv4_address'].map((k) => ({ entity_id: `sensor.${k}`, platform: 'systemmonitor' })) }),
      NOW,
    );
    expect(list.map((m) => m.value)).toEqual(expect.arrayContaining([{ kind: 'started', days: 5, hours: 4 }, { kind: 'text', text: '192.0.2.7' }]));
  });

  it('knows an order for every number of columns', () => {
    for (const n of [1, 2, 3, 4]) expect([...systemCardOrder(n)].sort()).toEqual(['activity', 'batteries', 'system_hero', 'system_monitor']);
  });
});

describe('batteries', () => {
  const bat = (id: string, friendly_name: string, state: string) => entity(`sensor.${id}`, state, { device_class: 'battery', friendly_name });
  const entities = home(
    bat('thermostat', 'Thermostat Bad Batterie', '50'), bat('own', 'Fernbedienung', '50'), bat('storage', 'Batteriespeicher Ladestand', '79'),
    bat('ear_l', 'Kopfhörer Battery Left', '30'), bat('ear_r', 'Kopfhörer Battery Right', '31'), bat('gone', 'Zaun Batterie', 'unavailable'),
    bat('alone', 'Klingel Battery', 'unknown'), bat('lamp', 'Lampenschirm Akku', '80'),
  );
  const reg = registries({
    areas: [{ area_id: 'bad', name: 'Bad' }, { area_id: 'haus', name: 'Gartenhaus' }],
    devices: [
      { id: 'd1', name: 'Thermostat Bad', area_id: 'bad' }, { id: 'd2', name: 'Drücker', area_id: 'bad' }, { id: 'd3', name: 'Batteriespeicher', area_id: 'haus' },
      { id: 'd4', name: 'Kopfhörer' }, { id: 'd5', name: 'Zaun', area_id: 'haus' }, { id: 'd6', name: 'Lampe' },
    ],
    entities: [
      { entity_id: 'sensor.thermostat', device_id: 'd1' }, { entity_id: 'sensor.own', device_id: 'd2' }, { entity_id: 'sensor.storage', device_id: 'd3', area_id: 'bad' },
      { entity_id: 'sensor.ear_l', device_id: 'd4' }, { entity_id: 'sensor.ear_r', device_id: 'd4' }, { entity_id: 'sensor.gone', device_id: 'd5' },
      { entity_id: 'sensor.lamp', device_id: 'd6' },
    ],
  });

  it("carry the device's name, the lowest first, those without a value last", () => {
    const list = deviceBatteries(entities, reg, { locale: 'en', ownName: (id) => (id === 'sensor.lamp' ? 'Leselicht' : undefined) });
    expect(list.map((b) => b.name)).toEqual(['Kopfhörer Left', 'Kopfhörer Right', 'Fernbedienung', 'Thermostat Bad', 'Batteriespeicher', 'Leselicht', 'Klingel', 'Zaun']);
    // the room only where the name does not say it; the entity's own room wins over the device's
    expect(list.map((b) => b.room)).toEqual([null, null, 'Bad', null, 'Bad', null, null, 'Gartenhaus']);
    expect(list.slice(-2).every((b) => b.charge === null && b.level === null && !b.low)).toBe(true);
  });

  it('leave hidden sensors out', () => {
    expect(deviceBatteries(entities, reg, { hidden: ['sensor.own', 'sensor.gone'] }).map((b) => b.id)).not.toEqual(
      expect.arrayContaining(['sensor.own']),
    );
  });
});

describe("a battery's half year", () => {
  const weeks = (means: (number | null)[], spread = 1): BatteryWeek[] =>
    means.flatMap((mean, i) => {
      const start = NOW - (means.length - 1 - i) * WEEK - WEEK / 2;
      return mean === null ? [] : [{ start, end: start + WEEK, mean, min: mean - spread / 2, max: mean + spread / 2 }];
    });

  it('names a fast drop, counted since the last change or gap', () => {
    expect(fastBatteryDrop(weeks([80, 77, 74, 71, 68, 65, 62, 59, 56]))).toEqual({ points: 24, weeks: 8 });
    expect(fastBatteryDrop(weeks([80, 79, 78, 77, 76, 75]))).toBeNull(); // slow
    expect(fastBatteryDrop(weeks([90, 80, 70]))).toBeNull(); // too short
    expect(fastBatteryDrop(weeks([40, 35, 100, 95, 90, 85, 80]))).toEqual({ points: 20, weeks: 4 }); // changed
    expect(fastBatteryDrop(weeks([90, 85, null, 70, 65, 60]))).toBeNull(); // a week without a value
    expect(fastBatteryDrop(weeks([90, 80, 70, 60, 50, 40], 40))).toBeNull(); // gets charged
  });

  it('draws one line per stretch and ends at the charge now', () => {
    const lines = batteryTrendLines(weeks([80, 78, null, 60, 58]), 57, NOW);
    expect(lines.map((l) => l.map((p) => p.v))).toEqual([[80, 78], [60, 57]]);
    expect(lines[1]!.at(-1)!.t).toBe(NOW);
    expect(batteryTrendLines([], 50, NOW)).toEqual([]);
  });

  it("reads Home Assistant's answer", () => {
    const parsed = parseBatteryWeeks({ a: [{ start: 2, end: 3, mean: 5 }, { start: 1, end: 2, mean: 6, min: 4, max: 7 }, { start: 3, end: 4, mean: null }], b: null });
    expect(parsed).toEqual({ a: [{ start: 1, end: 2, mean: 6, min: 4, max: 7 }, { start: 2, end: 3, mean: 5, min: 5, max: 5 }], b: [] });
  });
});

describe('what does not answer', () => {
  it('stands by room and by integration, and adds up', () => {
    const ids = ['light.a', 'sensor.a', 'light.b', 'sensor.b', 'switch.b', 'sensor.car1', 'sensor.car2', 'sensor.loose', 'sensor.none', 'light.hid', 'sensor.c'];
    const entities = home(...ids.map((id) => entity(id, id === 'switch.b' ? 'on' : 'unavailable')));
    const of = (entity_id: string, device_id: string, platform = 'mqtt') => ({ entity_id, device_id, platform });
    const u = unavailableReport(
      entities,
      registries({
        areas: [{ area_id: 'bad', name: 'Bad' }, { area_id: 'flur', name: 'Flur' }],
        devices: [
          { id: 'a', name: 'Licht', area_id: 'flur' }, { id: 'b', name: 'Ofen', area_id: 'bad' }, { id: 'car', name: 'Auto' },
          { id: 'c', name: 'Sensor', area_id: 'flur' }, { id: 'gone', name: 'Alt', area_id: 'removed' },
        ],
        entities: [
          of('light.a', 'a'), of('sensor.a', 'a'), of('light.b', 'b'), of('sensor.b', 'b'), of('switch.b', 'b'), of('sensor.car1', 'car', 'audi'),
          of('sensor.car2', 'car', 'audi'), of('sensor.loose', 'gone'), of('light.hid', 'a'), of('sensor.c', 'c', 'zha'),
        ],
      }),
      ['light.hid'],
    );
    expect(u.rooms.map((r) => [r.name, ...r.devices.map((d) => `${d.device.name} ${d.down}/${d.total}`)])).toEqual([['Flur', 'Licht 2/2', 'Sensor 1/1']]);
    expect(u.partly.map((d) => `${d.device.name} ${d.down}/${d.total}`)).toEqual(['Ofen 2/3']);
    expect(u.elsewhere.map((g) => `${g.platform} ${g.entityIds.length}`)).toEqual(['audi 2', 'null 1', 'mqtt 1']);
    expect([u.devicesOut, u.count]).toEqual([2, 9]);
  });
});

describe('the last changes', () => {
  const at = (day: number, h: number, m = 0) => new Date(2026, 11, day, h, m).getTime();
  const entities = home(
    entity('light.a', 'on', {}, at(22, 21)), entity('switch.plan', 'triggered', {}, at(22, 20)), entity('light.b', 'unavailable', {}, at(22, 19)),
    entity('sensor.x', '5', {}, at(22, 18)), entity('lock.c', 'locked', {}, at(21, 23, 50)), entity('fan.hidden', 'on', {}, at(21, 12)),
    entity('cover.d', 'open', { device_class: 'garage' }, at(20, 8)),
  );

  it('are the newest first, without what is hidden or says nothing', () => {
    expect(recentChanges(entities, ['fan.hidden'], 10).map((e) => e.entity_id)).toEqual(['light.a', 'lock.c', 'cover.d']);
    expect(recentChanges(entities, [], 1)).toHaveLength(1);
  });

  it('stand by local day, with the time under a day and the day without one', () => {
    const days = changeDays(recentChanges(entities, ['fan.hidden'], 10));
    const t = (key: string) => key;
    expect(days.map((d) => dayTitle(d.day, NOW, t as never, 'de'))).toEqual(['entityDetail.today', 'entityDetail.yesterday', 'Sonntag, 20. Dezember']);
    expect(changeTime(NOW - 30_000, NOW, t as never, 'de')).toBe('energy.now.title');
    expect(changeTime(at(22, 7, 5), NOW, t as never, 'de')).toBe('07:05');
    expect(changeTime(at(21, 23, 50), NOW, t as never, 'de')).toBe('entityDetail.yesterday');
    expect(changeTime(at(21, 23, 50), NOW, t as never, 'de', true)).toBe('23:50');
    expect(changeTime(at(20, 8), NOW, t as never, 'de')).toBe('20.12.');
  });

  it('show a garage door and a camera as what they are', () => {
    expect(changeSymbol(entities['cover.d']!)).toBe('warehouse');
    const motion = entity('binary_sensor.m', 'on', { device_class: 'motion' });
    expect([changeSymbol(motion), changeSymbol(motion, true)]).toEqual(['person-standing', 'video']);
  });
});
