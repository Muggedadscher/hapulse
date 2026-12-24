// [fork] Fingers, guests and enrolling at the front door (door/doorFingersStore.ts, doorActions.ts): what is sent, what counts as
// done, and that nothing keeps waiting at the sensor. Same rules as the app's `DoorServiceTests.swift`.
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { DEMO_REGISTRIES, doorNothingToCancel, doorRefused, findDoorControllers } from '@hapulse/core';
import type { HAConnection } from '@hapulse/core';
import { doorDemoFingers, withDoorDemoEntities, withDoorDemoRegistries } from '../src/door/doorDemo';
import {
  closeDoorEnroll, deleteDoorGuest, followDoorEnroll, loadDoorFingers, renameDoorFinger, resetDoorFingers, settleDoorEnroll, startDoorEnroll,
  useDoorFingers,
} from '../src/door/doorFingersStore';
import { DoorNotConnected, openDoor } from '../src/door/doorActions';
import { useConnectionStore } from '../src/stores/connectionStore';
import { useEntityStore } from '../src/stores/entityStore';
import { useToastStore } from '../src/stores/toastStore';

const live = vi.hoisted(() => ({ conn: null as unknown }));
vi.mock('../src/stores/connectionStore', async (original) => ({
  ...(await original<typeof import('../src/stores/connectionStore')>()),
  getLiveConnection: () => live.conn,
}));

const STEM = 'garden_gate';
const FINGER = 'Mittelfinger rechts';
/** Home Assistant says no (a word as code) and a line that broke (a number). */
const refusal = () => Object.assign(new Error('Es wird gerade ein Finger angelernt'), { code: 'service_validation_error' });
/** Home Assistant's own words when the controller's link is down: the same code as a refusal, but nobody knows what happened. */
const vague = () => Object.assign(new Error('Failed to execute the action call tuer on Garden gate: Not connected'), { code: 'home_assistant_error' });
/** A reason of the controller as Home Assistant hands it on. */
const reason = (text: string) => Object.assign(new Error(`Failed to execute the action call x on Garden gate: ${text}`), { code: 'home_assistant_error' });
const broken = () => Object.assign(new Error('Connection lost'), { code: 3 });

interface Part { teil: number; teile: number; personen: { name: string; bis: number; finger: { name: string; fach: number; angelernt: number }[] }[] }

const calls: [string, Record<string, unknown>][] = [];
let dropped = 0;
let onAlive: () => boolean = () => false;
let onCall: (name: string) => Promise<void> = async () => {};
let onList: (part: number) => Promise<unknown> = async () => doorDemoFingers();
const named = (name: string) => calls.filter(([n]) => n === name);

const state = () => useDoorFingers.getState();
const step = () => state().enrolling?.state;

/** The controller's list with one more finger for person.alice. */
function listWith(finger: string): unknown {
  const raw = structuredClone(doorDemoFingers()) as Part;
  raw.personen.find((p) => p.name === 'person.alice')!.finger.push({ name: finger, fach: 9, angelernt: 1_798_000_000 });
  return raw;
}

beforeEach(() => {
  vi.useFakeTimers({ now: new Date('2026-12-24T08:00:00Z') });
  vi.spyOn(console, 'warn').mockImplementation(() => {});
  calls.length = 0;
  dropped = 0;
  onAlive = () => false;
  onCall = async () => {};
  onList = async () => doorDemoFingers();
  live.conn = {
    dropIfDead: async () => {
      dropped++;
      return onAlive();
    },
    fetchServiceNames: async () => ['tuer_oeffnen', 'sperre_aufheben', 'finger_liste', 'finger_anlernen'].map((n) => `${STEM}_${n}`),
    callService: (_domain: string, service: string, data: Record<string, unknown> = {}) => {
      const name = service.slice(STEM.length + 1);
      calls.push([name, data]);
      return onCall(name);
    },
    callServiceWithResponse: (_domain: string, service: string, data: { teil: number }) => {
      calls.push([service.slice(STEM.length + 1), data]);
      return onList(data.teil);
    },
  } as unknown as HAConnection;
  useConnectionStore.setState({ demo: false, status: 'connected' });
  useEntityStore.getState().setRegistries(withDoorDemoRegistries(DEMO_REGISTRIES));
  useEntityStore.getState().setEntities(withDoorDemoEntities({}));
  useToastStore.setState({ toasts: [] });
});

