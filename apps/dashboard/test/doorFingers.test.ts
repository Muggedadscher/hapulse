// [fork] Front-door controller: door contact, fingerprints and guests (core doorController.ts, doorFingers.ts).
import { describe, expect, it } from 'vitest';
import {
  buildDoorActivity, doorActivityMatches, doorBuzzLeft, doorBuzzTime, doorContactOf, doorContactState, doorEndOfDay, doorEnrollLeft, doorEnrollNext,
  doorFingerKey, doorFingerStored, doorGuests, doorGuestUntil, doorLeftOpen, doorNameProblem, doorResidents, doorView, isDoorContact,
  mergeDoorFingerParts, parseDoorFingerPart, tidyDoorName,
} from '@hapulse/core';
import type { DoorEnroll, HassEntity } from '@hapulse/core';

const ent = (entity_id: string, state: string, attributes: Record<string, unknown> = {}, last_changed = '2026-12-22T10:00:00Z'): HassEntity =>
  ({ entity_id, state, attributes, last_changed, last_updated: last_changed, context: { id: '', parent_id: null, user_id: null } });

describe('door contact', () => {
  const lock = (s: string) => ent('lock.x', s);
  const contact = (s: string) => ent('binary_sensor.c', s, { device_class: 'door' });
  it('reads open, closed, offline', () => {
    expect(['on', 'off', 'unavailable', 'unknown'].map((s) => doorContactState(contact(s)))).toEqual(['open', 'closed', 'offline', 'offline']);
    expect(doorContactState(undefined)).toBeNull();
  });
  it('the buzzer waits up to 10 s for a closed door, else 4 s', () => {
    expect(doorBuzzTime(contact('off'))).toBe(10);
    expect([doorBuzzTime(undefined), doorBuzzTime(contact('unavailable')), doorBuzzTime(contact('on'))]).toEqual([4, 4, 4]);
    const at = Date.parse('2026-12-22T10:00:00Z');
    expect(doorBuzzLeft(lock('unlocked'), at + 3_000, 10)).toBe(7);
    expect(doorBuzzLeft(lock('unlocked'), at - 5_000, 10)).toBe(10);
  });
  it('an open door shows before the bolt, not before the buzzer or a lost connection', () => {
    expect(doorView(lock('locked'), contact('on'))).toBe('open');
    expect(doorView(lock('unlocked'), contact('on'))).toBe('buzzing');
    expect(doorView(lock('unavailable'), contact('on'))).toBe('offline');
    expect(doorView(lock('locked'), contact('unavailable'))).toBe('locked');
    expect(doorView(lock('locked'), undefined)).toBe('locked');
  });
  it('is chosen by an admin per controller, among door sensors', () => {
    expect(doorContactOf({ deviceId: 'd' }, { d: 'binary_sensor.c' })).toBe('binary_sensor.c');
    expect(doorContactOf({ deviceId: 'd' }, { d: null })).toBeNull();
    expect(doorContactOf({ deviceId: 'd' }, { d: 'lock.c' })).toBeNull();
    expect(doorContactOf({ deviceId: 'd' }, undefined)).toBeNull();
    expect(isDoorContact(contact('on'))).toBe(true);
    expect(isDoorContact(ent('binary_sensor.w', 'on', { device_class: 'window' }))).toBe(false);
  });
  it('a door left open is one row when it closes; walking through is none', () => {
    const rows = [
      { when: 0, state: 'off' }, { when: 100, state: 'on' }, { when: 110, state: 'off' },
      { when: 1000, state: 'on' }, { when: 1100, state: 'unavailable' }, { when: 1110, state: 'on' }, { when: 1360, state: 'off' },
      { when: 5000, state: 'on' },
    ];
    const open = [{ at: 1_360_000, kind: 'door-open', from: 1_000_000, seconds: 360 }];
    expect(doorLeftOpen(rows)).toEqual(open);
    const { items } = buildDoorActivity({ lockRows: [], rings: [], contactRows: rows });
    expect(items).toEqual(open);
    expect(doorActivityMatches(items[0]!, 'opened')).toBe(false);
  });
});

describe('finger names', () => {
  it('stores German labels and finds them again', () => {
    expect(doorFingerStored('little', 'left')).toBe('Kleiner Finger links');
    expect(doorFingerKey('zeigefinger RECHTS')).toBe('index_right');
    expect(doorFingerKey('Finger 1')).toBeNull();
  });
  it('checks a new name like the firmware', () => {
    expect(tidyDoorName('  Oma   Ruth ')).toBe('Oma Ruth');
    expect(doorNameProblem('  ', [], true)).toBe('empty');
    expect(doorNameProblem('ü'.repeat(16), [], true)).toBeNull();
    expect(doorNameProblem('ü'.repeat(17), [], true)).toBe('long');
    expect(doorNameProblem('oma ruth', ['Oma Ruth'], true)).toBe('taken');
    expect(doorNameProblem('ÖMA', ['öma'], true)).toBeNull(); // the firmware ignores the case of A–Z only
    expect(doorNameProblem('person.alex', [], true)).toBe('reserved');
    expect(doorNameProblem('person.alex', [], false)).toBeNull();
  });
});

const part = (teil: number, personen: unknown[], extra: Record<string, unknown> = {}) => parseDoorFingerPart({ faecher: 200, frei: 193, finger_gesamt: 7, teil, teile: 2, personen, ohne_name: [], ...extra })!;
const finger = (name: string, fach: number) => ({ name, fach, abdruck: true, angelernt: 1_797_934_306 });
const NOW = Date.parse('2026-12-22T10:00:00Z');

