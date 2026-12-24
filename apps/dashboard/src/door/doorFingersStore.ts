/**
 * [fork] The fingers and guests the front-door controller has stored, and an enrolment under way (the app's
 * `DoorService.swift`, same rules). One store, so the page's cards, its windows and the overview's hint say the same.
 * `DoorWatcher` keeps it going on every page.
 */

import { create } from 'zustand';
import { DOOR_ENROLL_S, doorEnrollNext, doorNothingToCancel, doorRefused, findDoorControllers, sameDoorName } from '@hapulse/core';
import type { DoorController, DoorEnroll, DoorEnrollReason, DoorFingerList } from '@hapulse/core';
import { useEntityStore } from '../stores/entityStore';
import { cancelDoorEnroll, doorFingerAction, DoorNotConnected, readDoorFingers } from './doorActions';

export interface DoorEnrolling {
  /** as the controller stores them */
  person: string;
  finger: string;
  /** Unix seconds, 0 = no end */
  until: number;
  since: number;
  state: DoorEnroll;
  /** The controller itself said that it is over, or never began: nothing is left to call off there. */
  over: boolean;
  /** It has ended, how was not seen: what it counts as when the controller's list lacks the finger. */
  unsure: DoorEnrollReason | null;
  unsureSince: number;
  /** The answer to the start: still waiting, taken by the controller, or nobody knows (the sensor may wait all the same). */
  answer: 'open' | 'taken' | 'lost';
  run: number;
}

interface DoorFingersState {
  /** null until the controller has answered */
  list: DoorFingerList | null;
  /** The controller did not answer the last time; the list before it stays. */
  listFailed: boolean;
  enrolling: DoorEnrolling | null;
}

const EMPTY: DoorFingersState = { list: null, listFailed: false, enrolling: null };

export const useDoorFingers = create<DoorFingersState>(() => EMPTY);

const get = useDoorFingers.getState;
const set = useDoorFingers.setState;

let listRun = 0;
let enrollRun = 0;
/** An enrolment nobody follows any more that may still wait for a finger at the sensor (its start). */
let loose: number | null = null;
/** its own limit at the controller, and a little for the way */
const ENROLL_MAX_MS = (DOOR_ENROLL_S + 5) * 1000;

const isOver = (e: DoorEnroll) => e.step === 'done' || e.step === 'failed';

function controller(): DoorController | null {
  return findDoorControllers(useEntityStore.getState().registries)[0] ?? null;
}

/** Another home, or signed out. */
export function resetDoorFingers(): void {
  listRun++;
  enrollRun++;
  loose = null;
  set(EMPTY);
}

export async function loadDoorFingers(): Promise<void> {
  const c = controller();
  if (!c) return;
  const run = ++listRun;
  try {
    const list = await readDoorFingers(c);
    // a newer read is under way: its answer counts
    if (run === listRun) set({ list, listFailed: false });
  } catch (err) {
    if (run !== listRun) return;
    console.warn('[HAPulse] door: finger list failed:', err);
    set({ listFailed: true });
  }
}

// ---------------------------------------------------------------------------
// Changes
// ---------------------------------------------------------------------------

/** Rejects when it was not carried out (its notice is shown); the list is read either way: without an answer it shows what happened. */
async function change(name: string, data: Record<string, unknown>): Promise<void> {
  const c = controller();
  if (!c) throw new DoorNotConnected();
  try {
    await doorFingerAction(c, name, data);
  } finally {
    await loadDoorFingers();
  }
}

export const renameDoorFinger = (person: string, finger: string, neu: string) => change('finger_umbenennen', { person, finger, neu });
export const deleteDoorFinger = (person: string, finger: string) => change('finger_loeschen', { person, finger });
export const renameDoorGuest = (person: string, neu: string) => change('person_umbenennen', { person, neu });
/** `bis`: Unix seconds, 0 = no end. */
export const setDoorGuestEnd = (person: string, bis: number) => change('person_ablauf', { person, bis });
export const deleteDoorGuest = (person: string) => change('person_loeschen', { person });

// ---------------------------------------------------------------------------
// Enrolling
// ---------------------------------------------------------------------------

function patch(run: number, p: Partial<DoorEnrolling>): void {
  const e = get().enrolling;
  if (e?.run === run) set({ enrolling: { ...e, ...p } });
}

function end(run: number, reason: DoorEnrollReason, over: boolean): void {
  const e = get().enrolling;
  if (!e || e.run !== run || isOver(e.state)) return;
  patch(run, { state: { step: 'failed', reason, progress: e.state.progress }, over });
}

function wonder(e: DoorEnrolling, reason: DoorEnrollReason): void {
  if (e.unsure === null) patch(e.run, { unsure: reason, unsureSince: Date.now() });
}