afterEach(() => {
  resetDoorFingers();
  useEntityStore.getState().reset();
  vi.restoreAllMocks();
  vi.useRealTimers();
});

describe('the list', () => {
  it('reads every part', async () => {
    onList = async (part) => {
      const raw = structuredClone(doorDemoFingers()) as Part;
      return { ...raw, teil: part, teile: 2, personen: part === 1 ? raw.personen.slice(0, 2) : raw.personen.slice(2) };
    };
    await loadDoorFingers();
    expect(named('finger_liste').map(([, d]) => d['teil'])).toEqual([1, 2]);
    expect(state().list?.persons.map((p) => p.name)).toEqual(['person.alice', 'person.bob', 'Grandma Ruth', 'Painter Weber']);
  });

  it('keeps the one before when the controller does not answer', async () => {
    await loadDoorFingers();
    onList = () => new Promise(() => {});
    const read = loadDoorFingers();
    await vi.advanceTimersByTimeAsync(10_000);
    await read;
    expect(state()).toMatchObject({ listFailed: true });
    expect(state().list?.persons).toHaveLength(4);
    onList = async () => ({ something: 'else' });
    await loadDoorFingers();
    expect(state().listFailed).toBe(true);
  });
});

describe('changes', () => {
  it('sends the stored names and reads the list after it', async () => {
    await renameDoorFinger('person.alice', 'Daumen rechts', 'Daumen');
    expect(calls).toEqual([['finger_umbenennen', { person: 'person.alice', finger: 'Daumen rechts', neu: 'Daumen' }], ['finger_liste', { teil: 1 }]]);
  });

  it('a refused one rejects with its notice', async () => {
    onCall = async () => {
      throw refusal();
    };
    await expect(deleteDoorGuest('Grandma Ruth')).rejects.toThrow();
    expect(useToastStore.getState().toasts).toHaveLength(1);
    expect(named('finger_liste')).toHaveLength(1);
  });
});

describe('without a connection', () => {
  // the connection would keep the call and send it once it is back
  it('nothing is sent: no door opens later', async () => {
    useConnectionStore.setState({ status: 'connecting' });
    const [c] = findDoorControllers(useEntityStore.getState().registries);
    await expect(openDoor(c!, STEM, 'Alice (HAPulse)')).rejects.toBeInstanceOf(DoorNotConnected);
    await expect(openDoor(c!, null, 'Alice (HAPulse)')).rejects.toBeInstanceOf(DoorNotConnected);
    await expect(renameDoorFinger('person.alice', 'Daumen rechts', 'Daumen')).rejects.toBeInstanceOf(DoorNotConnected);
    await startDoorEnroll('person.alice', FINGER, 0);
    expect(calls).toEqual([]);
    expect(step()).toMatchObject({ step: 'failed', reason: 'offline' });
  });
});

describe('what an error says', () => {
  it('only the controller\'s reason or a call turned away counts as refused', () => {
    expect(doorRefused(reason('Alle Fächer belegt, bitte zuerst einen Finger löschen'))).toBe(true);
    expect(doorRefused(reason('Diesen Finger gibt es bei dieser Person schon'))).toBe(true);
    expect(doorRefused(Object.assign(new Error('Action not found'), { code: 'not_found' }))).toBe(true);
    expect(doorRefused(vague())).toBe(false);
    expect(doorRefused(broken())).toBe(false);
    expect(doorRefused(undefined)).toBe(false);
  });
  it('nothing to call off is the controller\'s word alone', () => {
    expect(doorNothingToCancel(reason('Es wird gerade kein Finger angelernt'))).toBe(true);
    expect(doorNothingToCancel(reason('Es wird gerade ein Finger angelernt'))).toBe(false);
    expect(doorNothingToCancel(vague())).toBe(false);
  });
});

