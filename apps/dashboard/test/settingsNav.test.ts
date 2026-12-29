// [fork] The settings as a list with pages: which rows a user sees, addresses, search, sorting rooms, "N neu".
import { describe, expect, it } from 'vitest';
import de from '../../../packages/core/locales/de.json';
import { orderedIds, withShownOrder } from '../src/components/settings/roomOrder';
import {
  SETTINGS_TITLES, openSettingsPage, searchSettings, settingsGroups, settingsPageOf, settingsPages, settingsPath, settingsSubOf,
} from '../src/components/settings/settingsNav';
import type { SettingsPageId } from '../src/components/settings/settingsNav';
import { newReleases } from '../src/components/settings/version';

const ADMIN = { admin: true, locked: false };
const USER = { admin: false, locked: false };
const MANAGED_USER = { admin: false, locked: true };
const text = (key: string) => (de as Record<string, string>)[key]!;

describe('settings list', () => {
  it('an admin sees three groups in the order of the draft', () => {
    expect(settingsGroups(ADMIN)).toEqual([
      { id: 'you', pages: ['appearance', 'language', 'device'] },
      { id: 'home', pages: ['rooms', 'devices', 'doorbell'] },
      { id: 'admin', pages: ['connections', 'everyone', 'name'] },
    ]);
  });

  it('"Mitteilungen" comes first for everybody, in a home with the service', () => {
    for (const access of [ADMIN, USER, MANAGED_USER]) {
      expect(settingsGroups({ ...access, push: true })[0]!.pages[0]).toBe('notifications');
      expect(settingsPages(access)).not.toContain('notifications');
      expect(openSettingsPage('notifications', access)).toBeNull();
    }
  });

  it('nobody else sees "Verwaltung"; name and colour only without the shared management', () => {
    expect(settingsGroups(USER)).toEqual([
      { id: 'you', pages: ['appearance', 'language', 'device', 'name', 'backup'] },
      { id: 'home', pages: ['rooms'] },
    ]);
    expect(settingsGroups(MANAGED_USER)).toEqual([{ id: 'you', pages: ['appearance', 'language', 'device', 'backup'] }]);
    for (const access of [ADMIN, USER, MANAGED_USER]) {
      const pages = settingsPages(access);
      expect(pages).toEqual(expect.arrayContaining(['account', 'about']));
      expect(new Set(pages).size).toBe(pages.length);
    }
  });

  it('address ↔ page', () => {
    for (const id of Object.keys(SETTINGS_TITLES) as SettingsPageId[]) expect(settingsPageOf(settingsPath(id))).toBe(id);
    for (const path of ['/settings', '/settings/', '/settings/nope', '/settings/toString', '/settingsx/rooms', '/rooms']) {
      expect(settingsPageOf(path), path).toBeNull();
    }
  });

  it('an address opens what somebody may see; an admin finds the backup under "Einstellungen für alle"', () => {
    expect(openSettingsPage('backup', ADMIN)).toBe('everyone');
    expect(openSettingsPage('backup', MANAGED_USER)).toBe('backup');
    expect(openSettingsPage('connections', ADMIN)).toBe('connections');
    expect(openSettingsPage('connections', USER)).toBeNull();
    expect(openSettingsPage(null, ADMIN)).toBeNull();
    expect(settingsPageOf('/settings/connections/music')).toBe('connections');
    expect(['/settings', '/settings/connections', '/settings/connections/music', '/settings/connections/music/x'].map(settingsSubOf))
      .toEqual(['', '', 'music', 'music']);
  });

  it('the search finds titles first, then texts on the pages, without case and accents', () => {
    const find = (q: string, access = ADMIN) => searchSettings(q, settingsPages(access), text);
    expect(find('gong')).toEqual([{ page: 'doorbell', key: 'doorbell.settings.chime' }]);
    expect(find('raume')[0]).toEqual({ page: 'rooms', key: 'nav.rooms' });
    expect(find('  ')).toEqual([]);
    expect(find('xyz')).toEqual([]);
    expect(find('gong', USER)).toEqual([]); // a page somebody cannot open is not found either
    expect(searchSettings('live-anzeigen', settingsPages({ ...USER, push: true }), text)).toEqual([{ page: 'notifications', key: 'notify.live' }]);
  });
});

describe('room order', () => {
  it('stored order first, unknown and double ids dropped, new rooms behind', () => {
    expect(orderedIds(['a', 'b', 'c'], ['c', 'gone', 'a', 'c'])).toEqual(['c', 'a', 'b']);
    expect(orderedIds(['a', 'b'], [])).toEqual(['a', 'b']);
  });

  it('hidden rooms keep their places when the shown ones are sorted', () => {
    expect(withShownOrder(['a', 'hidden', 'b', 'c'], ['c', 'a', 'b'])).toEqual(['c', 'hidden', 'a', 'b']);
  });
});

it('newReleases counts the last seven days, today included', () => {
  const now = new Date(2026, 11, 22, 21, 0);
  const on = (date: string) => ({ date });
  expect(newReleases(now, [on('2026-12-22'), on('2026-12-16'), on('2026-12-15')])).toBe(2);
  expect(newReleases(now, [])).toBe(0);
});