function leaveLoose(): void {
  const e = get().enrolling;
  if (e && !e.over) loose = e.since;
}

/** Starts enrolling: the controller then waits for the finger, `followDoorEnroll` goes along with its states. */
export async function startDoorEnroll(person: string, finger: string, until: number): Promise<void> {
  const c = controller();
  if (!c) return;
  const run = ++enrollRun;
  leaveLoose();
  set({
    enrolling: {
      person, finger, until, since: Date.now(), state: { step: 'start', progress: 0 }, over: false, unsure: null, unsureSince: 0, answer: 'open', run,
    },
  });
  // one that was left behind would refuse this one
  await callOffLoose(1);
  // its window was closed meanwhile
  if (get().enrolling?.run !== run) return;
  try {
    await doorFingerAction(c, 'finger_anlernen', { person, finger, bis: until });
    patch(run, { answer: 'taken' });
  } catch (err) {
    // refused with a reason (the notice shows it); else the start may have come through: the states and the list tell
    if (doorRefused(err)) end(run, 'failed', true);
    else if (err instanceof DoorNotConnected) end(run, 'offline', false);
    else patch(run, { answer: 'lost' });
  }
}

/** "Anlernen" or its progress changed. */
export function followDoorEnroll(state: string | undefined, percent: number | null): void {
  const e = get().enrolling;
  if (!e || isOver(e.state)) return;
  // it still runs: nothing to wonder about
  if (e.unsure !== null && (state === 'auflegen' || state === 'abheben' || state === 'nochmal_auflegen')) patch(e.run, { unsure: null });
  const next = doorEnrollNext(e.state, state, percent);
  if (next.step === e.state.step && next.progress === e.state.progress) return;
  // an end nobody saw stays open until the controller's list tells (`settleDoorEnroll`)
  if (next.reason === 'unseen') wonder(e, 'failed');
  // the controller never said it took this one: the steps may be those of another device's finger, the list decides
  else if (next.step === 'done' && e.answer !== 'taken') wonder(e, 'failed');
  else patch(e.run, { state: next, over: isOver(next) && next.reason !== 'offline' });
}

/**
 * Once a second while a finger is enrolled: when the end was not seen (the phone was locked on the way to the door), the
 * controller's list tells whether the finger was stored.
 */
export async function settleDoorEnroll(): Promise<void> {
  const seen = get().enrolling;
  if (!seen || isOver(seen.state)) return;
  const age = Date.now() - seen.since;
  if (age > ENROLL_MAX_MS) wonder(seen, 'timeout');
  // sent a while ago, and still not one of its steps: all of it went by unseen, or it never came through
  else if (seen.state.step === 'start' && seen.answer !== 'open' && age > 5_000) wonder(seen, 'failed');
  const e = get().enrolling;
  const guess = e?.unsure;
  if (!e || !guess) return;
  await loadDoorFingers();
  const { list, listFailed, enrolling } = get();
  // its steps came in meanwhile
  if (enrolling?.run !== e.run || enrolling.unsure !== guess || isOver(enrolling.state)) return;
  if (!listFailed && list) {
    const there = list.persons.some((p) => sameDoorName(p.name, e.person) && p.fingers.some((f) => sameDoorName(f.name, e.finger)));
    if (there) patch(e.run, { state: { step: 'done', progress: 1 }, over: true });
    // a start that may have got lost may as well still wait there: it is called off to be sure
    else end(e.run, guess, enrolling.answer === 'taken');
  } else if (Date.now() - e.unsureSince > 10_000) {
    // nobody knows: neither stored nor failed
    end(e.run, 'offline', false);
  }
}

/**
 * Ends an enrolment at the sensor that nobody follows any more: else the next finger there would be stored for this
 * person. Tried again until the controller has called it off, says that none runs, or its own limit is over.
 */
async function callOffLoose(tries = Infinity): Promise<void> {
  for (let n = 1; loose !== null; n++) {
    const since = loose;
    const c = controller();
    if (!c || Date.now() - since > ENROLL_MAX_MS) {
      loose = null;
      return;
    }
    try {
      await cancelDoorEnroll(c);
      if (loose === since) loose = null;
      return;
    } catch (err) {
      // it ended this very moment. Any other error, also one of Home Assistant's, does not say that it is over
      if (doorNothingToCancel(err)) {
        if (loose === since) loose = null;
        return;
      }
      console.warn('[HAPulse] door: calling off the enrolment failed:', err);
    }
    if (n >= tries) return;
    await new Promise((r) => setTimeout(r, 1_000));
  }
}

/** The window of an enrolment closes: one that still runs is called off at the sensor too, then the list is read. */
export async function closeDoorEnroll(): Promise<void> {
  if (!get().enrolling) return;
  leaveLoose();
  set({ enrolling: null });
  await callOffLoose();
  await loadDoorFingers();
}
