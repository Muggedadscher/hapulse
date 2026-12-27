/** [fork] The settings' first page (draft 2): title, search, head card and the groups of rows, every row a page. */

import { useEffect, useRef, useState } from 'react';
import type { KeyboardEvent, ReactNode } from 'react';
import { useNavigate, useNavigationType } from 'react-router';
import {
  Archive, Bell, BellRing, Cable, ChevronRight, CircleUserRound, Cpu, House, Info, Languages, LayoutGrid, MonitorSmartphone, Palette, Search,
  ShieldCheck, SunMoon, User, Users, X,
} from 'lucide-react';
import type { LucideIcon } from 'lucide-react';
import { LOCALE_LABELS, formatNumber } from '@hapulse/core';
import { useFoundDoorbells } from '../../doorbell/useDoorbells';
import { useRooms } from '../../ha/hooks';
import { useDevices } from '../../ha/useDevices';
import { useLocale, useT } from '../../i18n/useT';
import type { TKey } from '../../i18n/useT';
import { usePushStore } from '../../push/pushStore';
import { pushSilence } from '../../push/pushText';
import { useDeviceStore } from '../../stores/deviceStore';
import { useGlobalSettingsStore } from '../../stores/globalSettingsStore';
import { effectiveMode, useSettingsStore } from '../../stores/settingsStore';
import { PageHeaderActions } from '../ui/PageHeaderActions';
import { connectionsSummary } from './connections';
import { useConnections } from './connectionsStore';
import { SettingsGroup } from './parts';
import { SettingsLink, takeListScroll } from './SettingsLink';
import { SettingsTafel } from './SettingsTafel';
import { SETTINGS_TITLES, searchSettings, settingsGroups, settingsPages, settingsPath } from './settingsNav';
import type { SettingsAccess, SettingsGroupId, SettingsPageId } from './settingsNav';

const ICONS: Record<SettingsPageId, LucideIcon> = {
  account: CircleUserRound,
  notifications: BellRing,
  appearance: SunMoon,
  language: Languages,
  device: MonitorSmartphone,
  rooms: LayoutGrid,
  devices: Cpu,
  doorbell: Bell,
  connections: Cable,
  everyone: Users,
  name: Palette,
  backup: Archive,
  about: Info,
};

const GROUPS: Record<SettingsGroupId, { titleKey: TKey; icon: LucideIcon; footKey?: TKey }> = {
  you: { titleKey: 'settings.group.you', icon: User },
  home: { titleKey: 'settings.group.home', icon: House },
  admin: { titleKey: 'settings.group.admin', icon: ShieldCheck, footKey: 'settings.group.adminFoot' },
};

const MODE_KEYS = {
  light: 'settings.appearance.mode.light',
  dark: 'settings.appearance.mode.dark',
  auto: 'settings.value.auto',
} as const;

/** What a row shows at its end. */
function useRowValues(rooms: number, devices: number): Partial<Record<SettingsPageId, string>> {
  const t = useT();
  const locale = useLocale();
  const mode = useSettingsStore(effectiveMode);
  const language = useSettingsStore((s) => s.language);
  const appName = useSettingsStore((s) => s.appName);
  const wall = useDeviceStore((s) => s.wallDisplay);
  const doorbells = useFoundDoorbells().length;
  const managed = useGlobalSettingsStore((s) => s.meta.managed);
  const connections = useConnections();
  const silent = usePushStore((s) => s.phase === 'ready' && pushSilence(s.devices) === 'denied');
  return {
    ...(silent ? { notifications: t('notify.off') } : {}),
    appearance: t(MODE_KEYS[mode]),
    language: language === 'auto' ? t('settings.value.auto') : LOCALE_LABELS[language],
    device: t(wall ? 'device.settings.wallDisplay' : 'settings.device.normal'),
    rooms: formatNumber(rooms, locale),
    devices: formatNumber(devices, locale),
    doorbell: formatNumber(doorbells, locale),
    connections: connectionsSummary(connections, locale, t),
    everyone: t(managed ? 'settings.value.on' : 'settings.value.off'),
    name: appName || 'HAPulse',
  };
}

interface SettingsListProps {
  access: SettingsAccess;
  /** the page shown beside the list (split) */
  selected: SettingsPageId | null;
}

