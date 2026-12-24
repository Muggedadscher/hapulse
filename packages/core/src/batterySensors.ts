/**
 * [fork] The batteries of the system page: every sensor with the class `battery`. One with a number belongs in the
 * list, the emptiest first. One without (`unavailable`, `unknown`) is `silent`: Home Assistant gets no charge from it,
 * often because the battery is empty, so the page names it instead of leaving it out. The app counts the same way
 * (`SystemPage.batteries`).
 */

import type { HassEntity } from './types.js';

export interface BatterySensors {
  known: HassEntity[];
  silent: HassEntity[];
}

export function batterySensors(entities: readonly HassEntity[], hidden: readonly string[] = []): BatterySensors {
  const known: HassEntity[] = [];
  const silent: HassEntity[] = [];
  for (const e of entities) {
    if (!e.entity_id.startsWith('sensor.') || e.attributes.device_class !== 'battery' || hidden.includes(e.entity_id)) continue;
    (Number.isNaN(parseFloat(e.state)) ? silent : known).push(e);
  }
  known.sort((a, b) => parseFloat(a.state) - parseFloat(b.state));
  return { known, silent };
}
