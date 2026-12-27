/**
 * [fork] The hours and days a weather entity forecasts: subscribed from Home Assistant, which no longer has them in the
 * entity's attributes. The weather line and the weather window share one subscription per entity. A `forecast` attribute
 * still counts where there is one (Home Assistant before 2024.4, template weather).
 */

import { useEffect, useMemo } from 'react';
import { create } from 'zustand';
import { supportsForecast } from '@hapulse/core';
import type { ForecastType, HassEntity, WeatherForecast } from '@hapulse/core';
import { getLiveConnection, useConnectionStore } from '../stores/connectionStore';
import { demoForecast } from './demoWeather';

export interface Forecast {
  hourly: readonly WeatherForecast[];
  daily: readonly WeatherForecast[];
}

const NONE: Forecast = { hourly: [], daily: [] };

/** The last forecast of each entity; it stays for the next time its window opens. */
const useForecasts = create<Record<string, Forecast>>(() => ({}));

/** Who follows an entity, and how to stop its subscriptions. */
const feeds = new Map<string, { users: number; stop: () => void }>();

function follow(id: string, types: readonly ForecastType[]): () => void {
  let feed = feeds.get(id);
  if (!feed) {
    const conn = getLiveConnection();
    const stops = types.map((type) =>
      conn?.subscribeWeatherForecast(id, type, (list) =>
        useForecasts.setState((s) => ({ [id]: { ...(s[id] ?? NONE), [type === 'hourly' ? 'hourly' : 'daily']: list } }))));
    feed = { users: 0, stop: () => stops.forEach((stop) => stop?.()) };
    feeds.set(id, feed);
  }
  const mine = feed;
  mine.users++;
  return () => {
    if (--mine.users > 0) return;
    mine.stop();
    if (feeds.get(id) === mine) feeds.delete(id);
  };
}

/** The attribute's list: hours when its entries lie close together, else days. */
function ownForecast(list: readonly WeatherForecast[]): Forecast {
  const [first, second] = list;
  const hourly = !!first && !!second && Date.parse(second.datetime) - Date.parse(first.datetime) < 6 * 3_600_000;
  return hourly ? { hourly: list, daily: [] } : { hourly: [], daily: list };
}

export function useWeatherForecast(entity: HassEntity | undefined): Forecast {
  const id = entity?.entity_id;
  const own = entity?.attributes.forecast;
  const listed = Array.isArray(own);
  // Home Assistant refuses a kind the entity does not announce; the days may come as day and night
  const days = (['daily', 'twice_daily'] as const).find((type) => !!entity && supportsForecast(entity, type));
  const hours = !!entity && supportsForecast(entity, 'hourly');
  const connected = useConnectionStore((s) => s.status === 'connected');
  const demo = useConnectionStore((s) => s.demo);
  const got = useForecasts((s) => (id ? s[id] : undefined));

  useEffect(() => {
    if (!id || listed || demo || !connected) return undefined;
    const types: ForecastType[] = [...(hours ? (['hourly'] as const) : []), ...(days ? [days] : [])];
    return types.length > 0 ? follow(id, types) : undefined;
  }, [id, listed, demo, connected, hours, days]);

  return useMemo(() => {
    if (Array.isArray(own)) return ownForecast(own as WeatherForecast[]);
    if (demo) return entity && (hours || days) ? demoForecast(entity) : NONE;
    return (hours || days ? got : undefined) ?? NONE;
  }, [own, demo, entity, hours, days, got]);
}
