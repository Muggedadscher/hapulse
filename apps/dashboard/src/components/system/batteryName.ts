import type { HassEntity } from '@hapulse/core';
import type { EntityNamer } from '../../lib/entityName';

/** [fork] A battery sensor's name on the system page: without the word "Battery", an own name from the settings first. */
export function batteryName(entity: HassEntity, nameOf: EntityNamer): string {
  const id = entity.entity_id.split('.')[1]!;
  return nameOf(entity, id).replace(/_/g, ' ').replace(/\bbattery\b/gi, '').trim() || id;
}