describe('finger list', () => {
  const list = mergeDoorFingerParts([
    part(1, [{ name: 'person.georg', bis: 0, finger: [finger('Daumen rechts', 0)] }, { name: 'Oma Ruth', bis: NOW / 1000 + 86_400, finger: [finger('Finger 1', 3)] }]),
    part(2, [{ name: 'Oma Ruth', bis: NOW / 1000 + 86_400, finger: [finger('Finger 2', 4)] }, { name: 'Maler', bis: NOW / 1000 - 5, finger: [] }, { name: 'person.weg', bis: 0, finger: [finger('Finger 1', 9)] }], { ohne_name: [12] }),
  ]);
  it('reads and merges the parts', () => {
    expect(list.used).toBe(7);
    expect(list.unnamed).toEqual([12]);
    expect(list.persons.find((p) => p.name === 'Oma Ruth')!.fingers.map((f) => f.slot)).toEqual([3, 4]);
    expect(list.persons[0]!.fingers[0]).toEqual({ name: 'Daumen rechts', slot: 0, enrolledAt: 1_797_934_306_000, print: true });
    expect(parseDoorFingerPart({ fehler: 'x' })).toBeNull();
    expect(parseDoorFingerPart(null)).toBeNull();
  });
  it('guests: expired last', () => {
    expect(doorGuests(list, NOW).map((g) => [g.name, g.expired])).toEqual([['Oma Ruth', false], ['Maler', true]]);
    expect(doorGuests(null, NOW)).toEqual([]);
  });

  const persons = [
    ent('person.alex', 'home', { friendly_name: 'Alex', user_id: 'u_alex' }),
    ent('person.georg', 'home', { friendly_name: 'Georg', user_id: 'u_georg' }),
    ent('person.vivien', 'home', { friendly_name: 'Vivien' }),
    ent('person.auto', 'home', { friendly_name: 'Audi' }),
  ];
  const hidden = new Set(['person.auto']);
  const edit = (user: { id: string; is_admin: boolean } | null) => doorResidents(list, persons, hidden, user).map((r) => `${r.name}${r.me ? '*' : ''}${r.canEdit ? '+' : ''}`);
  it('residents: own fingers and those without an account; admins and the wall tablet all', () => {
    expect(edit({ id: 'u_georg', is_admin: false })).toEqual(['Georg*+', 'Alex', 'person.weg', 'Vivien+']);
    expect(edit({ id: 'u_georg', is_admin: true })).toEqual(['Georg*+', 'Alex+', 'person.weg+', 'Vivien+']);
    expect(edit({ id: 'u_tablet', is_admin: false })).toEqual(['Alex+', 'Georg+', 'person.weg+', 'Vivien+']);
    expect(edit(null)).toEqual(['Alex', 'Georg', 'person.weg', 'Vivien']);
  });
});

describe('guest terms', () => {
  it('ends with the last second of the day', () => {
    const now = new Date(2026, 11, 22, 18, 30).getTime();
    expect(doorGuestUntil('never', now, now)).toBe(0);
    expect(new Date(doorGuestUntil('tonight', now, 0) * 1000).toString()).toBe(new Date(2026, 11, 22, 23, 59, 59).toString());
    expect(new Date(doorGuestUntil('week', now, 0) * 1000).toString()).toBe(new Date(2026, 11, 29, 23, 59, 59).toString());
    expect(new Date(doorGuestUntil('date', now, new Date(2027, 0, 6, 4).getTime()) * 1000).toString()).toBe(new Date(2027, 0, 6, 23, 59, 59).toString());
    // across the end of summer time
    expect(new Date(doorEndOfDay(new Date(2026, 9, 24, 12).getTime(), 7)).toString()).toBe(new Date(2026, 9, 31, 23, 59, 59).toString());
  });
});

describe('enrolling', () => {
  const run = (states: [string | undefined, number | null][]): DoorEnroll =>
    states.reduce<DoorEnroll>((e, [s, p]) => doorEnrollNext(e, s, p), { step: 'start', progress: 0 });
  it('ignores the result of the enrolment before', () => {
    expect(run([['fertig', 100]])).toEqual({ step: 'start', progress: 0 });
    expect(run([['zeit_abgelaufen', 50], ['auflegen', 50]])).toEqual({ step: 'touch', progress: 0 });
  });
  it('fills the circle and ends', () => {
    expect(run([['auflegen', 0], ['abheben', 50]])).toEqual({ step: 'lift', progress: 0.5 });
    expect(run([['auflegen', 0], ['abheben', 50], ['nochmal_auflegen', 50], ['abheben', 100], ['fertig', 100], ['bereit', 0]])).toEqual({ step: 'done', progress: 1 });
  });
  it('says why it failed', () => {
    const why = (s: string | undefined) => run([['auflegen', 0], [s, 0], ['bereit', 0]]).reason;
    expect(['passt_nicht', 'lesefehler', 'abgebrochen', 'zeit_abgelaufen', 'fehlgeschlagen', 'unavailable', undefined, 'bereit'].map(why))
      .toEqual(['mismatch', 'unclear', 'cancelled', 'timeout', 'failed', 'offline', 'offline', 'failed']);
  });
  it('counts 60 s down', () => {
    expect([doorEnrollLeft(0, 19_000), doorEnrollLeft(0, 90_000), doorEnrollLeft(5_000, 0)]).toEqual([41, 0, 60]);
  });
});
