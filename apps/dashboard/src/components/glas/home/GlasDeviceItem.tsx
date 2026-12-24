/**
 * [fork] A device as a tile, in the overview's favourites and rooms (docs/GLAS-DESIGN.md §7.10; the native app's
 * `HPDeviceTile`): its circle switches, the rest opens the detail; a long press opens the context menu. A device
 * HAPulse cannot switch (a vacuum, one that does not answer) opens the detail wherever it is tapped. The switch is
 * named by the device and says its state as pressed. Looks in styles/glas/home-cards.css.
 */

import { Fan, Lamp, Lightbulb, Power, RefreshCw, Tv } from 'lucide-react';
import type { LucideIcon } from 'lucide-react';
import { useState } from 'react';
import { domainOf, formatEntityState, formatNumber, isToggleable, overviewLook } from '@hapulse/core';
import type { HassEntity } from '@hapulse/core';
import { callService } from '../../../ha/service';
import { useLocale, useStateLabel, useT } from '../../../i18n/useT';
import { useUIStore } from '../../../stores/uiStore';
import { GlasMenuTarget } from '../GlasMenuTarget';

interface GlasDeviceItemProps {
  entity: HassEntity;
  /** As the tile's section needs it: without the room's name below the room's heading. */
  name: string;
  /** Its own full name, for the switch and the menu. */
  fullName: string;
  roomName: string | undefined;
}

const ICONS: Record<string, LucideIcon> = { fan: Fan, lamp: Lamp, lightbulb: Lightbulb, power: Power, 'refresh-cw': RefreshCw, tv: Tv };

export function GlasDeviceItem({ entity, name, fullName, roomName }: GlasDeviceItemProps) {
  const t = useT();
  const sl = useStateLabel();
  const locale = useLocale();
  const openEntityDetail = useUIStore((s) => s.openEntityDetail);
  // a/b starts the pulse again on every tap
  const [pulse, setPulse] = useState(0);
  const id = entity.entity_id;
  const domain = domainOf(id);
  const { symbol, tone, on, level } = overviewLook(entity);
  const Icon = ICONS[symbol] ?? Power;
  const switches = isToggleable(domain) && entity.state !== 'unavailable' && entity.state !== 'unknown';
  const state = level !== null ? `${formatNumber(level, locale)} %` : formatEntityState(entity, locale, sl);
  const circle = (
    <span className="g-device__circle" aria-hidden="true">
      <Icon size={20} strokeWidth={1.75} />
    </span>
  );

  const toggle = () => {
    setPulse((n) => n + 1);
    void callService(domain, 'toggle', {}, { entity_id: id });
  };

  return (
    <GlasMenuTarget entityId={id} name={fullName}>
      <li className="g-device" data-on={on || undefined} data-tone={tone} data-pulse={pulse ? (pulse % 2 ? 'a' : 'b') : undefined}>
        {switches && (
          <button type="button" className="g-device__toggle" aria-pressed={on} aria-label={fullName} onClick={toggle}>
            {circle}
          </button>
        )}
        <button
          type="button"
          className="g-device__open"
          aria-haspopup="dialog"
          aria-label={
            roomName
              ? t('glas.devices.detailAria', { name: fullName, room: roomName, state })
              : t('glas.home.detailAria', { name: fullName, state })
          }
          onClick={() => openEntityDetail(id)}
        >
          {!switches && circle}
          <span className="g-device__text">
            <span className="g-device__name">{name}</span>
            <span className="g-device__state">{state}</span>
          </span>
        </button>
      </li>
    </GlasMenuTarget>
  );
}
