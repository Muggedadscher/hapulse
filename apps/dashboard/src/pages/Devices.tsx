/**
 * [fork] The devices page, as in the native app (docs/GLEICHSTAND.md "Geräte"): the home's health with four counts, then
 * the devices by room, as lists or tiles. The devices without a room (often most of them, network devices) stand on a
 * page of their own. A search or a filter turns the page into one list of results.
 */

import { useMemo, useRef, useState } from 'react';
import { Boxes, ChevronLeft, Cpu, DoorOpen, Eye, Inbox, LayoutGrid, List, ListFilter } from 'lucide-react';
import { useLocation, useNavigate } from 'react-router';
import { deviceSearch, deviceSections, formatNumber } from '@hapulse/core';
import type { DeviceFilter, DeviceModel } from '@hapulse/core';
import { leaveSubPage, openSubPage } from '../app/glas/subPage';
import { useLevelGrid } from '../app/glas/useLevelGrid';
import { DeviceDetailsModal } from '../components/devices/DeviceDetailsModal';
import { DeviceRow, DeviceTile } from '../components/devices/DeviceItem';
import { integrationLabel } from '../components/devices/deviceMeta';
import { HeaderMenu, menuChoice } from '../components/glas/HeaderMenu';
import { LevelCards } from '../components/glas/LevelCards';
import { NoResults } from '../components/glas/NoResults';
import { SearchField } from '../components/glas/SearchField';
import { DevicesTafel } from '../components/glas/tafel/DevicesTafel';
import { SystemList, SystemRow } from '../components/system/SystemRow';
import { Card } from '../components/ui/Card';
import { EmptyState } from '../components/ui/EmptyState';
import { PageHeaderActions } from '../components/ui/PageHeaderActions';
import { useDevices } from '../ha/useDevices';
import { useLocale, useT } from '../i18n/useT';
import { useColumns } from '../lib/useColumns';
import { useDeviceStore } from '../stores/deviceStore';
import { useSettingsStore } from '../stores/settingsStore';
import { useUIStore } from '../stores/uiStore';
import './Page.css';
import './Devices.css';

const UNASSIGNED = '/devices/unassigned';
const NO_FILTER: DeviceFilter = { text: '', room: '', integration: '' };

export function Devices() {
  const unassigned = useLocation().pathname === UNASSIGNED;
  const closeEntityDetail = useUIStore((s) => s.closeEntityDetail);
  const [showHidden, setShowHidden] = useState(false);
  const [open, setOpen] = useState<{ device: DeviceModel; request: number } | null>(null);
  // the inspector has room for one window
  const openWindow = (device: DeviceModel) => {
    closeEntityDetail();
    setOpen((w) => ({ device, request: (w?.request ?? 0) + 1 }));
  };
  return (
    <>
      <DevicesPage
        key={unassigned ? 'unassigned' : 'all'}
        unassigned={unassigned}
        showHidden={showHidden}
        onShowHidden={setShowHidden}
        openId={open?.device.id}
        onOpen={openWindow}
      />
      <DeviceDetailsModal device={open?.device ?? null} open={open !== null} request={open?.request} onClose={() => setOpen(null)} />
    </>
  );
}

interface DevicesPageProps {
  unassigned: boolean;
  showHidden: boolean;
  onShowHidden: (on: boolean) => void;
  openId: string | undefined;
  onOpen: (device: DeviceModel) => void;
}

