import React from 'react';
import { DoorOpen, Lightbulb, Lock, LockOpen, Music2, ShieldAlert, Thermometer, Users, Waves } from 'lucide-react';
import { climateSpan, formatNumber } from '@hapulse/core';
import type { HassEntityMap, Room } from '@hapulse/core';
import { EditBadge } from '../ui/EditBadge';
import { SortableGrid } from '../ui/SortableGrid';
import { SortableItem } from '../ui/SortableItem';
import { GarageSummaryIcon } from '../garage/GarageIcon';
import { summaryTone } from '../garage/garageText';
import { StateSpan } from '../glas/StateSpan';
import { lockTone } from '../security/lockLogic';
import { chipLines, summaryCounts, type ChipId, type ChipLines } from './chipLabels';
import { applyStoredOrder } from '../../lib/order';
import { climateRooms } from '../../lib/climateRooms';
import { useRoomTemperatureSources } from '../../lib/roomTemperatureSource';
import { useEntityName } from '../../lib/entityName';
import { useLocale, useStateLabel, useT } from '../../i18n/useT';
import './home.css';

/** The climate's chip leads to a window like the others, but the stored list of chips does not know it: it is neither
 *  moved nor hidden while editing (as in the native app). */
export type ChipWindowId = ChipId | 'climate';

/** The circle's colour; only a state colours it. */
type ChipTone = 'yellow' | 'orange' | 'blue' | 'teal' | 'green' | 'alert' | 'danger';

interface ChipDef extends ChipLines {
  id: ChipWindowId;
  icon: React.ReactNode;
  tone?: ChipTone | undefined;
}

interface SummaryChipsProps {
  entities: HassEntityMap;
  /** The rooms whose thermostats the climate chip sums up. */
  rooms: readonly Room[];
  enabledChips: string[];
  /** Edit mode: show all chips + eye badges + drag-to-reorder */
  editMode?: boolean | undefined;
  onToggleChip?: ((chipId: string) => void) | undefined;
  /** Non-edit mode: called when user clicks a chip to open its modal */
  onChipClick?: ((chipId: ChipWindowId) => void) | undefined;
  /** Stored chip display order (chip ids). */
  order?: string[] | undefined;
  /** Called with the new chip-id order after a drag. */
  onReorder?: ((ids: string[]) => void) | undefined;
}

/** Until the user moved `id` themselves, it stands right before or after `anchor`. */
function placeBeside(ids: ChipId[], id: ChipId, anchor: ChipId, offset: 0 | 1, order: string[] | undefined): ChipId[] {
  if (!ids.includes(id) || !ids.includes(anchor) || order?.includes(id)) return ids;
  const rest = ids.filter((x) => x !== id);
  rest.splice(rest.indexOf(anchor) + offset, 0, id);
  return rest;
}

/** [fork] The overview's chips (GLAS-DESIGN §7.5, as in the native app): a circle with the symbol, beside it what it is
 *  and below how it stands. A tap opens the chip's window. */
