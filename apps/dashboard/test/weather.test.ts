import { describe, expect, it } from 'vitest';
import { sunToday, uvClass, weatherBars, weatherOutlook, weatherWet, windBearing, windFrom } from '@hapulse/core';
import type { HassEntity, WeatherForecast } from '@hapulse/core';
import de from '../../../packages/core/locales/de.json';
import en from '../../../packages/core/locales/en.json';
import {
  amount, clock, dayName, daylight, highLow, nextChange, sentence, shortHour, temperature, weatherTiles,
} from '../src/components/glas/weather/weatherText';
import type { TFunction } from '../src/i18n/useT';

// The same cases as the native app's WeatherTests.swift and WeatherTextTests.swift.

const translator = (dict: Record<string, string>) => ((key: string, vars: Record<string, string> = {}) =>
  (dict[key] ?? key).replace(/\{(\w+)\}/g, (_, name: string) => vars[name] ?? '')) as unknown as TFunction;
const tDe = translator(de);
const tEn = translator(en);

const plain = (s: string | null | undefined) => s?.replace(/[\u00a0\u202f]/g, ' ');
const at = (day: number, hour = 0, minute = 0) => new Date(2026, 11, day, hour, minute).getTime();
const entity = (state: string, attributes: Record<string, unknown> = {}, id = 'weather.home') =>
  ({ entity_id: id, state, attributes, last_changed: '', last_updated: '' }) as unknown as HassEntity;
const entry = (ms: number, condition: string, temperature: number, more: Partial<WeatherForecast> = {}): WeatherForecast =>
  ({ datetime: new Date(ms).toISOString(), condition, temperature, ...more });

describe('weather rules', () => {
  const now = at(24, 12, 20);
  const hours = (conditions: string[]) => conditions.map((c, i) => entry(at(24, 12 + i), c, 7));
  const outlook = (state: string, list: WeatherForecast[], span?: number) => {
    const o = weatherOutlook(state, list, now, span);
    return o && [o.kind, Date.parse(o.at.datetime)];
  };

  it('finds the next change', () => {
    const h = hours(['cloudy', 'cloudy', 'partlycloudy', 'rainy', 'rainy', 'cloudy']);
    expect(outlook('cloudy', h)).toEqual(['rain', at(24, 15)]);
    expect(outlook('rainy', h)).toEqual(['dry', at(24, 13)]);
    expect(outlook('cloudy', h, 2)).toBeNull();
    expect(outlook('sunny', hours(['sunny', 'cloudy']))).toBeNull();
    // the running hour says rain, the state does not yet: no "rain from 12" in the past
    expect(outlook('cloudy', hours(['rainy', 'cloudy', 'snowy']))).toEqual(['snow', at(24, 14)]);
    expect(outlook('pouring', hours(['rainy', 'rainy']))).toBeNull();
    expect(outlook('unavailable', h)).toBeNull();
    expect(outlook('cloudy', [])).toBeNull();
    expect([weatherWet('lightning-rainy'), weatherWet('fog')]).toEqual(['thunder', null]);
  });

  it('draws the days in one span', () => {
    const d = at(24);
    const days = [entry(d, '', 10, { templow: 5 }), entry(d, '', 15, { templow: 7 }), entry(d, '', 9)];
    expect(weatherBars(days, 8)).toEqual([{ from: 0, to: 0.5, now: 0.3 }, { from: 0.2, to: 1, now: null }, null]);
    // colder now than forecast: the span grows, the mark stays on it
    expect(weatherBars(days, -5)[0]).toEqual({ from: 0.5, to: 0.75, now: 0 });
    expect(weatherBars([entry(d, '', 4, { templow: 4 })], undefined)).toEqual([{ from: 0.5, to: 0.5, now: null }]);
    expect(weatherBars([entry(d, '', 4)], 3)).toEqual([null]);
    expect(weatherBars([], 3)).toEqual([]);
  });

  it("knows today's sun from the next rise and set", () => {
    const sun = (rise: number, set: number) =>
      entity('x', { next_rising: new Date(rise).toISOString(), next_setting: new Date(set).toISOString() }, 'sun.sun');
    expect(sunToday(sun(at(25, 8, 16), at(24, 16, 41)), at(24, 12))).toEqual({ rise: at(24, 8, 16), set: at(24, 16, 41) });
    expect(sunToday(sun(at(25, 8, 16), at(25, 16, 42)), at(24, 21))?.set).toBe(at(24, 16, 42));
    expect(sunToday(sun(at(24, 8, 16), at(24, 16, 41)), at(24, 4))?.rise).toBe(at(24, 8, 16));
    expect(sunToday(undefined, at(24))).toBeNull();
    expect(sunToday(entity('x', {}, 'sun.sun'), at(24))).toBeNull();
  });

  it('names the wind and the UV index', () => {
    expect([0, 22, 23, 90, 337, 338, 360, 720, -45].map(windFrom)).toEqual(['n', 'n', 'ne', 'e', 'nw', 'n', 'n', 'n', 'nw']);
    expect(windBearing(NaN)).toBeNull();
    expect([0, 2.4, 2.5, 5, 6, 8, 10.4, 11].map(uvClass)).toEqual(
      ['low', 'low', 'moderate', 'moderate', 'high', 'veryHigh', 'veryHigh', 'extreme']);
  });
});