function DevicesPage({ unassigned, showHidden, onShowHidden, openId, onOpen }: DevicesPageProps) {
  const t = useT();
  const locale = useLocale();
  const navigate = useNavigate();
  const { pathname, state: from } = useLocation();
  const { state, progress, devices: all, summary, hidden } = useDevices(showHidden);
  const editMode = useUIStore((s) => s.editMode);
  const tiles = useDeviceStore((s) => s.deviceTiles);
  const setTiles = useDeviceStore((s) => s.setDeviceTiles);
  const hiddenEntities = useSettingsStore((s) => s.customization.hiddenEntities);
  const hiddenSet = useMemo(() => new Set(hiddenEntities), [hiddenEntities]);
  const [filter, setFilter] = useState(NO_FILTER);
  const pageRef = useRef<HTMLDivElement>(null);
  const columns = useColumns(pageRef);

  const devices = useMemo(() => (unassigned ? all.filter((d) => d.areaName === null) : all), [all, unassigned]);
  const search = useMemo(() => deviceSearch(devices, (i) => integrationLabel(t, i), locale), [devices, t, locale]);
  const hasHidden = hidden.some((d) => !unassigned || d.areaName === null);
  const filtering = filter.text.trim() !== '' || filter.room !== '' || filter.integration !== '';
  // the rooms in columns that end on one line
  const level = columns > 1 && !tiles && !unassigned && !filtering && state !== 'loading' && devices.length > 0;
  useLevelGrid(pageRef, level, [level, columns], { most: columns, from: 0 });
  const number = (n: number) => formatNumber(n, locale, { maxDecimals: 0 });

  const list = (title: string, found: DeviceModel[], withRoom = false) => {
    const item = (d: DeviceModel) => ({ device: d, hiddenEntities: hiddenSet, selected: d.id === openId, onOpen });
    return (
      <section key={title} className="devices-section">
        <div className="g-list-head">
          <h2>{title}</h2>
          <span>{number(found.length)}</span>
        </div>
        {tiles ? (
          <div className="devices-tiles">{found.map((d) => <DeviceTile key={d.id} {...item(d)} />)}</div>
        ) : (
          <Card className="devices-list">
            <SystemList label={title} spread={level}>{found.map((d) => <DeviceRow key={d.id} {...item(d)} withRoom={withRoom} />)}</SystemList>
          </Card>
        )}
      </section>
    );
  };

  const rooms = () => {
    const sections = deviceSections(devices);
    const withRoom = sections.filter((s) => s.name !== null);
    const rest = sections.find((s) => s.name === null)?.devices.length ?? 0;
    return (
      <>
        {level ? (
          <LevelCards cards={Object.fromEntries(withRoom.map((s) => [`room_${s.id}`, list(s.name!, s.devices)]))} />
        ) : (
          <div className="devices-column">{withRoom.map((s) => list(s.name!, s.devices))}</div>
        )}
        {rest > 0 && (
          <Card className="devices-list">
            <SystemList>
              <SystemRow
                id="unassigned"
                round
                icon={<Inbox size={18} strokeWidth={2} />}
                name={t('devices.card.unassigned')}
                value={number(rest)}
                chevron
                onOpen={() => openSubPage(navigate, UNASSIGNED, pathname)}
              />
            </SystemList>
          </Card>
        )}
      </>
    );
  };

  const content = () => {
    if (state === 'loading') {
      return (
        <div className="devices-loading" role="status" aria-live="polite">
          <div className="devices-loading__top">
            <span className="devices-loading__label">{t('devices.loading')}</span>
            <span className="devices-loading__pct data-font">{progress}%</span>
          </div>
          <div className="devices-loading__bar">
            <div className="devices-loading__bar-fill" style={{ width: `${progress}%` }} />
          </div>
          <p className="devices-loading__hint">{t('devices.loadingHint')}</p>
        </div>
      );
    }
    if (devices.length === 0) {
      return (
        <EmptyState icon={<Cpu size={36} strokeWidth={1.5} />} title={t('devices.empty.title')} description={t('devices.empty.description')} />
      );
    }
    if (filtering) {
      const found = search.matches(filter);
      return found.length === 0 ? (
        <NoResults text={t('devices.emptyFilter')} onReset={() => setFilter(NO_FILTER)} />
      ) : (
        list(t('devices.results.title'), found, true)
      );
    }
    if (unassigned) return list(t('nav.devices'), devices);
    return (
      <>
        <DevicesTafel summary={summary} />
        {rooms()}
      </>
    );
  };

  const choice = (key: 'room' | 'integration', icon: React.ReactNode, title: string, none: string, options: { id: string; label: string }[]) =>
    menuChoice(key, icon, title, [{ id: '', label: none }, ...options], filter[key], (id) => setFilter((f) => ({ ...f, [key]: id })));
  const view = (toTiles: boolean, label: string, icon: React.ReactNode) => ({
    key: label, group: t('devices.toolbar.viewModeAria'), label, icon, checked: tiles === toTiles, onSelect: () => setTiles(toTiles),
  });

  const searchField = (
    <SearchField
      value={filter.text}
      onChange={(text) => setFilter((f) => ({ ...f, text }))}
      placeholder={t('devices.toolbar.searchPlaceholder')}
      label={t('devices.toolbar.searchAria')}
    />
  );
  // the phone's "Fertig" of another page's editing takes the menu's place
  const actions = editMode ? null : (
    <PageHeaderActions>
      <HeaderMenu
        label={t('devices.toolbar.filterAria')}
        icon={<ListFilter size={20} strokeWidth={2} />}
        active={filter.room !== '' || filter.integration !== ''}
        items={[
          ...(unassigned ? [] : [choice('room', <DoorOpen size={18} strokeWidth={2} />, t('devices.toolbar.room'), t('devices.toolbar.allRooms'), search.rooms)]),
          choice('integration', <Boxes size={18} strokeWidth={2} />, t('devices.toolbar.integration'), t('devices.toolbar.allIntegrations'), search.integrations),
          view(false, t('devices.toolbar.list'), <List size={18} strokeWidth={2} />),
          view(true, t('devices.toolbar.tiles'), <LayoutGrid size={18} strokeWidth={2} />),
          ...(hasHidden || showHidden
            ? [{
                key: 'hidden', label: t('devices.toolbar.showHidden'), icon: <Eye size={18} strokeWidth={2} />,
                checked: showHidden, onSelect: () => onShowHidden(!showHidden),
              }]
            : []),
        ]}
      />
    </PageHeaderActions>
  );

  if (unassigned) {
    return (
      <div className="page settings-page g-set-sub g-sys-page devices-page stagger-rise" ref={pageRef}>
        <div className="g-set-sub__bar">
          <button type="button" className="g-back g-set-sub__back" aria-label={t('common.back')} onClick={() => leaveSubPage(navigate, from, pathname)}>
            <ChevronLeft size={22} strokeWidth={2} aria-hidden="true" />
          </button>
          <h1 className="g-set-sub__title">{t('devices.card.unassigned')}</h1>
        </div>
        <div className="g-search-row">
          {searchField}
          {actions}
        </div>
        {content()}
      </div>
    );
  }
  return (
    <div className="page devices-page stagger-rise" ref={pageRef}>
      <div className="page__header-row g-search-head">
        <h1 className="page__title">{t('devices.title')}</h1>
        {searchField}
        {actions}
      </div>
      {content()}
    </div>
  );
}