export function SummaryChips({
  entities,
  rooms,
  enabledChips,
  editMode = false,
  onToggleChip,
  onChipClick,
  order,
  onReorder,
}: SummaryChipsProps) {
  const nameOf = useEntityName();
  const t = useT();
  const locale = useLocale();
  const sl = useStateLabel();
  const temperatureSources = useRoomTemperatureSources();
  // The counts come from core (chipCounts.ts), so the chips' windows show the same (K97).
  const counts = summaryCounts(entities);
  const lines = chipLines(counts, t, sl, (e) => nameOf(e, e.entity_id.split('.')[1]));

  const doorsWarn = counts.openDoorWindow > 0 || counts.unreachableDoorWindow > 0;
  const alarmState = counts.alarm?.state ?? null;
  const garageTone = summaryTone(counts.garages);
  const locksTone = lockTone(counts.locks);

  const defs: Record<ChipId, ChipDef & { present: boolean }> = {
    // someone at home is no state worth a colour
    people: { id: 'people', ...lines.people, icon: <Users />, present: true },
    lights: { id: 'lights', ...lines.lights, icon: <Lightbulb />, tone: counts.lightsOn > 0 ? 'yellow' : undefined, present: true },
    doors: { id: 'doors', ...lines.doors, icon: <DoorOpen />, tone: doorsWarn ? 'alert' : undefined, present: true },
    // armed is green, triggered red; arming, pending and the rest stay a warning (K87)
    alarm: {
      id: 'alarm', ...lines.alarm, icon: <ShieldAlert />, present: alarmState != null,
      tone: alarmState == null || alarmState === 'disarmed' ? undefined
        : alarmState === 'triggered' ? 'danger' : alarmState.startsWith('armed') ? 'green' : 'alert',
    },
    media: { id: 'media', ...lines.media, icon: <Music2 />, tone: counts.mediaPlaying > 0 ? 'blue' : undefined, present: true },
    pool: { id: 'pool', ...lines.pool, icon: <Waves />, tone: counts.pool.running ? 'teal' : undefined, present: counts.pool.present },
    garage: {
      id: 'garage', ...lines.garage, icon: <GarageSummaryIcon tone={garageTone} size={21} />, present: counts.garages.total > 0,
      tone: garageTone === 'open' ? 'danger' : garageTone === 'unavailable' ? 'alert' : undefined,
    },
    locks: {
      id: 'locks', ...lines.locks, icon: locksTone === 'open' ? <LockOpen /> : <Lock />, present: counts.locks.total > 0,
      tone: locksTone === 'open' ? 'danger' : locksTone === 'problem' ? 'alert' : undefined,
    },
  };

  // Edit mode shows the hidden ones too; the alarm chip stays there without a panel, as before.
  const visible = (Object.keys(defs) as ChipId[]).filter((id) =>
    editMode ? defs[id].present || id === 'alarm' : defs[id].present && enabledChips.includes(id));
  let ids = applyStoredOrder(visible, order) as ChipId[];
  ids = placeBeside(ids, 'pool', 'media', 0, order);
  ids = placeBeside(ids, 'garage', 'doors', 1, order);
  ids = placeBeside(ids, 'locks', ids.includes('garage') ? 'garage' : 'doors', 1, order);
  const chips: ChipDef[] = ids.map((id) => defs[id]);

  // From the coldest to the warmest room with a thermostat, behind the lights, without them at the end.
  const span = editMode
    ? null
    : climateSpan(climateRooms(rooms, entities, temperatureSources).map((r) => ({ entity: r.entity, temperature: r.currentTemp })));
  if (span) {
    const from = formatNumber(span.low, locale, { maxDecimals: 0 });
    const to = formatNumber(span.high, locale, { maxDecimals: 0 });
    const lights = ids.indexOf('lights');
    chips.splice(lights < 0 ? chips.length : lights + 1, 0, {
      id: 'climate',
      title: t('home.climate.title'),
      value: from === to ? `${to}°` : t('glas.chips.climateRange', { from, to: `${to}°` }),
      icon: <Thermometer />,
      tone: span.heating ? 'orange' : span.cooling ? 'blue' : undefined,
    });
  }

  if (chips.length === 0) return null;

  return (
    <SortableGrid
      items={chips.map((c) => c.id)}
      onReorder={(next) => onReorder?.(next)}
      editMode={editMode}
      className="summary-chips"
    >
      {chips.map((chip) => {
        const hidden = editMode && !enabledChips.includes(chip.id);
        const content = (
          <>
            <StateSpan on={chip.tone} icon className="summary-chip__icon" aria-hidden="true">{chip.icon}</StateSpan>
            <span className="summary-chip__text">
              <span className="summary-chip__title">{chip.title}</span>
              <StateSpan on={chip.value} className="summary-chip__value">{chip.value}</StateSpan>
            </span>
          </>
        );
        return (
          <SortableItem key={chip.id} id={chip.id} editMode={editMode}>
            <div className={`summary-chip-wrap${editMode ? ' summary-chip-wrap--editing' : ''}`}>
              {editMode ? (
                <div
                  data-chip={chip.id}
                  data-tone={hidden ? undefined : chip.tone}
                  className={`summary-chip edit-item-outline${hidden ? ' summary-chip--edit-hidden' : ''}`}
                >
                  {content}
                </div>
              ) : (
                <button
                  type="button"
                  data-chip={chip.id}
                  data-tone={chip.tone}
                  className="summary-chip summary-chip--clickable"
                  onClick={() => onChipClick?.(chip.id)}
                  aria-haspopup="dialog"
                  aria-label={`${chip.title}, ${chip.value}`}
                >
                  {content}
                </button>
              )}
              {editMode && onToggleChip && (
                <EditBadge
                  hidden={hidden}
                  toggleLabel={t(hidden ? 'home.summaryChips.showChipAria' : 'home.summaryChips.hideChipAria', { id: chip.title })}
                  onToggleHidden={() => onToggleChip(chip.id)}
                />
              )}
            </div>
          </SortableItem>
        );
      })}
    </SortableGrid>
  );
}
