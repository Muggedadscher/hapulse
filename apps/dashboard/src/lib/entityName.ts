/**
 * [fork] An entity's name as the user sees it: the own name from Settings → Entities (`customization.entityOverrides`),
 * else Home Assistant's friendly name, else a fallback (the entity id). One rule for the windows, lists, hints and
 * questions, so a renamed door is called the same everywhere. The app does the same (`HomeSession.name(of:)`).
 */

import { useCallback } from 'react';
import { useSettingsStore } from '../stores/settingsStore';

interface Named {
  entity_id: string;
  attributes: Record<string, unknown>;
}

type Overrides = Readonly<Record<string, { name?: string | undefined } | undefined>>;

export function entityName(overrides: Overrides, e: Named, fallback: string = e.entity_id): string {
  return overrides[e.entity_id]?.name || ((e.attributes['friendly_name'] as string | undefined) ?? fallback);
}

export type EntityNamer = (e: Named, fallback?: string) => string;

/** The rule bound to the current settings; stable until a name changes. */
export function useEntityName(): EntityNamer {
  const overrides = useSettingsStore((s) => s.customization.entityOverrides);
  return useCallback<EntityNamer>((e, fallback) => entityName(overrides, e, fallback), [overrides]);
}
