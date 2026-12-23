/**
 * [fork] The scenes page's numbers (`pages/Scenes.tsx`), pure and shared: the head card, the activity list and the
 * native app (`HAPulseKit/Home/ScenesPage.swift`, golden cases `scenesPage.json`) count the same.
 *
 * A scene's state is the time of its last activation. `unknown` (never activated) and `unavailable` (Home Assistant
 * does not reach it) are no activation.
 */

import type { HassEntity } from './types.js';

/** How many scenes the activity list shows. */
export const SCENE_ACTIVITY_MAX = 8;

/** When a scene was activated last, or null: never, unavailable, unreadable. */
export function sceneActivatedAt(scene: HassEntity): number | null {
  const t = Date.parse(scene.state);
  return Number.isFinite(t) ? t : null;
}

export interface SceneUsage {
  /** The scenes activated so far, the last one first (same time: as they come). */
  activated: HassEntity[];
  /** How many of them were activated today, in the viewer's time zone. */
  today: number;
}

export function sceneUsage(scenes: readonly HassEntity[], now: number): SceneUsage {
  const activated = scenes
    .map((scene) => ({ scene, at: sceneActivatedAt(scene) }))
    .filter((x): x is { scene: HassEntity; at: number } => x.at !== null)
    .sort((a, b) => b.at - a.at);
  const day = new Date(now);
  const isToday = (at: number) => {
    const d = new Date(at);
    return d.getFullYear() === day.getFullYear() && d.getMonth() === day.getMonth() && d.getDate() === day.getDate();
  };
  return { activated: activated.map((x) => x.scene), today: activated.filter((x) => isToday(x.at)).length };
}

/** The section of the scenes without a room. */
export const SCENE_GENERAL = 'general';

/** The rooms that have scenes, by name; the scenes without a room last. */
export function sceneAreaIds(areaOfScene: readonly string[], areaName: (areaId: string) => string | undefined): string[] {
  return [...new Set(areaOfScene)].sort((a, b) => {
    if (a === SCENE_GENERAL) return 1;
    if (b === SCENE_GENERAL) return -1;
    return (areaName(a) ?? a).localeCompare(areaName(b) ?? b);
  });
}
