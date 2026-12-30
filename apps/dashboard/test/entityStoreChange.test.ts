import { beforeEach, describe, expect, it } from 'vitest';
import type { HassEntity, HassEntityMap } from '@hapulse/core';
import { useEntityStore } from '../src/stores/entityStore';

const e = (id: string, state = 'off'): HassEntity => ({
  entity_id: id, state, attributes: {}, last_changed: '', last_updated: '', context: { id: '', parent_id: null, user_id: null },
});
const start: HassEntityMap = { 'light.a': e('light.a'), 'sensor.b': e('sensor.b', '1'), 'light.c': e('light.c') };
const store = () => useEntityStore.getState();

/** The lists per domain must always say the same as the map itself. */
function expectInStep() {
  const { entities, byDomain, entityCount } = store();
  expect(entityCount).toBe(Object.keys(entities).length);
  expect(Object.values(byDomain).flat().map((x) => x.entity_id).sort()).toEqual(Object.keys(entities).sort());
  for (const x of Object.values(byDomain).flat()) expect(x).toBe(entities[x.entity_id]);
}

describe('entity store: what an update changed', () => {
  beforeEach(() => { store().reset(); store().setEntities(start); });

  it('names the changed ids and keeps the lists of the other domains', () => {
    const lights = store().byDomain['light'];
    store().setEntities({ ...start, 'sensor.b': e('sensor.b', '2') });
    expect(store().change).toEqual({ from: start, ids: ['sensor.b'] });
    expect(store().byDomain['light']).toBe(lights);
    expect(store().byDomain['sensor']![0]!.state).toBe('2');
    expectInStep();
  });

  it('says "look at all" when an entity comes, goes or is swapped for another', () => {
    const { 'light.c': _gone, ...less } = start;
    store().setEntities(less);
    expect(store().change.ids).toBeNull();
    expectInStep();
    store().setEntities({ ...less, 'fan.d': e('fan.d') });
    expect(store().change.ids).toBeNull();
    expectInStep();
    store().setEntities({ ...less, 'fan.x': e('fan.x') });
    expect(store().change.ids).toBeNull();
    expectInStep();
  });
});
