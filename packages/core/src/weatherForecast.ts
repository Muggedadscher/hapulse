/**
 * [fork] Weather forecasts as Home Assistant delivers them today. Since 2024.4 a `weather.*` entity has no `forecast`
 * attribute any more: clients subscribe with `weather/subscribe_forecast` (HAConnection.subscribeWeatherForecast) and
 * may only ask for the types the entity announces in `supported_features`.
 *
 * Pure, no DOM: the native app uses the same rules.
 */

import type { HassEntity, WeatherForecast } from './types.js';

export type ForecastType = 'daily' | 'hourly' | 'twice_daily';

/** Home Assistant's `WeatherEntityFeature` flags. */
const FORECAST_FEATURE: Readonly<Record<ForecastType, number>> = { daily: 1, hourly: 2, twice_daily: 4 };

const HOUR_MS = 3_600_000;

/** Whether the entity delivers this type of forecast. */
export function supportsForecast(entity: HassEntity, type: ForecastType): boolean {
  const features = entity.attributes.supported_features;
  return typeof features === 'number' && (features & FORECAST_FEATURE[type]) !== 0;
}

/** The forecast for a list of days: daily, else built from day and night, else the next hours; null = none at all. */
export function preferredForecastType(entity: HassEntity): ForecastType | null {
  return (['daily', 'twice_daily', 'hourly'] as const).find((type) => supportsForecast(entity, type)) ?? null;
}

const num = (v: unknown): number | undefined => (typeof v === 'number' && Number.isFinite(v) ? v : undefined);

/**
 * The `forecast` list of a `weather/subscribe_forecast` event (null while the source has none). Entries without a valid
 * time or temperature are dropped; of day and night (`twice_daily`) the day entries stay, with the following night's
 * temperature as the low.
 */
export function parseForecast(raw: unknown, type: ForecastType): WeatherForecast[] {
  if (!Array.isArray(raw)) return [];
  const out: WeatherForecast[] = [];
  for (const item of raw as unknown[]) {
    if (!item || typeof item !== 'object') continue;
    const r = item as Record<string, unknown>;
    const temperature = num(r.temperature);
    if (typeof r.datetime !== 'string' || Number.isNaN(Date.parse(r.datetime)) || temperature === undefined) continue;
    if (type === 'twice_daily' && r.is_daytime === false) {
      const day = out[out.length - 1];
      if (day && day.templow === undefined) day.templow = temperature;
      continue;
    }
    const entry: WeatherForecast = {
      datetime: r.datetime,
      temperature,
      condition: typeof r.condition === 'string' ? r.condition : '',
    };
    const templow = num(r.templow);
    const precipitation = num(r.precipitation);
    const wind = num(r.wind_speed);
    if (templow !== undefined) entry.templow = templow;
    if (precipitation !== undefined) entry.precipitation = precipitation;
    if (wind !== undefined) entry.wind_speed = wind;
    out.push(entry);
  }
  return out;
}

/** Without the days before today and the hours before the current one: a source may keep sending them for a while. */
export function upcomingForecast(list: readonly WeatherForecast[], hourly: boolean, now: Date = new Date()): WeatherForecast[] {
  const from = hourly
    ? now.getTime() - HOUR_MS + 1
    : new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
  return list.filter((entry) => Date.parse(entry.datetime) >= from);
}
