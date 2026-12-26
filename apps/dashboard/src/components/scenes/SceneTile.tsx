/**
 * [fork] A scene's tile, the same on the overview, in a room and on the scenes page (as in the native app,
 * `SceneTileCell`): symbol in its circle, the name, below it "Active" or how many devices the scene sets. A tap runs the
 * scene, a long press or a right click opens the menu. A scene Home Assistant does not reach is pale and says so; it
 * does not run.
 */

import React, { useId, useState } from 'react';
import { sceneMembers, sceneTone } from '@hapulse/core';
import type { HassEntity } from '@hapulse/core';
import { callService } from '../../ha/service';
import { useT } from '../../i18n/useT';
import { GlasMenuTarget } from '../glas/GlasMenuTarget';
import { SceneRing } from '../glas/home/SceneRing';
import { SceneIcon } from './SceneIcon';
import { sceneHaName } from './sceneText';

interface SceneTileProps {
  scene: HassEntity;
  /** the name shown (the user's own one, or without the room's name) */
  name: string;
  /** the position among its neighbours, which colours the plain sparkles */
  index: number;
  isActive: boolean;
  /** what a screen reader says, e.g. "Szene aktivieren: Kochen" */
  label: string;
  className?: string | undefined;
  /** "3 Geräte" below the name; the room page leaves it out, as the native app does. */
  countMembers?: boolean;
}

export function SceneTile({ scene, name, index, isActive, label, className, countMembers = true }: SceneTileProps) {
  const t = useT();
  const subId = useId();
  // the tile tapped pulses and sweeps its ring; a/b restarts the animation on every tap
  const [taps, setTaps] = useState(0);
  // the look follows the scene, not the name the user gave it
  const haName = sceneHaName(scene);
  const members = sceneMembers(scene).length;
  const gone = scene.state === 'unavailable';
  const active = isActive && !gone;
  const sub = gone
    ? t('entityState.unavailable')
    : active
      ? t('home.scenes.active')
      : countMembers && members > 0
        ? t('home.scenes.members', { count: members })
        : null;

  function activate() {
    if (gone) return;
    setTaps((n) => n + 1);
    void callService('scene', 'turn_on', {}, { entity_id: scene.entity_id });
  }

  return (
    <GlasMenuTarget entityId={scene.entity_id} name={name}>
      <button
        type="button"
        className={['scene-tile', className].filter(Boolean).join(' ')}
        onClick={activate}
        // not `disabled`: the menu with the details stays within reach
        aria-disabled={gone || undefined}
        aria-label={label}
        aria-describedby={sub ? subId : undefined}
        data-active={active || undefined}
        data-tone={sceneTone(haName, index)}
        data-swept={taps ? (taps % 2 ? 'a' : 'b') : undefined}
      >
        <span className="scene-tile__icon" aria-hidden="true">
          <SceneIcon name={haName} size={18} />
          {active && <SceneRing />}
        </span>
        <span className="scene-tile__name">{name}</span>
        {sub && (
          <span className="scene-tile__sub" id={subId}>
            {sub}
          </span>
        )}
      </button>
    </GlasMenuTarget>
  );
}