describe('opening', () => {
  const door = () => findDoorControllers(useEntityStore.getState().registries)[0]!;
  const lockIs = (state: string) => {
    const { entities, setEntities } = useEntityStore.getState();
    setEntities({ ...entities, [door().lock]: { ...entities[door().lock]!, state } });
  };

  it('only a locked door gets the call', async () => {
    lockIs('unlocked');
    await openDoor(door(), STEM, 'Alice (HAPulse)');
    expect(calls).toEqual([]);
    for (const state of ['unavailable', 'unknown']) {
      lockIs(state);
      await expect(openDoor(door(), STEM, 'Alice (HAPulse)')).rejects.toBeInstanceOf(DoorNotConnected);
    }
    expect(calls).toEqual([]);
    lockIs('locked');
    await openDoor(door(), STEM, 'Alice (HAPulse)');
    expect(calls).toEqual([['tuer_oeffnen', { quelle: 'Alice (HAPulse)' }]]);
  });

  it('a dead line is dropped after 10 s, so the door does not open later', async () => {
    let fail: (e: unknown) => void = () => {};
    onCall = () => new Promise((_, reject) => {
      fail = reject;
    });
    onAlive = () => {
      fail(broken());
      return true;
    };
    const opened = openDoor(door(), STEM, 'Alice (HAPulse)').then(() => 'open', () => 'failed');
    await vi.advanceTimersByTimeAsync(9_900);
    expect(dropped).toBe(0);
    await vi.advanceTimersByTimeAsync(200);
    expect(await opened).toBe('failed');
    expect(dropped).toBe(1);
    expect(useToastStore.getState().toasts).toHaveLength(1);
  });

  it('a slow answer on a line that lives: an error with its notice, the line stays', async () => {
    onCall = () => new Promise(() => {});
    const opened = openDoor(door(), STEM, 'Alice (HAPulse)').then(() => 'open', () => 'failed');
    await vi.advanceTimersByTimeAsync(10_100);
    expect(await opened).toBe('failed');
    expect(useToastStore.getState().toasts).toHaveLength(1);
  });
});

