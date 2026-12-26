/**
 * [fork] All thermostats, as in the native app (`ClimateWindow`): by room name, each as the room page's tile with − / +
 * and its room's heating plan, then the (de)humidifiers. The modes are in the detail (a tap on the tile).
 */
import { useCallback, useState } from 'react';
import { Droplets, Thermometer } from 'lucide-react';
import { climateTone, formatNumber, roomTemperature } from '@hapulse/core';
import type { HassEntity } from '@hapulse/core';
import { Modal } from '../../ui/Modal';
import { EmptyState } from '../../ui/EmptyState';
import { RoomClimateTile } from '../../glas/room/RoomClimateTile';
import { HeatingPlanStrip } from '../../heating/HeatingPlanStrip';
import { useHeatingPlanAreas } from '../../heating/useHeatingPlan';
import { HumidifierRows, roomHumidifiers } from '../HumidifierRows';
import { useEntityMap, useRooms } from '../../../ha/hooks';
import { useTemperatureUnit } from '../../../ha/temperatureUnit';
import { useLocale, useT } from '../../../i18n/useT';
import { useEntityName } from '../../../lib/entityName';
import { useRoomTemperatureSources } from '../../../lib/roomTemperatureSource';
import { useEntityStore } from '../../../stores/entityStore';
import { useSettingsStore } from '../../../stores/settingsStore';

interface ClimateAllModalProps {
  open: boolean;
  onClose: () => void;
}

const isClimate = (e: HassEntity) => e.entity_id.startsWith('climate.');

export function ClimateAllModal({ open, onClose }: ClimateAllModalProps) {
  const t = useT();
  // while a heating plan's window is open above, this one does not close
  const [planOpen, setPlanOpen] = useState(false);
  const close = useCallback(() => {
    if (!planOpen) onClose();
  }, [planOpen, onClose]);
  // "4 heizen · 1 kühlt"; a closed window follows no entity
  const subtitle = useEntityStore((s) => {
    const all = open ? Object.values(s.entities).filter(isClimate) : [];
    if (all.length === 0) return undefined;
    const tones = all.filter((e) => e.state !== 'off' && e.state !== 'unavailable').map(climateTone);
    const heat = tones.filter((x) => x === 'heat').length;
    const cool = tones.filter((x) => x === 'cool').length;
    const parts = [heat > 0 && t('glas.climate.heating', { count: heat }), cool > 0 && t('glas.climate.cooling', { count: cool })].filter(Boolean);
    return parts.length > 0 ? parts.join(' · ') : t('glas.climate.idle');
  });
  return (
    <Modal open={open} onClose={close} title={t('home.chipmodals.climateAll.title')} subtitle={subtitle} icon={<Thermometer size={20} strokeWidth={1.75} />}>
      <ClimateList onPlan={setPlanOpen} />
    </Modal>
  );
}

function ClimateList({ onPlan }: { onPlan: (open: boolean) => void }) {
  const t = useT();
  const locale = useLocale();
  const nameOf = useEntityName();
  const entities = useEntityMap();
  const rooms = useRooms();
  const unit = useTemperatureUnit();
  const planAreas = useHeatingPlanAreas();
  const sources = useRoomTemperatureSources();
  const overrides = useSettingsStore((s) => s.customization.entityOverrides);
  const humidifiers = roomHumidifiers(rooms, entities, nameOf);

  const rows = Object.values(entities)
    .filter(isClimate)
    .map((entity) => {
      const id = entity.entity_id;
      const room = rooms.find((r) => r.domains['climate']?.includes(id));
      // a room's only thermostat is called like the room, as on the card, and says the room's temperature
      const alone = room?.domains['climate']?.length === 1 ? room : undefined;
      const warm = alone && roomTemperature(alone, entities, sources[alone.id]);
      const current = !alone ? undefined
        : warm ? `${formatNumber(warm.value, locale, { minDecimals: 1, maxDecimals: 1 })} ${warm.unit ?? unit ?? '°'}`
        : typeof entity.attributes['current_temperature'] === 'number' ? '–'
        : undefined;
      const title = overrides[id]?.name || alone?.name || nameOf(entity, id.split('.')[1]?.replace(/_/g, ' '));
      return { entity, title, current, plan: rooms.find((r) => r.id === planAreas.get(id)) };
    })
    .sort((a, b) => a.title.localeCompare(b.title, locale, { numeric: true }) || a.entity.entity_id.localeCompare(b.entity.entity_id));

  if (rows.length === 0 && humidifiers.length === 0) {
    return (
      <EmptyState
        icon={<Thermometer size={32} strokeWidth={1.5} />}
        title={t('home.chipmodals.climateAll.emptyTitle')}
        description={t('home.chipmodals.climateAll.emptyDescription')}
      />
    );
  }
  return (
    <div className="g-win-list g-win-list--climate">
      {rows.length > 0 && (
        <div className="g-win-pairs">
          {rows.map(({ entity, title, current, plan }) => (
            <RoomClimateTile
              key={entity.entity_id}
              entity={entity}
              name={title}
              current={current}
              foot={plan ? <HeatingPlanStrip areaId={plan.id} roomName={plan.name} roomEntityIds={plan.entityIds} onSheetChange={onPlan} /> : null}
            />
          ))}
        </div>
      )}
      {humidifiers.length > 0 && (
        <section className="g-win-group">
          <h3 className="g-win-group__title g-win-group__title--large">
            <Droplets size={20} strokeWidth={1.75} aria-hidden="true" />
            {t('home.climate.humidity')}
          </h3>
          <div className="g-win-humid">
            <HumidifierRows humidifiers={humidifiers} bare />
          </div>
        </section>
      )}
    </div>
  );
}
