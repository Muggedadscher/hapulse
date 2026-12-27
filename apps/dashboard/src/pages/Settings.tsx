/**
 * [fork] Settings (Jannick 2026-12-22, draft 2 "Einstellungen"): a short list, every row a page of its own
 * (`/settings/rooms`, …). Phones and narrow windows show one at a time; from 1100 px the list stays on the left and
 * the page stands beside it, as iPadOS does. The tree, who sees what and the search are in
 * components/settings/settingsNav.ts, the parts in components/settings/, looks in styles/glas/settings.css.
 */

import { useEffect, useSyncExternalStore } from 'react';
import type { ComponentType, ReactNode } from 'react';
import { useLocation, useNavigate } from 'react-router';
import { ChevronLeft } from 'lucide-react';
import { useCanEdit, useRooms } from '../ha/hooks';
import { useSettingsLocked } from '../ha/managedHooks';
import { useT } from '../i18n/useT';
import { useUIStore } from '../stores/uiStore';
import { DoorbellSettings } from '../doorbell/DoorbellSettings';
import { PushDevicePage, PUSH_PAGE, pushDeviceOf, usePushDeviceName } from '../push/PushConnection';
import { PUSH_RING, PushRing, PushSettings } from '../push/PushSettings';
import { usePushLoad, usePushStore } from '../push/pushStore';
import { AboutPage } from '../components/settings/AboutPage';
import { AccountPage } from '../components/settings/AccountPage';
import { AppearancePage } from '../components/settings/AppearancePage';
import { BackupPage } from '../components/settings/BackupPage';
import { ConnectionDetail, ConnectionsPage } from '../components/settings/ConnectionsPage';
import { DeviceSettings } from '../components/settings/DeviceSettings';
import { DeviceScopePage, DevicesPage, deviceScopeTitle } from '../components/settings/DevicesPage';
import { EveryonePage } from '../components/settings/EveryonePage';
import { LanguagePage } from '../components/settings/LanguagePage';
import { NamePage } from '../components/settings/NamePage';
import { RoomsPage } from '../components/settings/RoomsPage';
import { SettingsList } from '../components/settings/SettingsList';
import { SettingsSplit, backToSettings } from '../components/settings/SettingsLink';
import { CONNECTION_PARTS, CONNECTION_TITLES } from '../components/settings/connections';
import { useConnectionChecks } from '../components/settings/connectionsStore';
import { deviceScopeOf } from '../components/settings/deviceList';
import { SETTINGS_TITLES, openSettingsPage, settingsPageOf, settingsPath, settingsSubOf } from '../components/settings/settingsNav';
import type { SettingsPageId } from '../components/settings/settingsNav';
import './Page.css';
import './Settings.css';

const PAGES: Record<SettingsPageId, ComponentType> = {
  account: AccountPage,
  notifications: PushSettings,
  appearance: AppearancePage,
  language: LanguagePage,
  device: DeviceSettings,
  rooms: RoomsPage,
  devices: DevicesPage,
  doorbell: DoorbellSettings,
  connections: ConnectionsPage,
  everyone: EveryonePage,
  name: NamePage,
  backup: BackupPage,
  about: AboutPage,
};

const SPLIT = '(min-width: 1100px)';
const subscribeSplit = (onChange: () => void) => {
  const mq = window.matchMedia(SPLIT);
  mq.addEventListener('change', onChange);
  return () => mq.removeEventListener('change', onChange);
};
const isSplit = () => window.matchMedia(SPLIT).matches;

interface SubPage {
  id: string;
  title: string;
  body: ReactNode;
  /** where back leads */
  above: string;
}

/** The page below a page that an address names: one connection, the devices of a room, the doorbell's notifications. */
function useSubPage(page: SettingsPageId | null, id: string): SubPage | null {
  const t = useT();
  const rooms = useRooms();
  const pushDevice = page === 'connections' ? pushDeviceOf(id) : null;
  const pushDeviceName = usePushDeviceName(pushDevice);
  if (page === 'connections') {
    if (pushDevice) return { id, title: pushDeviceName, body: <PushDevicePage id={pushDevice} />, above: PUSH_PAGE };
    const part = CONNECTION_PARTS.find((p) => p === id);
    return part ? { id, title: t(CONNECTION_TITLES[part]), body: <ConnectionDetail part={part} />, above: settingsPath(page) } : null;
  }
  if (page === 'devices') {
    const scope = deviceScopeOf(id, rooms);
    return scope && { id: scope, title: deviceScopeTitle(scope, rooms, t), body: <DeviceScopePage scope={scope} />, above: settingsPath(page) };
  }
  if (page === 'notifications' && id === PUSH_RING) {
    return { id, title: t('notify.ring'), body: <PushRing />, above: settingsPath(page) };
  }
  return null;
}

export function Settings() {
  const t = useT();
  const navigate = useNavigate();
  const { pathname, state } = useLocation();
  const split = useSyncExternalStore(subscribeSplit, isSplit);
  // a home without the notification service does not show its page
  const push = usePushStore((s) => s.phase === 'ready' || s.phase === 'failed');
  const access = { admin: useCanEdit(), locked: useSettingsLocked(), push };
  // Nothing here is edited in the edit mode of the pages: it ends, and its "Fertig" with it.
  const setEditMode = useUIStore((s) => s.setEditMode);
  useEffect(() => setEditMode(false), [setEditMode]);
  // A page this user may not open (yet: whether they are an admin arrives after the connection) shows the list.
  const page = openSettingsPage(settingsPageOf(pathname), access);
  const sub = useSubPage(page, settingsSubOf(pathname));
  // the list's row shows how they are, too
  useConnectionChecks(access.admin && (split || !page || page === 'connections'), page === 'connections');
  usePushLoad(page === 'notifications');
  const title = sub ? sub.title : page ? t(SETTINGS_TITLES[page]) : '';
  const back = () => backToSettings(navigate, state, sub?.above);

  if (split) {
    const shown = page ?? 'appearance';
    const Page = PAGES[shown];
    return (
      <SettingsSplit value={true}>
        <div className="page settings-page g-set-split" data-split="">
          <div className="g-set-split__list">
            <SettingsList access={access} selected={shown} />
          </div>
          <section key={sub?.id ?? shown} className="g-set-split__page" data-settings-page={shown} data-settings-part={sub?.id} aria-labelledby="g-set-title">
            <div className="g-set-split__head">
              {sub && (
                <button type="button" className="g-back g-set-sub__back" aria-label={t('common.back')} onClick={back}>
                  <ChevronLeft size={22} strokeWidth={2} aria-hidden="true" />
                </button>
              )}
              <h2 id="g-set-title" className="g-set-split__title">{sub || page ? title : t(SETTINGS_TITLES[shown])}</h2>
            </div>
            {sub ? sub.body : <Page />}
          </section>
        </div>
      </SettingsSplit>
    );
  }

  if (!page) {
    return (
      <div key="list" className="page settings-page stagger-rise">
        <SettingsList access={access} selected={null} />
      </div>
    );
  }

  const Page = PAGES[page];
  return (
    <div key={sub?.id ?? page} className="page settings-page g-set-sub stagger-rise" data-settings-page={page} data-settings-part={sub?.id}>
      <div className="g-set-sub__bar">
        <button type="button" className="g-back g-set-sub__back" aria-label={t('common.back')} onClick={back}>
          <ChevronLeft size={22} strokeWidth={2} aria-hidden="true" />
        </button>
        <h1 className="g-set-sub__title">{title}</h1>
      </div>
      {sub ? sub.body : <Page />}
    </div>
  );
}
