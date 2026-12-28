/**
 * [fork] The tree of the settings (Jannick, 2026-12-22, draft 2 "Einstellungen"): a short list in groups, every row a
 * page of its own. Pure — which rows a user sees, which page an address means and what the search finds
 * (test/settingsNav.test.ts). The pages themselves are in pages/Settings.tsx.
 *
 * Admins see everything; their backup is part of "Einstellungen für alle". Somebody else sees no "Verwaltung"; what they
 * could always change without it keeps its place under "Für dich": the backup of their own settings and, without the
 * shared management, name and colour.
 */

import type { TKey } from '../../i18n/useT';

export const SETTINGS_PATH = '/settings';

export type SettingsPageId =
  | 'account' | 'notifications' | 'appearance' | 'language' | 'device'
  | 'rooms' | 'devices' | 'doorbell'
  | 'connections' | 'everyone' | 'name' | 'backup'
  | 'about';

export const SETTINGS_TITLES: Record<SettingsPageId, TKey> = {
  account: 'settings.page.account',
  notifications: 'notify.title',
  appearance: 'settings.appearance.mode.label',
  language: 'settings.language.label',
  device: 'device.settings.section',
  rooms: 'nav.rooms',
  devices: 'nav.devices',
  doorbell: 'doorbell.settings.section',
  connections: 'settings.page.connections',
  everyone: 'globalSettings.admin.label',
  name: 'manage.name.title',
  backup: 'settings.page.backup',
  about: 'settings.page.about',
};

export const settingsPath = (id: SettingsPageId): string => `${SETTINGS_PATH}/${id}`;

/** The page an address names ("/settings/rooms"), null for the list itself and anything unknown. */
export function settingsPageOf(pathname: string): SettingsPageId | null {
  const id = pathname.startsWith(`${SETTINGS_PATH}/`) ? pathname.slice(SETTINGS_PATH.length + 1).split('/')[0]! : '';
  return Object.hasOwn(SETTINGS_TITLES, id) ? (id as SettingsPageId) : null;
}

/** What an address names below a page ("/settings/connections/music" → "music"), '' for the page itself. */
export const settingsSubOf = (pathname: string): string => pathname.slice(SETTINGS_PATH.length + 1).split('/')[1] ?? '';

/** The page somebody gets for the one they asked for: an admin's backup is part of "Einstellungen für alle". */
export function openSettingsPage(asked: SettingsPageId | null, access: SettingsAccess): SettingsPageId | null {
  const page = asked === 'backup' && access.admin ? 'everyone' : asked;
  return page && settingsPages(access).includes(page) ? page : null;
}

export interface SettingsAccess {
  /** Home Assistant admin (`useCanEdit`) */
  admin: boolean;
  /** shared settings are read-only here: managed and no admin (`useSettingsLocked`) */
  locked: boolean;
  /** this home has the notification service (`usePushStore`) */
  push?: boolean;
}

export type SettingsGroupId = 'you' | 'home' | 'admin';

export interface SettingsGroupDef {
  id: SettingsGroupId;
  pages: SettingsPageId[];
}

export function settingsGroups({ admin, locked, push }: SettingsAccess): SettingsGroupDef[] {
  const you: SettingsPageId[] = [...(push ? (['notifications'] as const) : []), 'appearance', 'language', 'device'];
  if (!admin) you.push(...(locked ? [] : (['name'] as const)), 'backup');
  const home: SettingsPageId[] = admin ? ['rooms', 'devices', 'doorbell'] : locked ? [] : ['rooms'];
  const groups: SettingsGroupDef[] = [
    { id: 'you', pages: you },
    { id: 'home', pages: home },
    { id: 'admin', pages: admin ? ['connections', 'everyone', 'name'] : [] },
  ];
  return groups.filter((g) => g.pages.length > 0);
}

/** Every page the user may open: the rows plus the two the head card leads to. */
export function settingsPages(access: SettingsAccess): SettingsPageId[] {
  return ['account', ...settingsGroups(access).flatMap((g) => g.pages), 'about'];
}

/** What the search knows: the texts that stand on a page. */
const SEARCH: Record<SettingsPageId, readonly TKey[]> = {
  account: ['settings.connection.row.status', 'settings.account.address', 'settings.account.signIn', 'twoFactor.row', 'settings.connection.signOut'],
  notifications: [
    'notify.ring', 'notify.rain', 'notify.waste', 'notify.person', 'notify.live', 'notify.faults', 'notify.danger', 'notify.ring.sound',
  ],
  appearance: [
    'settings.look.title', 'settings.appearance.mode.light', 'settings.appearance.mode.dark', 'glas.strength.label',
    'glas.reduceTransparency.label',
  ],
  language: [],
  device: ['device.settings.wallDisplay'],
  rooms: ['settings.roomsPage.hidden'],
  devices: ['manage.device.title', 'manage.devices.favorites', 'settings.roomsPage.hidden', 'manage.devices.noRoom'],
  doorbell: [
    'doorbell.settings.chime', 'doorbell.settings.lock', 'doorbell.settings.walls', 'doorbell.settings.phones',
    'doorbell.settings.speakers', 'doorbell.settings.test',
  ],
  connections: ['cameraSource.room.title', 'nav.music', 'nav.assistant', 'connections.share', 'notify.devices'],
  everyone: ['manage.all.defaults', 'manage.backup.save', 'manage.backup.load'],
  name: ['settings.appearance.appName.label', 'settings.appearance.accent.label', 'settings.appearance.appIcon.label'],
  backup: ['manage.backup.save', 'manage.backup.load'],
  about: ['settings.tafel.version', 'settings.about.whatsNew', 'settings.about.source'],
};

export interface SettingsHit {
  page: SettingsPageId;
  /** the text that was found; the page's own title when that matched */
  key: TKey;
}

/** Case and accents do not count ("turkis" finds "Türkis"). */
export const plain = (s: string): string => s.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase();

/** The hits of a search, page titles first, then the texts on the pages, both in the order of the list. */
export function searchSettings(query: string, pages: readonly SettingsPageId[], text: (key: TKey) => string): SettingsHit[] {
  const words = plain(query).split(/\s+/).filter(Boolean);
  if (words.length === 0) return [];
  const matches = (key: TKey) => {
    const hay = plain(text(key));
    return words.every((w) => hay.includes(w));
  };
  const titles = pages.filter((p) => matches(SETTINGS_TITLES[p])).map((page) => ({ page, key: SETTINGS_TITLES[page] }));
  const inside = pages.flatMap((page) =>
    SEARCH[page].filter((key) => text(key) !== text(SETTINGS_TITLES[page]) && matches(key)).map((key) => ({ page, key })),
  );
  return [...titles, ...inside];
}
