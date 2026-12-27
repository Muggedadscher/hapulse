// [fork] Settings → Verbindungen: what the page says, as the app's ConnectionsTests.swift.
import { describe, expect, it } from 'vitest';
import de from '../../../packages/core/locales/de.json';
import en from '../../../packages/core/locales/en.json';
import {
  CONNECTION_PARTS, connectionNote, connectionWay, connectionsHead, connectionsSummary, missingToken, musicAddressSuggestion,
  shownConnections,
} from '../src/components/settings/connections';
import type { ConnectionState, ConnectionStates } from '../src/components/settings/connections';
import type { TFunction } from '../src/i18n/useT';

const texts = (dict: Record<string, string>, lang: string) =>
  ((key: string, vars: Record<string, string | number> = {}) => {
    const form = 'count' in vars ? `${key}.${new Intl.PluralRules(lang).select(Number(vars.count))}` : key;
    const text = dict[form] ?? dict[key];
    if (text === undefined) throw new Error(`no text for ${key}`);
    return text.replace(/\{\{?(\w+)\}?\}/g, (_, name: string) => String(vars[name]));
  }) as unknown as TFunction;
const t = texts(de as Record<string, string>, 'de');

const ON: ConnectionStates = {
  home: { is: 'on', version: '2026.12.1' },
  cameras: { is: 'on', count: 1 },
  music: { is: 'on', own: false },
  assistant: { is: 'on' },
  push: { is: 'absent' },
};
const MISSING: ConnectionState = { is: 'missing' };
const FAILED: ConnectionState = { is: 'failed' };
const ABSENT: ConnectionState = { is: 'absent' };
const CHECKING: ConnectionState = { is: 'checking' };
const head = (change: Partial<ConnectionStates>, shared = true) => {
  const h = connectionsHead({ ...ON, ...change }, shared, 'de', t);
  return [h.title, h.note];
};

describe('connections', () => {
  it('what the head says', () => {
    expect(head({})).toEqual(['Alles verbunden', 'Für alle im Haus, auf jedem Gerät']);
    expect(head({}, false)).toEqual(['Alles verbunden', 'Auf diesem Gerät']);
    expect(head({ cameras: MISSING })).toEqual(['Kameras fehlen noch', 'Der Rest läuft von selbst.']);
    expect(head({ music: FAILED })).toEqual(['Musik nicht erreichbar', '3 von 4 verbunden']);
    expect(head({ cameras: MISSING, music: FAILED })).toEqual(['Noch nicht alles verbunden', '2 von 4 verbunden']);
    expect(head({ music: CHECKING, cameras: MISSING })[0]).toBe('Verbinde …');
    expect(head({ home: FAILED, music: CHECKING })[0]).toBe('Home Assistant nicht erreichbar');
    // a home without music and assistant misses nothing
    expect(head({ music: ABSENT, assistant: ABSENT })[0]).toBe('Alles verbunden');
  });

  it('the rows and the value in the list', () => {
    expect(CONNECTION_PARTS.map((p) => connectionNote(p, p === 'push' ? { is: 'on', count: 2 } : ON[p], t))).toEqual([
      'Home Assistant 2026.12.1', 'Sentinel · 1 Kamera', 'Automatisch über Home Assistant', 'Automatisch gefunden', '2 Geräte',
    ]);
    expect(connectionNote('cameras', { is: 'on', count: 2 }, t)).toBe('Sentinel · 2 Kameras');
    expect(connectionNote('music', { is: 'on', own: true }, t)).toBe('Eigener Server');
    expect([MISSING, FAILED].map((s) => connectionNote('cameras', s, t))).toEqual(['Nicht eingerichtet', 'Nicht erreichbar']);
    expect(connectionWay('home', ON.home, 'ha.example', t)).toBe('ha.example');
    expect(connectionWay('home', FAILED, 'ha.example', t)).toBe('');
    expect(connectionsSummary(ON, 'de', t)).toBe('Alle aktiv');
    expect(connectionsSummary({ ...ON, cameras: MISSING }, 'de', t)).toBe('3 von 4 verbunden');
    expect(connectionsSummary({ ...ON, cameras: CHECKING }, 'de', t)).toBe('');
    expect(shownConnections({ ...ON, music: ABSENT, cameras: FAILED })).toEqual(['home', 'cameras', 'assistant']);
  });

  it('every state has its texts', () => {
    const english = texts(en as Record<string, string>, 'en');
    for (const part of CONNECTION_PARTS) {
      expect(connectionsHead({ ...ON, [part]: FAILED }, true, 'en', english).title).not.toBe('');
      if (part === 'cameras' || part === 'music') expect(connectionsHead({ ...ON, [part]: MISSING }, true, 'en', english).title).not.toBe('');
    }
  });

  it('a token this device does not have cannot be shared', () => {
    const none = { scryptedUrl: '', scryptedToken: '', maServerUrl: null, maToken: null };
    expect(missingToken(none)).toBeNull();
    expect(missingToken({ ...none, scryptedUrl: 'https://nvr.example' })).toBe('cameras');
    expect(missingToken({ ...none, scryptedUrl: 'https://nvr.example', scryptedToken: 'x', maServerUrl: 'http://192.0.2.9:8095' })).toBe('music');
    expect(missingToken({ ...none, maServerUrl: 'http://192.0.2.9:8095', maToken: 'y' })).toBeNull();
  });

  it('proposes the usual music address only at home', () => {
    expect(musicAddressSuggestion('http://192.168.1.10:8123')).toBe('http://192.168.1.10:8095');
    expect(musicAddressSuggestion('http://homeassistant.local:8123')).toBe('http://homeassistant.local:8095');
    expect(musicAddressSuggestion('https://home.example.com')).toBe('');
    expect(musicAddressSuggestion('not an address')).toBe('');
  });
});
