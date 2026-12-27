/**
 * [fork] The rooms with a thermostat and their temperature (core `roomTemperature`: the chosen source, else the room's
 * sensor, else the thermostat's own reading), for the climate card and the climate chip.
 */

import { roomTemperature } from '@hapulse/core';
import type { HassEntity, HassEntityMap, Room } from '@hapulse/core';

export interface ClimateRoom {
  id: string;
  name: string;
  entity: HassEntity;
  currentTemp: number | null;
  /** the room sensor's unit; null = the thermostat's reading, in Home Assistant's unit */
  currentUnit: string | null;
}

export function climateRooms(
  rooms: readonly Room[],
  entities: HassEntityMap,
  sources: Readonly<Record<string, string>>,
): ClimateRoom[] {
  return rooms.flatMap((room) => {
    const id = room.domains['climate']?.[0];
    const entity = id ? entities[id] : undefined;
    if (!entity) return [];
    const temperature = roomTemperature(room, entities, sources[room.id]);
    return [{ id: room.id, name: room.name, entity, currentTemp: temperature?.value ?? null, currentUnit: temperature?.unit ?? null }];
  });
}
