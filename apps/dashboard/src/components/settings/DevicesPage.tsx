/**
 * [fork] Settings → Geräte (admins), after the native app: first the room, then its devices on a page of their own
 * (/settings/devices/room.<id>); what is hidden and the favourites on top, the search over everything. The eye works at
 * once, a tap opens the device's window. Rules in deviceList.ts, looks in styles/glas/settings-admin.css.
 */

import { memo, useCallback, useMemo, useState } from 'react';
import type { ReactNode } from 'react';
import { ChevronRight, Eye, EyeOff, LayoutGrid, PackageOpen, SearchX, Shapes, Star } from 'lucide-react';
import { domainOf, formatEntityState, formatNumber, roomIconName } from '@hapulse/core';
import type { HassEntity, Room } from '@hapulse/core';
import { useRooms } from '../../ha/hooks';
import { useEntityStore } from '../../stores/entityStore';
import { useSettingsStore } from '../../stores/settingsStore';
import { useLocale, useStateLabel, useT } from '../../i18n/useT';
import type { TFunction } from '../../i18n/useT';
import { SearchField } from '../glas/SearchField';
import { Card } from '../ui/Card';
import { RoomDisplayIcon } from '../ui/RoomDisplayIcon';
import { DeviceEditModal } from './DeviceEditModal';
import { DomainIcon } from './DomainIcon';
import { SettingsLink } from './SettingsLink';
import { DeviceList, deviceScopeSub, withId } from './deviceList';
import type { DeviceListItem, DeviceScope } from './deviceList';
import { SettingsGroup } from './parts';
import { orderedIds } from './roomOrder';

/** What a page of the devices is called. */
export function deviceScopeTitle(scope: DeviceScope, rooms: readonly Room[], t: TFunction): string {
  if (scope === 'hidden') return t('settings.roomsPage.hidden');
  if (scope === 'favorites') return t('manage.devices.favorites');
  if (scope === 'none') return t('manage.devices.noRoom');
  return rooms.find((r) => r.id === scope.slice(5))?.name ?? '';
}

function useDeviceList(): DeviceList {
  const rooms = useRooms();
  const locale = useLocale();
  const entities = useEntityStore((s) => s.entities);
  const entityOverrides = useSettingsStore((s) => s.customization.entityOverrides);
  const hiddenEntities = useSettingsStore((s) => s.customization.hiddenEntities);
  const favorites = useSettingsStore((s) => s.customization.favorites);
  return useMemo(
    () => new DeviceList(rooms, entities, { entityOverrides, hiddenEntities, favorites }, locale),
    [rooms, entities, entityOverrides, hiddenEntities, favorites, locale],
  );
}

export function DevicesPage() {
  const t = useT();
  const rooms = useRooms();
  const devices = useDeviceList();
  const roomOrder = useSettingsStore((s) => s.customization.roomOrder);
  const [query, setQuery] = useState('');
  const searching = query.trim() !== '';
  const byId = new Map(rooms.map((r) => [r.id, r]));

  const row = (scope: DeviceScope, icon: ReactNode, note?: string) => (
    <ScopeRow key={scope} scope={scope} icon={icon} title={deviceScopeTitle(scope, rooms, t)} note={note} count={devices.count(scope)} />
  );

  return (
    <div className="g-devs">
      <SearchField
        value={query}
        onChange={setQuery}
        placeholder={t('manage.devices.search')}
        label={t('manage.devices.search')}
        clearLabel={t('settings.search.clear')}
      />
      {searching ? (
        <Results devices={devices} query={query} />
      ) : (
        <>
          <SettingsGroup>
            {row('hidden', <EyeOff size={22} strokeWidth={1.75} />)}
            {row('favorites', <Star size={22} strokeWidth={1.75} />)}
          </SettingsGroup>
          <SettingsGroup icon={<LayoutGrid size={18} strokeWidth={2} />} title={t('nav.rooms')}>
            {orderedIds(rooms.map((r) => r.id), roomOrder).map((id) => {
              const room = byId.get(id)!;
              return row(`room.${id}`, <RoomDisplayIcon roomIcon={room.icon} iconName={roomIconName(room)} isStatus={false} size={22} />);
            })}
            {row('none', <Shapes size={22} strokeWidth={1.75} />, t('manage.devices.noRoomSub'))}
          </SettingsGroup>
        </>
      )}
    </div>
  );
}

function ScopeRow({ scope, icon, title, note, count }: { scope: DeviceScope; icon: ReactNode; title: string; note: string | undefined; count: number }) {
  const locale = useLocale();
  return (
    <SettingsLink page="devices" sub={deviceScopeSub(scope)} className={`g-set-row${note ? ' g-set-row--two' : ''}`} data-scope={scope}>
      <span className="g-set-row__icon" aria-hidden="true">{icon}</span>
      <span className="g-set-row__label">
        {title}
        {note && <span className="g-set-row__sub">{note}</span>}
      </span>
      <span className="g-set-row__value">{formatNumber(count, locale)}</span>
      <ChevronRight className="g-set-row__chevron" size={18} strokeWidth={2} aria-hidden="true" />
    </SettingsLink>
  );
}

function Results({ devices, query }: { devices: DeviceList; query: string }) {
  const t = useT();
  const hits = devices.search(query);
  if (hits.length === 0) {
    return <Nothing icon={<SearchX size={44} strokeWidth={1.6} />} title={t('settings.search.none')} note={t('manage.devices.noneHint')} />;
  }
  return <Card className="settings-card"><DeviceRows items={hits} devices={devices} withRoom /></Card>;
}

