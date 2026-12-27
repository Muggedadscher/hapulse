/**
 * [fork] Settings → Verbindungen: what HAPulse is connected to (the home, the cameras, the music, the assistant, the
 * notifications), how
 * each is, and what the page says about all of them. Pure, as the app's `Connections.swift` (test/connections.test.ts).
 */

import { formatNumber } from '@hapulse/core';
import type { TFunction, TKey } from '../../i18n/useT';

export const CONNECTION_PARTS = ['home', 'cameras', 'music', 'assistant', 'push'] as const;
export type ConnectionPart = (typeof CONNECTION_PARTS)[number];

export type ConnectionState =
  | { is: 'checking' }
  /** `version` Home Assistant's or Music Assistant's, `count` of the cameras or of the devices with the app, `own`: a server of one's own */
  | { is: 'on'; version?: string; count?: number; own?: boolean }
  /** nobody has set it up */
  | { is: 'missing' }
  /** set up, but it does not answer */
  | { is: 'failed' }
  /** this home does not have it: not shown */
  | { is: 'absent' };

export type ConnectionStates = Record<ConnectionPart, ConnectionState>;

export const CONNECTION_TITLES: Record<ConnectionPart, TKey> = {
  home: 'settings.group.home',
  cameras: 'cameraSource.room.title',
  music: 'nav.music',
  assistant: 'nav.assistant',
  push: 'notify.title',
};

export const shownConnections = (states: ConnectionStates): ConnectionPart[] => CONNECTION_PARTS.filter((p) => states[p].is !== 'absent');

const cameraCount = (count: number, t: TFunction): string => t('glas.nvr.setup.cameras', { count });

/** The row's second line. */
export function connectionNote(part: ConnectionPart, state: ConnectionState, t: TFunction): string {
  switch (state.is) {
    case 'checking':
      return t('connections.checking');
    case 'missing':
      return t('connections.notSetUp');
    case 'failed':
      return t('connections.unreachable');
    case 'absent':
      return '';
    case 'on':
      if (part === 'home') return state.version ? `Home Assistant ${state.version}` : 'Home Assistant';
      if (part === 'cameras') return `Sentinel · ${cameraCount(state.count ?? 0, t)}`;
      if (part === 'music') return t(state.own ? 'connections.ownServer' : 'connections.throughHome');
      if (part === 'push') return t('notify.devices.count', { count: state.count ?? 0 });
      return t('connections.found');
  }
}

/** What stands under "Verbunden" on a connection's own page. */
export function connectionWay(part: ConnectionPart, state: ConnectionState, address: string, t: TFunction): string {
  if (state.is !== 'on') return '';
  if (part === 'home') return address;
  if (part === 'cameras') return cameraCount(state.count ?? 0, t);
  if (part === 'music') return t(state.own ? 'connections.ownServer' : 'connections.viaHome');
  return t('connections.found');
}

const countText = (on: number, total: number, locale: string, t: TFunction): string =>
  t('connections.count', { on: formatNumber(on, locale), total: formatNumber(total, locale) });

/** The head: one line and one below it. `shared`: everybody uses what is set up here. */
export function connectionsHead(states: ConnectionStates, shared: boolean, locale: string, t: TFunction): { title: string; note: string } {
  const shown = shownConnections(states);
  // through the home comes nearly everything else
  if (states.home.is === 'failed') return { title: t('connections.failed.home'), note: t('settings.status.reconnecting') };
  if (shown.some((p) => states[p].is === 'checking')) return { title: t('connections.checking'), note: '' };
  const open = shown.filter((p) => states[p].is !== 'on');
  const first = open[0];
  if (!first) return { title: t('connections.allOn'), note: t(shared ? 'connections.everybody' : 'connections.thisDevice') };
  const count = countText(shown.length - open.length, shown.length, locale, t);
  if (open.length > 1) return { title: t('connections.several'), note: count };
  return states[first].is === 'missing'
    ? { title: t(`connections.missing.${first}` as TKey), note: t('connections.rest') }
    : { title: t(`connections.failed.${first}` as TKey), note: count };
}

/** The value of the row in the settings; '' while it is not known yet. */
export function connectionsSummary(states: ConnectionStates, locale: string, t: TFunction): string {
  const shown = shownConnections(states);
  if (shown.length === 0 || shown.some((p) => states[p].is === 'checking')) return '';
  const on = shown.filter((p) => states[p].is === 'on').length;
  return on === shown.length ? t('connections.allActive') : countText(on, shown.length, locale, t);
}

interface SharedServers {
  scryptedUrl: string;
  /** the token in use here, also one that came with the address */
  scryptedToken: string;
  maServerUrl: string | null;
  maToken: string | null;
}

/**
 * The server whose token this device does not have. Sharing without it would take it from the admins who have it: their
 * browsers let go of their own once the shared ones rule.
 */
export function missingToken(c: SharedServers): 'cameras' | 'music' | null {
  if (c.scryptedUrl && !c.scryptedToken) return 'cameras';
  if (c.maServerUrl && !c.maToken) return 'music';
  return null;
}

/** Music Assistant mostly runs beside Home Assistant: its usual port at the same address, only at home. */
export function musicAddressSuggestion(homeAssistant: string): string {
  let host: string;
  try {
    host = new URL(homeAssistant).hostname.toLowerCase();
  } catch {
    return '';
  }
  const local = /^(10\.\d+|192\.168|172\.(1[6-9]|2\d|3[01]))\.\d+\.\d+$/.test(host) || host.endsWith('.local');
  return local ? `http://${host}:8095` : '';
}
