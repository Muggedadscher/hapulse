import { describe, expect, it } from 'vitest';
import {
  activeSceneIds, buildRooms, collectHints, detectWasteBins, overviewDevices, recentChanges, sceneMembers,
  DEMO_ENTITIES, DEMO_REGISTRIES,
} from '@hapulse/core';
import type { HassEntity, HassEntityMap } from '@hapulse/core';
import { summaryCounts } from '../src/components/home/chipLabels';
import { showsOnOverview } from '../src/ha/hooks';

const NOW = Date.parse('2026-12-30T10:00:00Z');
const STATES: Record<string, string[]> = {
  person: ['home', 'not_home'], lock: ['locked', 'unlocked', 'jammed', 'unavailable'], cover: ['open', 'closed', 'opening'],
  alarm_control_panel: ['disarmed', 'armed_away', 'triggered'], media_player: ['playing', 'off'], climate: ['heat', 'off'],
  sensor: ['5', '21.5', 'unavailable'],
};
// the demo home has neither a fan nor a robot
const like = (id: string): HassEntity => ({ ...DEMO_ENTITIES['light.living_room_ceiling']!, entity_id: id, state: 'off' });
const HOME: HassEntityMap = { ...DEMO_ENTITIES, 'fan.a': like('fan.a'), 'vacuum.a': like('vacuum.a') };
const rooms = buildRooms(DEMO_REGISTRIES, HOME);
const extra = new Set(Object.values(HOME).filter((e) => e.entity_id.startsWith('scene.')).flatMap(sceneMembers));

/** What the overview works out from its map. */
function overview(e: HassEntityMap) {
  const waste = detectWasteBins(e, { nowMs: NOW });
  return JSON.stringify({
    waste, chips: summaryCounts(e), devices: overviewDevices(e, rooms, DEMO_REGISTRIES), recent: recentChanges(e),
    hints: collectHints(Object.values(e), { now: NOW, waste, camerasNotRecording: 0 }),
    scenes: [...activeSceneIds(Object.values(e), e, NOW)],
  });
}

describe('the overview follows only what it shows', () => {
  it('says the same as with the whole map, whatever changes', () => {
    let seed = 7;
    const pick = <T>(a: readonly T[]): T => a[((seed = (seed * 1103515245 + 12345) & 0x7fffffff) >>> 8) % a.length]!;
    const ids = Object.keys(HOME);
    let whole: HassEntityMap = HOME, kept = whole, left = 0, moved = 0;
    for (let i = 0; i < 600; i++) {
      const before: HassEntity = whole[pick(ids)]!;
      const at = new Date(NOW - 1000 * (600 - i)).toISOString();
      const domain = before.entity_id.split('.')[0]!;
      // a scene's state is when it was activated
      const state = domain === 'scene' ? at : pick(STATES[domain] ?? ['on', 'off', 'unavailable']);
      const now = { ...before, state, last_changed: at, last_updated: at };
      const was = overview(whole);
      whole = { ...whole, [now.entity_id]: now };
      if (showsOnOverview(now, before, extra)) kept = whole;
      else left++;
      const is = overview(whole);
      if (is !== was) moved++;
      expect(overview(kept), now.entity_id).toBe(is);
    }
    // both ways happened, so the comparison says something
    expect(left).toBeGreaterThan(50);
    expect(moved).toBeGreaterThan(50);
  });

  it('leaves trackers and readings alone', () => {
    const e = (id: string, attributes = {}): HassEntity => ({ ...DEMO_ENTITIES[Object.keys(DEMO_ENTITIES)[0]!]!, entity_id: id, attributes });
    for (const x of [e('device_tracker.phone'), e('sensor.power', { device_class: 'power' })]) expect(showsOnOverview(x, x, new Set())).toBe(false);
    const t = e('sensor.t', { device_class: 'temperature' });
    expect(showsOnOverview(t, t, new Set())).toBe(true);
    expect(showsOnOverview(e('select.a'), e('select.a'), new Set(['select.a']))).toBe(true);
  });
});
