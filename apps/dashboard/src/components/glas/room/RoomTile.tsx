/**
 * [fork] A device, sensor or button of a room as a tile (docs/GLAS-DESIGN.md §7.10; the native app's `HPRoomTile`): the
 * whole tile is one button. A tap switches what can be switched, runs a button or script, else opens the detail; a long
 * press, a right click or the context-menu key opens the context menu with "Details". Rules in roomTileLook.ts, looks
 * in styles/glas/room.css.
 */

import { Fan, Lamp, Lightbulb, Power, RefreshCw, Tv } from 'lucide-react';
import type { LucideIcon } from 'lucide-react';
import { useState } from 'react';
import { contactStatus, domainOf, formatEntityState, formatNumber, overviewLook } from '@hapulse/core';
import type { HassEntity } from '@hapulse/core';
import { callService } from '../../../ha/service';
import { useLocale, useStateLabel, useT } from '../../../i18n/useT';
import { useUIStore } from '../../../stores/uiStore';
import { binaryLabel } from '../../cards/SensorTile';
import { DomainIcon } from '../../settings/DomainIcon';
import { GlasMenuTarget } from '../GlasMenuTarget';
import { roomTileAction, roomTileChip } from './roomTileLook';

const ICONS: Record<string, LucideIcon> = { fan: Fan, lamp: Lamp, lightbulb: Lightbulb, power: Power, 'refresh-cw': RefreshCw, tv: Tv };
/** The devices whose symbol the overview chooses, too. */
const OVERVIEW_DOMAINS = new Set(['light', 'switch', 'fan', 'media_player', 'input_boolean']);
/** Their state is the time they last ran: not shown. */
const RUNNABLE = new Set(['button', 'input_button', 'script']);

function TileIcon({ entity }: { entity: HassEntity }) {
  const Icon = OVERVIEW_DOMAINS.has(domainOf(entity.entity_id)) ? (ICONS[overviewLook(entity).symbol] ?? Power) : null;
  return Icon ? <Icon size={20} strokeWidth={1.75} /> : <DomainIcon entity={entity} size={20} />;
}

function useTileState(entity: HassEntity): string {
  const t = useT();
  const sl = useStateLabel();
  const locale = useLocale();
  const domain = domainOf(entity.entity_id);
  if (RUNNABLE.has(domain) && entity.state !== 'unavailable') return '';
  const { level } = overviewLook(entity);
  if (domain === 'light' && level !== null) return `${formatNumber(level, locale)} %`;
  if (domain === 'binary_sensor' && contactStatus(entity.state) !== 'unavailable') {
    return binaryLabel(entity.attributes['device_class'] as string | undefined, entity.state === 'on', t);
  }
  return formatEntityState(entity, locale, sl);
}

export function RoomTile({ entity, name }: { entity: HassEntity; name: string }) {
  const openEntityDetail = useUIStore((s) => s.openEntityDetail);
  // a/b starts the pulse again on every tap
  const [pulse, setPulse] = useState(0);
  const id = entity.entity_id;
  const state = useTileState(entity);
  const action = roomTileAction(entity);
  const on = overviewLook(entity).on;

  const act = () => {
    if (action.kind === 'open') return openEntityDetail(id);
    setPulse((n) => n + 1);
    void callService(action.domain, action.kind === 'toggle' ? 'toggle' : action.service, {}, { entity_id: id });
  };

  return (
    <GlasMenuTarget entityId={id} name={name}>
      <button
        type="button"
        className="g-rtile"
        data-entity={id}
        data-chip={roomTileChip(entity)}
        data-dim={entity.state === 'unavailable' || undefined}
        data-pulse={pulse ? (pulse % 2 ? 'a' : 'b') : undefined}
        aria-pressed={action.kind === 'toggle' ? on : undefined}
        aria-haspopup={action.kind === 'open' ? 'dialog' : undefined}
        onClick={act}
      >
        <span className="g-device__circle" aria-hidden="true">
          <TileIcon entity={entity} />
        </span>
        <span className="g-device__text">
          <span className="g-device__name">{name}</span>
          {state && <span className="g-device__state">{state}</span>}
        </span>
      </button>
    </GlasMenuTarget>
  );
}
