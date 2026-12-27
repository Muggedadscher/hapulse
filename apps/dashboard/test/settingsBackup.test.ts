// [fork] A backup of the settings: which file is one, what loading it changes, and the way back (as the app's tests).
import { describe, expect, it } from 'vitest';
import {
  applyBackupChange, backupChange, backupDifferences, backupStillUndone, backupUndo, hydrateCustomization, readBackup,
} from '@hapulse/core';
import type { ScopedState } from '@hapulse/core';

const FILE = {
  accentHue: 211, appName: 'Haus', language: 'sv',
  customization: {
    roomOrder: ['kitchen', 'office'], hiddenRooms: ['garage'], hiddenEntities: ['light.x'],
    entityOverrides: { 'light.a': { name: 'A' } }, favorites: ['light.a', 'light.b'],
    scryptedUrl: 'https://other.example', maServerUrl: 'https://other.example', hapulseUrl: 'https://other.example',
    scryptedToken: 'from-file', maToken: 'from-file',
  },
};
const read = (file: unknown) => readBackup(JSON.stringify(file))!;
const state = (custom: object = {}, top: object = {}): ScopedState => ({
  theme: 'ocean', mode: 'auto', accentHue: 210, appName: 'Haus', appIconHidden: false, language: 'de',
  customization: hydrateCustomization({
    roomOrder: ['office', 'kitchen'], hiddenEntities: ['light.y', 'light.z'], favorites: ['light.mine'],
    scryptedUrl: 'https://nvr.example', scryptedToken: 'mine', hapulseUrl: 'https://hapulse.example', nvrCameraRooms: { cam: 'kitchen' },
    ...custom,
  }),
  ...top,
});
const after = (s: ScopedState, c: Parameters<typeof applyBackupChange>[1]) => ({ ...s, ...applyBackupChange(s, c) }) as ScopedState;

describe('which file is a backup', () => {
  it('takes what the settings write', () => {
    expect(read(FILE)).toEqual(FILE);
    expect(read({ theme: 'midnight', customization: FILE.customization })).not.toBeNull();
  });

  it('refuses everything else', () => {
    const c = FILE.customization;
    for (const bad of [
      null, [], 'x', {}, { theme: 'ocean' }, { ...FILE, theme: 'nope' }, { ...FILE, mode: 'dim' }, { ...FILE, accentHue: 'red' },
      { customization: {} }, { customization: { ...c, roomOrder: 'a' } }, { customization: { ...c, hiddenRooms: [1] } },
      { customization: { ...c, hiddenEntities: null } }, { customization: { ...c, entityOverrides: [] } },
      { customization: { ...c, entityOverrides: { a: 1 } } },
    ]) expect(readBackup(JSON.stringify(bad)), JSON.stringify(bad)).toBeNull();
    expect(readBackup('{')).toBeNull();
  });
});

describe('loading', () => {
  it('says what changes and changes exactly that', () => {
    const s = state();
    const change = backupChange(read(FILE), s);
    expect(backupDifferences(change, s)).toEqual([
      { kind: 'rooms', detail: 'changed' },
      { kind: 'hidden', detail: 'changed' }, // two before, two after
      { kind: 'names', detail: 'count', from: 0, to: 1 },
      { kind: 'color', detail: 'hue', from: 210, to: 211 },
      { kind: 'rest', detail: 'changed' }, // the language
      { kind: 'favorites', detail: 'count', from: 1, to: 2 },
    ]);
    const n = after(s, change);
    expect(n).toMatchObject({ theme: 'ocean', mode: 'auto', accentHue: 211, language: 'sv' });
    expect(n.customization).toMatchObject({
      roomOrder: ['kitchen', 'office'], hiddenRooms: ['garage'], hiddenEntities: ['light.x'], favorites: ['light.a', 'light.b'],
      // addresses and tokens stay, and what the file does not know
      scryptedUrl: 'https://nvr.example', scryptedToken: 'mine', hapulseUrl: 'https://hapulse.example', nvrCameraRooms: { cam: 'kitchen' },
    });
    expect(n.customization.maServerUrl).toBe(s.customization.maServerUrl);
  });

  it('its own export changes nothing, whatever the order of the keys', () => {
    const s = state({ entityOverrides: { a: { name: 'A', icon: 'x' } } });
    const { theme, mode, accentHue, appName, appIconHidden, language, customization } = s;
    const { scryptedToken: _a, maToken: _b, ...c } = customization;
    const file = read({ language, customization: { ...c, entityOverrides: { a: { icon: 'x', name: 'A' } } }, appIconHidden, appName, accentHue, mode, theme });
    expect(backupChange(file, s)).toEqual({ top: {}, custom: {}, own: {} });
  });

  it('a file without a colour or a name brings back the standard ones', () => {
    const s = state();
    const change = backupChange(read({ customization: { ...FILE.customization } }), s);
    expect(change.top).toEqual({ accentHue: undefined, appName: undefined });
    expect(backupDifferences(change, s)).toContainEqual({ kind: 'homeName', detail: 'text', from: 'Haus', to: undefined });
  });

  it('taking it back leaves what was changed after it', () => {
    const s = state();
    const change = backupChange(read(FILE), s);
    const back = backupUndo(change, s);
    const loaded = after(s, change);
    expect(after(loaded, backupStillUndone(back, change, loaded))).toEqual(s);
    // somebody hides another room and stars a device meanwhile
    const later = { ...loaded, customization: { ...loaded.customization, hiddenRooms: ['garage', 'office'], favorites: ['light.new'] } };
    const undone = after(later, backupStillUndone(back, change, later));
    expect(undone.customization).toMatchObject({ hiddenRooms: ['garage', 'office'], favorites: ['light.new'], roomOrder: ['office', 'kitchen'] });
    expect(undone).toMatchObject({ accentHue: 210, language: 'de' });
  });
});