/**
 * The devices of one room, those without one, the hidden ones or the favourites: what is shown above, what is hidden
 * below it.
 */
export function DeviceScopePage({ scope }: { scope: DeviceScope }) {
  const t = useT();
  const devices = useDeviceList();
  const items = devices.items(scope);
  const shown = items.filter((i) => !i.hidden);
  const hidden = items.filter((i) => i.hidden);
  // across the rooms every row names its own
  const withRoom = scope === 'hidden' || scope === 'favorites';
  const foot = t('manage.devices.foot');

  if (items.length === 0) {
    if (scope === 'hidden') return <Nothing icon={<Eye size={44} strokeWidth={1.6} />} title={t('manage.devices.nothingHidden')} />;
    if (scope === 'favorites') return <Nothing icon={<Star size={44} strokeWidth={1.6} />} title={t('manage.devices.noFavorites')} />;
    return <Nothing icon={<PackageOpen size={44} strokeWidth={1.6} />} title={t('room.empty.devices')} />;
  }
  return (
    <div className="g-devs">
      {shown.length > 0 && (
        <SettingsGroup icon={<Eye size={18} strokeWidth={2} />} title={t('settings.roomsPage.shown')} foot={hidden.length === 0 && foot}>
          <DeviceRows items={shown} devices={devices} withRoom={withRoom} />
        </SettingsGroup>
      )}
      {hidden.length > 0 && (
        <SettingsGroup icon={<EyeOff size={18} strokeWidth={2} />} title={t('settings.roomsPage.hidden')} foot={foot}>
          <DeviceRows items={hidden} devices={devices} withRoom={withRoom} />
        </SettingsGroup>
      )}
    </div>
  );
}

function DeviceRows({ items, devices, withRoom }: { items: DeviceListItem[]; devices: DeviceList; withRoom: boolean }) {
  const t = useT();
  const entities = useEntityStore((s) => s.entities);
  const [edited, setEdited] = useState<DeviceListItem | null>(null);
  const [open, setOpen] = useState(false);
  const update = useSettingsStore((s) => s.updateCustomization);
  const edit = useCallback((item: DeviceListItem) => {
    setEdited(item);
    setOpen(true);
  }, []);
  const hide = useCallback(
    (id: string, on: boolean) => update({ hiddenEntities: withId(useSettingsStore.getState().customization.hiddenEntities, id, on) }),
    [update],
  );
  const roomOf = (id: string) => devices.room(id)?.name ?? t('manage.devices.noRoom');
  return (
    <>
      {items.map((i) => (
        <DeviceRow
          key={i.id}
          entity={entities[i.id]!}
          name={i.name}
          original={i.original}
          hidden={i.hidden}
          favorite={i.favorite}
          room={withRoom ? roomOf(i.id) : null}
          onOpen={edit}
          onHide={hide}
        />
      ))}
      {edited && <DeviceEditModal key={edited.id} open={open} item={edited} room={roomOf(edited.id)} onClose={() => setOpen(false)} />}
    </>
  );
}

/** Their state is only when they were last used, as a bare timestamp: nothing to read here. */
const STAMPED = ['scene', 'button', 'input_button', 'event'];

interface DeviceRowProps {
  entity: HassEntity;
  name: string;
  original: string | null;
  hidden: boolean;
  favorite: boolean;
  /** the room a row names, where devices of several stand together */
  room: string | null;
  onOpen: (item: DeviceListItem) => void;
  onHide: (id: string, on: boolean) => void;
}

/** Only the rows whose device changed are drawn again: "Ohne Raum" can have hundreds. */
const DeviceRow = memo(function DeviceRow({ entity, name, original, hidden, favorite, room, onOpen, onHide }: DeviceRowProps) {
  const t = useT();
  const locale = useLocale();
  const stateLabel = useStateLabel();
  const id = entity.entity_id;
  // under another name what Home Assistant calls it, else how it is
  const stamped = STAMPED.includes(domainOf(id)) && entity.state !== 'unavailable';
  const line = original !== null ? `Home Assistant: ${original}` : stamped ? null : formatEntityState(entity, locale, stateLabel);
  const note = [room, line].filter(Boolean).join(' · ');
  return (
    <div className="g-set-row g-set-row--two g-devs__row" data-device={id} data-hidden={hidden || undefined}>
      <button type="button" className="g-devs__open" aria-haspopup="dialog" onClick={() => onOpen({ id, name, original, hidden, favorite })}>
        <span className="g-set-row__icon" aria-hidden="true"><DomainIcon entity={entity} size={22} /></span>
        <span className="g-set-row__label">
          {name}
          {note && <span className="g-set-row__sub">{note}</span>}
        </span>
        {favorite && (
          <span className="g-devs__star" role="img" aria-label={t('manage.device.favorite')}>
            <Star size={18} strokeWidth={1.5} fill="currentColor" aria-hidden="true" />
          </span>
        )}
      </button>
      <button
        type="button"
        className="g-set-eye"
        aria-pressed={hidden}
        aria-label={t(hidden ? 'settings.entities.showAria' : 'settings.entities.hideAria', { name })}
        onClick={() => onHide(id, !hidden)}
      >
        {hidden ? <EyeOff size={18} strokeWidth={2} /> : <Eye size={18} strokeWidth={2} />}
      </button>
    </div>
  );
});

/** Nothing to list: a symbol, what is the case, and what may help. */
function Nothing({ icon, title, note }: { icon: ReactNode; title: string; note?: string }) {
  return (
    <div className="g-no-results" role="status">
      <span aria-hidden="true">{icon}</span>
      <strong>{title}</strong>
      {note && <span>{note}</span>}
    </div>
  );
}
