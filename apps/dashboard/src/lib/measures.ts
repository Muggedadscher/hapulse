import type { HassEntity } from '@hapulse/core';

const missing = (state: string) => state === 'unavailable' || state === 'unknown';

/** [fork] What core `isNumericHistory` will say of this entity, before its history is there (as in the native app,
 *  `EntityHistory.measures`): the detail keeps a chart's place for it, else that of the band of states. */
export const measures = (e: HassEntity): boolean =>
  (missing(e.state) ? !!e.attributes['unit_of_measurement'] : e.state !== '' && !Number.isNaN(Number(e.state)));