export function SettingsList({ access, selected }: SettingsListProps) {
  const t = useT();
  const navigate = useNavigate();
  const pop = useNavigationType() === 'POP';
  const rooms = useRooms().length;
  const devices = useDevices().summary.devices;
  const values = useRowValues(rooms, devices);
  const [query, setQuery] = useState('');
  /** phone: the field is behind the magnifier until it is asked for (from 900 px it always stands there) */
  const [searching, setSearching] = useState(false);
  const field = useRef<HTMLInputElement>(null);
  const toggle = useRef<HTMLButtonElement>(null);

  // back from a page: where the list was (after ScrollToTop's own effect)
  useEffect(() => {
    const y = takeListScroll();
    if (pop && y !== null) window.scrollTo({ top: y, left: 0, behavior: 'instant' });
    // eslint-disable-next-line react-hooks/exhaustive-deps -- once, when the list appears
  }, []);

  useEffect(() => {
    if (searching) field.current?.focus();
  }, [searching]);

  const pages = settingsPages(access);
  const hits = searchSettings(query, pages, t);
  const endSearch = () => {
    setQuery('');
    if (searching) {
      setSearching(false);
      toggle.current?.focus();
    }
  };
  const onKeyDown = (e: KeyboardEvent) => {
    if (e.key === 'Escape' && (query || searching)) {
      e.preventDefault();
      endSearch();
    } else if (e.key === 'Enter' && hits[0]) {
      e.preventDefault();
      void navigate(settingsPath(hits[0].page), { state: { settingsList: true } });
    }
  };

  const row = (page: SettingsPageId, key: string, label: string, end?: ReactNode, sub?: string) => {
    const Icon = ICONS[page];
    return (
      <SettingsLink key={key} page={page} className="g-set-row" data-page={page} aria-current={selected === page ? 'page' : undefined}>
        <span className="g-set-row__icon" aria-hidden="true"><Icon size={22} strokeWidth={1.75} /></span>
        <span className="g-set-row__label">
          {label}
          {sub && <span className="g-set-row__sub">{sub}</span>}
        </span>
        {end !== undefined && <span className="g-set-row__value">{end}</span>}
        <ChevronRight className="g-set-row__chevron" size={17} strokeWidth={2} aria-hidden="true" />
      </SettingsLink>
    );
  };

  return (
    <>
      <div className="page__header-row">
        <h1 className="page__title">{t('settings.title')}</h1>
        <button
          ref={toggle}
          type="button"
          className="g-hmenu__btn g-set-find"
          aria-label={t('settings.search.label')}
          aria-expanded={searching}
          onClick={() => (searching ? endSearch() : setSearching(true))}
        >
          <span className="g-hmenu__glass" aria-hidden="true"><Search size={20} strokeWidth={2} /></span>
        </button>
        <PageHeaderActions />
      </div>

      <div className="g-set-search" role="search" data-open={searching ? '' : undefined}>
        <Search className="g-set-search__icon" size={18} strokeWidth={2} aria-hidden="true" />
        <input
          ref={field}
          type="search"
          className="g-set-search__field"
          placeholder={t('settings.search.placeholder')}
          aria-label={t('settings.search.label')}
          autoComplete="off"
          enterKeyHint="go"
          value={query}
          onChange={(e) => setQuery(e.target.value)}
          onKeyDown={onKeyDown}
        />
        {(query || searching) && (
          <button type="button" className="g-set-search__clear" aria-label={t('settings.search.clear')} onClick={endSearch}>
            <X size={16} strokeWidth={2.5} aria-hidden="true" />
          </button>
        )}
      </div>

      {query.trim() ? (
        <div role="status" aria-live="polite">
          {hits.length > 0 ? (
            <SettingsGroup>
              {hits.map((h) =>
                row(h.page, `${h.page}-${h.key}`, t(h.key), undefined, h.key === SETTINGS_TITLES[h.page] ? undefined : t(SETTINGS_TITLES[h.page])),
              )}
            </SettingsGroup>
          ) : (
            <p className="g-set-foot">{t('settings.search.none')}</p>
          )}
        </div>
      ) : (
        <>
          <SettingsTafel rooms={rooms} devices={devices} pages={pages} selected={selected} />
          {settingsGroups(access).map((g) => {
            const { titleKey, icon: Icon, footKey } = GROUPS[g.id];
            return (
              <SettingsGroup key={g.id} icon={<Icon size={18} strokeWidth={2} />} title={t(titleKey)} foot={footKey && t(footKey)}>
                {g.pages.map((p) => row(p, p, t(SETTINGS_TITLES[p]), values[p]))}
              </SettingsGroup>
            );
          })}
        </>
      )}
    </>
  );
}
