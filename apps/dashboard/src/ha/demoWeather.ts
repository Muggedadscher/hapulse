/**
 * [fork] The demo home's weather as Home Assistant has it today: the forecast by subscription instead of in an
 * attribute, a value for every tile of the weather window, today's sun, and forecasts counted from the real clock.
 * Kept out of core's demo house, which the native app copies (the app's own: `DemoWeather.swift`, the same figures).
 */

import type { HassEntity, HassEntityMap, WeatherForecast } from '@hapulse/core';

const HOUR_MS = 3_600_000;

export function withDemoWeather(base: HassEntityMap, now = Date.now()): HassEntityMap {
  const weather = base['weather.home'];
  const sun = base['sun.sun'];
  if (!weather || !sun) return base;
  const { forecast: _forecast, ...own } = weather.attributes;
  const next = (hour: number, minute: number) => {
    const at = new Date(now);
    at.setHours(hour, minute, 0, 0);
    if (at.getTime() <= now) at.setDate(at.getDate() + 1);
    return at.toISOString();
  };
  return {
    ...base,
    'weather.home': {
      ...weather,
      attributes: {
        pressure: 1016, pressure_unit: 'hPa', wind_speed_unit: 'km/h', wind_bearing: 225, wind_gust_speed: 24, dew_point: 11.1,
        visibility: 30, visibility_unit: 'km', uv_index: 4, precipitation_unit: 'mm', ...own, supported_features: 3,
      },
    },
    'sun.sun': { ...sun, attributes: { ...sun.attributes, next_rising: next(6, 42), next_setting: next(19, 48) } },
  };
}

const tenth = (v: number) => Math.round(v * 10) / 10;

/** Light rain in five hours for four hours, more of it tomorrow; the days get a little warmer after that. */
export function demoForecast(entity: HassEntity, now = Date.now()): { hourly: WeatherForecast[]; daily: WeatherForecast[] } {
  const temperature = typeof entity.attributes.temperature === 'number' ? entity.attributes.temperature : 0;
  const start = Math.floor(now / HOUR_MS) * HOUR_MS;
  const curve = (at: number) => Math.cos(((new Date(at).getHours() - 15) / 24) * 2 * Math.PI) * 2.5;
  const rain: Record<number, number> = { 5: 0.4, 6: 1.2, 7: 0.9, 8: 0.3 };
  const hourly = Array.from({ length: 48 }, (_, h): WeatherForecast => {
    const at = start + h * HOUR_MS;
    const hour = new Date(at).getHours();
    const sky = h < 5 ? entity.state : h < 12 ? 'cloudy' : 'partlycloudy';
    const dark = hour < 6 || hour >= 20;
    return {
      datetime: new Date(at).toISOString(),
      condition: rain[h] !== undefined ? 'rainy' : dark && sky !== 'cloudy' ? 'clear-night' : sky,
      temperature: tenth(temperature + curve(at) - curve(start)),
      precipitation: rain[h] ?? 0,
    };
  });
  const days: [string, number, number, number][] = [
    ['rainy', 2, 0, 2.8], ['rainy', 1, -1, 6], ['cloudy', 0, -3, 0.2], ['partlycloudy', 1, -4, 0], ['sunny', 3, -3, 0],
    ['sunny', 4, -2, 0], ['partlycloudy', 5, 0, 0], ['lightning-rainy', 3, 1, 9], ['cloudy', 2, -1, 0], ['snowy', -4, -7, 3],
  ];
  const daily = days.map(([condition, high, low, precipitation], i): WeatherForecast => {
    const at = new Date(now);
    at.setHours(0, 0, 0, 0);
    at.setDate(at.getDate() + i);
    return { datetime: at.toISOString(), condition, temperature: tenth(temperature + high), templow: tenth(temperature + low), precipitation };
  });
  return { hourly, daily };
}
