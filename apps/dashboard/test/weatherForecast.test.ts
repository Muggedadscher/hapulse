import { describe, expect, it } from 'vitest';
import { parseForecast, preferredForecastType, supportsForecast, upcomingForecast } from '@hapulse/core';
import type { HassEntity } from '@hapulse/core';

const weather = (attributes: Record<string, unknown>) =>
  ({ entity_id: 'weather.x', state: 'cloudy', attributes, last_changed: '', last_updated: '', context: { id: '', parent_id: null, user_id: null } }) as HassEntity;

describe('forecast type of a weather entity', () => {
  it('days first, hours only without them', () => {
    expect(preferredForecastType(weather({ supported_features: 3 }))).toBe('daily');
    expect(preferredForecastType(weather({ supported_features: 6 }))).toBe('twice_daily');
    expect(preferredForecastType(weather({ supported_features: 2 }))).toBe('hourly');
  });
  it('never asks for a type the entity does not announce', () => {
    expect(preferredForecastType(weather({ supported_features: 0 }))).toBeNull();
    expect(preferredForecastType(weather({}))).toBeNull();
    expect(supportsForecast(weather({ supported_features: 1 }), 'hourly')).toBe(false);
  });
});

describe('parseForecast', () => {
  it('reads what Home Assistant sends and keeps the decimals', () => {
    const raw = [{ datetime: '2026-12-24T00:00:00Z', condition: 'cloudy', temperature: 10, templow: 8, precipitation: 0.5, wind_speed: 27.8, precipitation_probability: null }];
    expect(parseForecast(raw, 'daily')).toEqual([
      { datetime: '2026-12-24T00:00:00Z', condition: 'cloudy', temperature: 10, templow: 8, precipitation: 0.5, wind_speed: 27.8 },
    ]);
  });
  it('drops entries without time or temperature; no forecast is an empty list', () => {
    expect(parseForecast(null, 'daily')).toEqual([]);
    expect(parseForecast([null, { temperature: 3 }, { datetime: 'x', temperature: 3 }, { datetime: '2026-12-24T00:00:00Z', temperature: null }], 'daily')).toEqual([]);
  });
  it('day and night become one day', () => {
    const raw = [
      { datetime: '2026-12-24T18:00:00Z', is_daytime: false, temperature: 1, condition: 'cloudy' },
      { datetime: '2026-12-25T06:00:00Z', is_daytime: true, temperature: 9, condition: 'sunny' },
      { datetime: '2026-12-25T18:00:00Z', is_daytime: false, temperature: 2, condition: 'cloudy' },
    ];
    expect(parseForecast(raw, 'twice_daily')).toEqual([{ datetime: '2026-12-25T06:00:00Z', temperature: 9, templow: 2, condition: 'sunny' }]);
  });
});

describe('upcomingForecast', () => {
  const at = (d: Date) => ({ datetime: d.toISOString(), temperature: 1, condition: 'cloudy' });
  const now = new Date(2026, 11, 25, 0, 30);
  it('keeps today from its first minute and drops yesterday', () => {
    const list = [at(new Date(2026, 11, 24, 1)), at(new Date(2026, 11, 25, 0)), at(new Date(2026, 11, 26, 1))];
    expect(upcomingForecast(list, false, now)).toEqual(list.slice(1));
  });
  it('keeps the current hour and drops the ones before', () => {
    const list = [at(new Date(2026, 11, 24, 23)), at(new Date(2026, 11, 25, 0)), at(new Date(2026, 11, 25, 1))];
    expect(upcomingForecast(list, true, now)).toEqual(list.slice(1));
  });
});