describe('weather texts', () => {
  const now = at(24, 8, 55);
  const e = entity('cloudy', { temperature: 7.7 });
  const hourly = (mm?: number) => [
    entry(at(24, 8), 'cloudy', 8),
    entry(at(24, 21), 'rainy', 8, mm === undefined ? {} : { precipitation: mm }),
    entry(at(24, 22), 'cloudy', 7),
  ];
  const daily = [
    entry(at(24), 'cloudy', 10.2, { templow: 7.6 }),
    entry(at(25), 'rainy', 10, { templow: 7, precipitation: 6.1 }),
  ];

  it('says what comes', () => {
    expect(plain(temperature(e, 'de'))).toBe('8 °C');
    expect(plain(nextChange(e, hourly(0.2), now, tDe, 'de'))).toBe('Regen ab 21 Uhr');
    expect(plain(nextChange(e, hourly(0.2), now, tEn, 'en'))).toBe('Rain from 9 PM');
    expect(plain(nextChange(entity('rainy'), hourly().slice(1), at(24, 21, 30), tDe, 'de'))).toBe('Trocken ab 22 Uhr');
    const say = (mm: number | undefined, days: WeatherForecast[]) => plain(sentence(e, { hourly: hourly(mm), daily: days }, now, tDe, 'de'));
    expect(say(0.2, daily)).toBe('Ab 21 Uhr leichter Regen. Morgen 6,1 mm Regen.');
    // heavier, and an amount not known: just rain
    expect(say(4, [])).toBe('Ab 21 Uhr Regen.');
    expect(say(undefined, [])).toBe('Ab 21 Uhr Regen.');
    // nothing changes, nothing falls tomorrow
    expect(sentence(e, { hourly: [], daily: [entry(at(25), 'sunny', 5, { precipitation: 0 })] }, now, tDe, 'de')).toBeNull();
    // snow is not called rain
    expect(plain(sentence(e, { hourly: [], daily: [entry(at(25), 'snowy', 0, { precipitation: 12.4 })] }, now, tDe, 'de')))
      .toBe('Morgen 12 mm Niederschlag.');
    expect(highLow(daily[0], tDe, 'de')).toBe('Höchstens 10°, mindestens 8°');
    expect(highLow(undefined, tDe, 'de')).toBeNull();
  });

  it('writes amounts, hours and the daylight left', () => {
    expect([undefined, 0, 0.04].map((v) => amount(v, e, 'de'))).toEqual([null, null, null]);
    expect([0.05, 4, 12.4].map((v) => plain(amount(v, e, 'de')))).toEqual(['0,1 mm', '4 mm', '12 mm']);
    expect(plain(amount(0.2, entity('sunny', { precipitation_unit: 'in' }), 'en'))).toBe('0.2 in');
    const nine = at(24, 9);
    expect([shortHour(nine, 'de'), plain(shortHour(nine, 'en')), clock(nine, 'de')]).toEqual(['09', '9 AM', '09:00']);
    expect(dayName(nine, nine, tDe, 'de')).toBe('Heute');
    expect(dayName(at(25), nine, tDe, 'de')).toMatch(/^Fr/);
    const sun = { rise: at(24, 8, 15), set: at(24, 16, 41) };
    expect(plain(daylight(sun, nine, tDe, 'de'))).toBe('Noch 7 Std. 41 Min. hell');
    expect(daylight(sun, at(24, 20), tDe, 'de')).toBeNull();
  });

  it('puts what belongs together on one tile', () => {
    const tiles = (attributes: Record<string, unknown>) => weatherTiles(entity('cloudy', attributes), tDe, 'de');
    const all = tiles({
      temperature: 7.7, humidity: 79, wind_speed: 27.4, wind_gust_speed: 46.1, wind_bearing: 225, dew_point: 4.5, uv_index: 1,
      pressure: 1028.2, visibility: 47, apparent_temperature: 4, cloud_coverage: 88,
    });
    expect(all.map((x) => [x.kind, plain(x.value), plain(x.unit), plain(x.note)])).toEqual([
      ['wind', '27', 'km/h aus Südwest', 'Böen 46 km/h'],
      ['humidity', '79 %', undefined, 'Taupunkt 4,5 °C'],
      ['uvIndex', '1', 'Niedrig', undefined],
      ['pressure', '1028', 'hPa', 'Sichtweite 47 km'],
      ['feelsLike', '4 °C', undefined, undefined],
      ['cloudCover', '88 %', undefined, undefined],
    ]);
    // a figure without its partner stands alone
    expect(tiles({ wind_gust_speed: 46, dew_point: 4.5, visibility: 47 }).map((x) => x.kind)).toEqual(['gusts', 'dewPoint', 'visibility']);
    expect(tiles({ wind_speed: 5, wind_bearing: 'SW' })[0]?.number).toBe(225);
    expect(tiles({ wind_speed: 5 })[0]?.unit).toBe('km/h');
    expect(tiles({})).toEqual([]);
  });
});
