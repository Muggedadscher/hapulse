/**
 * [fork] HeroLights — the lights of the main room as circles where the card is wide (docs/GLAS-DESIGN.md §7.8, user
 * decision E8). The circle switches the light (and pulses), the name below opens its detail. The same lights as the
 * card's light pill. Switching tells the card (`onAct`), which then keeps its room although another one may now be more
 * active.
 */

import { useState } from 'react';
import { formatEntityState, formatNumber, lightPercent, stripRoomName } from '@hapulse/core';
import type { HassEntity } from '@hapulse/core';
import { DomainIcon } from '../../settings/DomainIcon';
import { callService } from '../../../ha/service';
import { useSettingsStore } from '../../../stores/settingsStore';
import { useUIStore } from '../../../stores/uiStore';
import { useLocale, useStateLabel, useT } from '../../../i18n/useT';
import { useEntityName } from '../../../lib/entityName';

interface HeroLightsProps {
  lights: readonly HassEntity[];
  roomName: string;
  /** A light was switched here. */
  onAct: () => void;
}

export function HeroLights({ lights, roomName, onAct }: HeroLightsProps) {
  const t = useT();
  const sl = useStateLabel();
  const locale = useLocale();
  const nameOf = useEntityName();
  const overrides = useSettingsStore((s) => s.customization.entityOverrides);
  const openEntityDetail = useUIStore((s) => s.openEntityDetail);
  // the light switched last pulses; a/b starts the animation again on every tap
  const [pulse, setPulse] = useState<{ id: string; n: number } | null>(null);
  if (lights.length === 0) return null;

  return (
    <div className="g-hero-lights" role="group" aria-label={t('glas.hero.lightsAria', { name: roomName })}>
      {lights.map((entity) => {
        const id = entity.entity_id;
        const on = entity.state === 'on';
        const name = overrides[id]?.name || stripRoomName(nameOf(entity), roomName);
        const pct = lightPercent(entity);
        const state = pct !== null ? `${formatNumber(pct, locale)} %` : formatEntityState(entity, locale, sl);
        return (
          <div
            key={id}
            className="g-hero-light"
            data-on={on || undefined}
            data-pulse={pulse?.id === id ? (pulse.n % 2 ? 'a' : 'b') : undefined}
          >
            <button
              type="button"
              className="g-hero-light__toggle"
              aria-pressed={on}
              aria-label={name}
              disabled={entity.state === 'unavailable'}
              onClick={() => {
                setPulse((p) => ({ id, n: (p?.n ?? 0) + 1 }));
                onAct();
                void callService('light', 'toggle', {}, { entity_id: id });
              }}
            >
              <span className="g-hero-light__circle" aria-hidden="true">
                <DomainIcon entity={entity} size={23} />
              </span>
            </button>
            <button
              type="button"
              className="g-hero-light__open"
              aria-haspopup="dialog"
              aria-label={t('glas.home.detailAria', { name, state })}
              onClick={() => openEntityDetail(id)}
            >
              <span className="g-hero-light__name">{name}</span>
              <span className="g-hero-light__state">{state}</span>
            </button>
          </div>
        );
      })}
    </div>
  );
}
