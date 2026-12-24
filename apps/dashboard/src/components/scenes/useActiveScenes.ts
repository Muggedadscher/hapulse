/** [fork] The scenes that still hold (core `activeScene.ts`), re-read when an entity changes; stable while they stay. */

import { useShallow } from 'zustand/react/shallow';
import { activeSceneIds } from '@hapulse/core';
import { useEntityStore } from '../../stores/entityStore';

export function useActiveScenes(): ReadonlySet<string> {
  return useEntityStore(useShallow((s) => activeSceneIds(Object.values(s.entities), s.entities, Date.now())));
}