describe('enrolling', () => {
  const run = () => startDoorEnroll('person.alice', FINGER, 0);

  it('follows the sensor to the end', async () => {
    await startDoorEnroll('Uncle Tom', FINGER, 1_799_000_000);
    expect(named('finger_anlernen')).toEqual([['finger_anlernen', { person: 'Uncle Tom', finger: FINGER, bis: 1_799_000_000 }]]);
    // the result of the one before still stands
    followDoorEnroll('fertig', 100);
    expect(step()).toEqual({ step: 'start', progress: 0 });
    followDoorEnroll('auflegen', 0);
    followDoorEnroll('abheben', 50);
    expect(step()).toEqual({ step: 'lift', progress: 0.5 });
    followDoorEnroll('fertig', 100);
    expect(step()).toEqual({ step: 'done', progress: 1 });
    await closeDoorEnroll();
    expect(state().enrolling).toBeNull();
    // it was over: nothing to call off
    expect(named('anlernen_abbrechen')).toEqual([]);
  });

  it('a refused start fails at once, with nothing left at the sensor', async () => {
    onCall = async () => {
      throw refusal();
    };
    await run();
    expect(step()).toMatchObject({ step: 'failed', reason: 'failed' });
    await closeDoorEnroll();
    expect(named('anlernen_abbrechen')).toEqual([]);
  });

  it('an error that says nothing about the sensor leaves the start open, and closing calls it off', async () => {
    onCall = async () => {
      throw vague();
    };
    await run();
    expect(step()?.step).toBe('start');
    // the sensor took it all the same
    followDoorEnroll('auflegen', 0);
    expect(step()?.step).toBe('touch');
    onCall = async () => {};
    await closeDoorEnroll();
    expect(named('anlernen_abbrechen')).toHaveLength(1);
  });

  it('a start that never came through fails after 5 s, and closing still calls it off', async () => {
    onCall = async () => {
      throw vague();
    };
    await run();
    await settleDoorEnroll();
    expect(step()?.step).toBe('start');
    await vi.advanceTimersByTimeAsync(6_000);
    await settleDoorEnroll();
    expect(step()).toMatchObject({ step: 'failed', reason: 'failed' });
    onCall = async () => {};
    await closeDoorEnroll();
    expect(named('anlernen_abbrechen')).toHaveLength(1);
  });

  it('the end of another device\'s finger is not taken for this one', async () => {
    onCall = async () => {
      throw broken();
    };
    await run();
    followDoorEnroll('auflegen', 0);
    followDoorEnroll('fertig', 100);
    expect(step()?.step).toBe('touch');
    await settleDoorEnroll();
    expect(step()).toMatchObject({ step: 'failed' });
  });

  it('calling off goes on while Home Assistant cannot reach the controller, and ends when none runs', async () => {
    await run();
    followDoorEnroll('auflegen', 0);
    let tries = 0;
    onCall = async (name) => {
      if (name !== 'anlernen_abbrechen') return;
      throw ++tries < 3 ? vague() : reason('Es wird gerade kein Finger angelernt');
    };
    const closed = closeDoorEnroll();
    await vi.advanceTimersByTimeAsync(5_000);
    await closed;
    expect(tries).toBe(3);
  });

  it('closing the window calls it off at the sensor, again until the controller answers', async () => {
    await run();
    followDoorEnroll('auflegen', 0);
    let tries = 0;
    onCall = async (name) => {
      if (name === 'anlernen_abbrechen' && ++tries < 3) throw broken();
    };
    const closed = closeDoorEnroll();
    expect(state().enrolling).toBeNull();
    await vi.advanceTimersByTimeAsync(3_000);
    await closed;
    expect(tries).toBe(3);
  });

  it('a new one first calls off the one left behind', async () => {
    await run();
    followDoorEnroll('auflegen', 0);
    calls.length = 0;
    await startDoorEnroll('person.bob', FINGER, 0);
    expect(calls.map(([n]) => n)).toEqual(['anlernen_abbrechen', 'finger_anlernen']);
  });

  it('an end nobody saw: the list tells that the finger is stored', async () => {
    await run();
    followDoorEnroll('auflegen', 0);
    followDoorEnroll('bereit', 0);
    expect(step()?.step).toBe('touch');
    onList = async () => listWith(FINGER);
    await settleDoorEnroll();
    expect(step()).toEqual({ step: 'done', progress: 1 });
  });

  it('an end nobody saw: not in the list = failed; without an answer = offline after 10 s', async () => {
    await run();
    followDoorEnroll('auflegen', 0);
    followDoorEnroll('bereit', 0);
    await settleDoorEnroll();
    expect(step()).toMatchObject({ step: 'failed', reason: 'failed' });

    await run();
    followDoorEnroll('auflegen', 0);
    followDoorEnroll('bereit', 0);
    onList = async () => {
      throw broken();
    };
    await settleDoorEnroll();
    expect(step()?.step).toBe('touch');
    await vi.advanceTimersByTimeAsync(11_000);
    await settleDoorEnroll();
    expect(step()).toMatchObject({ step: 'failed', reason: 'offline' });
  });

  it('still running after a doubt: the doubt is gone', async () => {
    await run();
    await vi.advanceTimersByTimeAsync(6_000);
    onList = async () => {
      // its first step comes in while the list is read
      followDoorEnroll('auflegen', 0);
      return doorDemoFingers();
    };
    await settleDoorEnroll();
    expect(step()?.step).toBe('touch');
    expect(state().enrolling?.unsure).toBeNull();
  });

  it('a start whose answer got lost goes on when the sensor waits', async () => {
    onCall = async () => {
      throw broken();
    };
    await run();
    expect(step()?.step).toBe('start');
    followDoorEnroll('auflegen', 0);
    expect(step()?.step).toBe('touch');
  });

  it('is over after the controller\'s own limit', async () => {
    await run();
    followDoorEnroll('auflegen', 0);
    await vi.advanceTimersByTimeAsync(66_000);
    await settleDoorEnroll();
    expect(step()).toMatchObject({ step: 'failed', reason: 'timeout' });
  });

  it('a window closed before the start was sent sends no start', async () => {
    const started = run();
    await closeDoorEnroll();
    await started;
    const sent = calls.map(([n]) => n).filter((n) => n !== 'finger_liste');
    // whatever reached the controller, the last word calls it off
    expect(sent.lastIndexOf('anlernen_abbrechen')).toBeGreaterThan(sent.lastIndexOf('finger_anlernen'));
  });
});
