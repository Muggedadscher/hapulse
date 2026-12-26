/**
 * [fork] The forecast of a weather entity: subscribed from Home Assistant, which no longer has it in the entity's
 * attributes. A `forecast` attribute still counts where there is one (demo home, old template weather).
 */

import { useEffect, useState } from 'react';
import { preferredForecastType } from '@hapulse/core';
import type { HassEntity, WeatherForecast } from '@hapulse/core';
import { getLiveConnection, useConnectionStore } from '../stores/connectionStore';

const NONE: WeatherForecast[] = [];

export function useWeatherForecast(entity: HassEntity): WeatherForecast[] {
  const id = entity.entity_id;
  const own = entity.attributes.forecast;
  const type = Array.isArray(own) ? null : preferredForecastType(entity);
  const connected = useConnectionStore((s) => s.status === 'connected');
  const [got, setGot] = useState<{ id: string; list: WeatherForecast[] } | null>(null);

  useEffect(() => {
    if (!type || !connected) return;
    return getLiveConnection()?.subscribeWeatherForecast(id, type, (list) => setGot({ id, list }));
  }, [id, type, connected]);

  if (Array.isArray(own)) return own;
  return type && got?.id === id ? got.list : NONE;
}
