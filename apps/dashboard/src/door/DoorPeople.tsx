/**
 * [fork] "Fingerabdrücke" and "Gäste" on the door's page and their window (draft 3; the app's `DoorPeopleViews.swift`,
 * which leads): a person's or guest's fingers, a finger's name, "Finger hinzufügen", and the circle while a finger is
 * enrolled. The window is one for all of it: a finger and the choice are pages on it, enrolling takes its place.
 */

import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import type { ReactNode } from 'react';
import { useShallow } from 'zustand/react/shallow';
import { Check, ChevronRight, CircleAlert, Clock, Fingerprint, LoaderCircle, Plus, Trash2, Users } from 'lucide-react';
import {
  DOOR_FINGERS, DOOR_GUEST_TERMS, DOOR_HANDS, doorEnrollLeft, doorFingerKey, doorFingerStored, doorFingerUse, doorGuests, doorGuestUntil, doorLockState,
  doorNameProblem, doorPersonName, doorResidents, tidyDoorName,
} from '@hapulse/core';
import type {
  DoorController, DoorFinger, DoorFingerLog, DoorFingerName, DoorGuest, DoorGuestTerm, DoorHand, DoorNameProblem, DoorResident,
} from '@hapulse/core';
import { Card } from '../components/ui/Card';
import { Modal } from '../components/ui/Modal';
import { Segment } from '../components/glas/Segment';
import { HeatingSwitch } from '../components/heating/HeatingSwitch';
import { SettingsGroup, useRadioKeys } from '../components/settings/parts';
import { useWakeLock } from '../app/useWakeLock';
import { useCustomization } from '../ha/hooks';
import { useLocale, useT } from '../i18n/useT';
import type { TFunction } from '../i18n/useT';
import { useConnectionStore } from '../stores/connectionStore';
import { useEntityStore } from '../stores/entityStore';
import { doorInitial } from './DoorActivityList';
import {
  closeDoorEnroll, deleteDoorFinger, deleteDoorGuest, loadDoorFingers, renameDoorFinger, renameDoorGuest, setDoorGuestEnd, startDoorEnroll, useDoorFingers,
} from './doorFingersStore';
import type { DoorEnrolling } from './doorFingersStore';
import { doorDate, doorEnrolledText, doorEnrollText, doorFingerCount, doorFingerName, doorFingerToStore, doorUntilText, doorUseText } from './doorText';
import { usePersonNames } from './useDoor';
import { useNow } from '../lib/useNow';
import { GreyRows, Loading } from '../components/glas/Grey';

const TITLE = { size: 18, strokeWidth: 2 } as const;
const HEAD = { size: 18, strokeWidth: 1.75 } as const;
const DAY_MS = 86_400_000;
/** Circumference of the enrolment's circle (r = 75). */
const CIRCLE = 2 * Math.PI * 75;

/** Whose finger is enrolled: a resident by id, a guest by name with the end of the visit (Unix seconds, 0 = none). */
interface Owner {
  id: string;
  until: number;
}

type Subject = { kind: 'resident'; id: string } | { kind: 'guest'; name: string } | { kind: 'new' };
type Step = { kind: 'add' } | { kind: 'finger'; slot: number };

// ---------------------------------------------------------------------------
// Rows
// ---------------------------------------------------------------------------

/** A row with two lines and a lead; with `onClick` it leads on. */
function PersonRow({ lead, title, sub, warn, onClick, id }: {
  lead: ReactNode;
  title: string;
  sub: string;
  warn?: boolean;
  onClick?: (() => void) | undefined;
  id: string;
}) {
  const body = (
    <>
      {lead}
      <span className="g-set-row__label">
        {title}
        <span className={`g-set-row__sub${warn ? ' g-door-warn' : ''}`}>{sub}</span>
      </span>
      {onClick && <ChevronRight className="g-set-row__chevron" size={18} strokeWidth={2} aria-hidden="true" />}
    </>
  );
  return onClick
    ? <button type="button" className="g-set-row g-door-person" data-door-row={id} onClick={onClick}>{body}</button>
    : <div className="g-set-row g-door-person" data-door-row={id}>{body}</div>;
}

function Avatar({ name }: { name: string }) {
  return <span className="g-door-ic" aria-hidden="true">{doorInitial(name)}</span>;
}

/** "+ Finger hinzufügen", the last row of a list. */
function AddRow({ title, disabled, onClick, id }: { title: string; disabled: boolean; onClick: () => void; id: string }) {
  return (
    <button type="button" className="g-set-row g-set-row--action g-door-person g-door-person--add" data-door-row={id} disabled={disabled} onClick={onClick}>
      <span className="g-door-person__icon" aria-hidden="true"><Plus size={22} strokeWidth={1.75} /></span>
      <span className="g-set-row__label">{title}</span>
    </button>
  );
}

/** A group of a window: its word above, its explanation below. */
function Group({ title, foot, children }: { title?: string; foot?: ReactNode; children: ReactNode }) {
  return (
    <section className="g-door-group">
      {title && <h3 className="g-door-group__title">{title}</h3>}
      <Card className="settings-card">{children}</Card>
      {foot && <p className="g-set-foot">{foot}</p>}
    </section>
  );
}

// ---------------------------------------------------------------------------
// The cards of the page
// ---------------------------------------------------------------------------

function useResidents(): DoorResident[] {
  const list = useDoorFingers((s) => s.list);
  const user = useConnectionStore((s) => s.currentUser);
  const { hiddenEntities } = useCustomization();
  const persons = useEntityStore(useShallow((s) => Object.values(s.entities).filter((e) => e.entity_id.startsWith('person.'))));
  return useMemo(() => doorResidents(list, persons, new Set(hiddenEntities), user), [list, persons, hiddenEntities, user]);
}

/** Not while a finger is enrolled (the enrolment reads the list itself when it needs it) and not without a connection (`DoorWatcher` reads it once it is back). */
function refreshList(): void {
  const { demo, status } = useConnectionStore.getState();
  if ((demo || status === 'connected') && !useDoorFingers.getState().enrolling) void loadDoorFingers();
}

export function DoorPeople({ c, log }: { c: DoorController; log: DoorFingerLog }) {
  const t = useT();
  const locale = useLocale();
  const { list, listFailed } = useDoorFingers(useShallow((s) => ({ list: s.list, listFailed: s.listFailed })));
  const offline = useEntityStore((s) => doorLockState(s.entities[c.lock]) === 'offline');
  const now = useNow(60_000, true);
  const residents = useResidents();
  const guests = doorGuests(list, now);
  const [subject, setSubject] = useState<Subject | null>(null);
  /** every opening is a window of its own, also for the same person: nothing of the one before is left in it */
  const opening = useRef(0);
  const openWindow = (s: Subject) => {
    opening.current++;
    refreshList();
    setSubject(s);
  };
  const full = !!list && list.used >= list.slots;
  const unreadable = offline || listFailed;

  // the page is left, or the browser closes: nobody follows the enrolment any more
  useEffect(() => {
    const leave = () => void closeDoorEnroll();
    window.addEventListener('pagehide', leave);
    return () => {
      window.removeEventListener('pagehide', leave);
      leave();
    };
  }, []);

  // a name or an end may have been changed on another device: that shows in no entity
  useEffect(() => {
    const seen = () => {
      if (!document.hidden) refreshList();
    };
    seen();
    document.addEventListener('visibilitychange', seen);
    return () => document.removeEventListener('visibilitychange', seen);
  }, []);

  return (
    <>
      {(list === null || residents.length > 0) && (
        <SettingsGroup icon={<Fingerprint {...TITLE} />} title={t('door.fingers')}>
          {list === null
            ? unreadable
              ? <p className="g-door-none" data-door-note>{t('door.fp.unreadable')}</p>
              : <><Loading text={t('door.loading')} /><GreyRows count={2} height={58} sub bare /></>
            : residents.map((p) => (
              <PersonRow
                key={p.id}
                id={p.id}
                lead={<Avatar name={p.name} />}
                title={p.me ? t('door.fp.you', { name: p.name }) : p.name}
                sub={doorFingerCount(p.fingers.length, t)}
                onClick={p.canEdit ? () => openWindow({ kind: 'resident', id: p.id }) : undefined}
              />
            ))}
        </SettingsGroup>
      )}
      {!list && !unreadable && (
        <SettingsGroup icon={<Users {...TITLE} />} title={t('door.guests')}><GreyRows count={2} height={58} sub bare /></SettingsGroup>
      )}
      {list && (
        <SettingsGroup
          icon={<Users {...TITLE} />}
          title={t('door.guests')}
          foot={(
            <>
              {/* the list is older than the last change or question */}
              {listFailed && <span className="g-door-foot-warn" role="status">{t('door.fp.unreadable')}</span>}
              {guests.length === 0 && `${t('door.guest.empty')} `}
              {t('door.guest.slots', { used: list.used, slots: list.slots })}
            </>
          )}
        >
          {guests.map((g) => (
            <PersonRow
              key={g.name}
              id={g.name}
              lead={<Avatar name={g.name} />}
              title={g.name}
              sub={doorUntilText(g, now, t, locale)}
              warn={g.expired}
              onClick={() => openWindow({ kind: 'guest', name: g.name })}
            />
          ))}
          <AddRow id="add-guest" title={t('door.guest.add')} disabled={full} onClick={() => openWindow({ kind: 'new' })} />
        </SettingsGroup>
      )}
      {subject && (
        <PeopleWindow
          key={opening.current}
          subject={subject}
          onSubject={setSubject}
          residents={residents}
          guests={guests}
          full={full}
          log={log}
          onClose={() => {
            void closeDoorEnroll();
            setSubject(null);
          }}
        />
      )}
    </>
  );
}

// ---------------------------------------------------------------------------
// The window
// ---------------------------------------------------------------------------

interface GuestEdit {
  name?: string;
  forever?: boolean;
  /** any moment of the chosen last day */
  day?: number;
  /** "Verlängern" was tapped */
  extending?: boolean;
}

function PeopleWindow({ subject, onSubject, residents, guests, full, log, onClose }: {
  subject: Subject;
  onSubject: (s: Subject) => void;
  residents: DoorResident[];
  guests: DoorGuest[];
  full: boolean;
  log: DoorFingerLog;
  onClose: () => void;
}) {
  const t = useT();
  const locale = useLocale();
  const names = usePersonNames();
  const enrolling = useDoorFingers((s) => s.enrolling);
  const loaded = useDoorFingers((s) => s.list !== null);
  const [step, setStep] = useState<Step | null>(null);
  const [saving, setSaving] = useState(false);
  const [newGuest, setNewGuest] = useState<Owner | null>(null);
  const [draft, setDraft] = useState<{ name: string; term: DoorGuestTerm; day: number }>(() => ({ name: '', term: 'date', day: Date.now() + 14 * DAY_MS }));
  const [edit, setEdit] = useState<GuestEdit>({});
  const [asks, setAsks] = useState(false);

  const resident = subject.kind === 'resident' ? residents.find((p) => p.id === subject.id) : undefined;
  const guest = subject.kind === 'guest' ? guests.find((g) => g.name === subject.name) : undefined;
  const fingers = resident?.fingers ?? guest?.fingers ?? [];
  const owner: Owner | null = subject.kind === 'resident'
    ? { id: subject.id, until: 0 }
    : guest ? { id: guest.name, until: guest.until === null ? 0 : guest.until / 1000 } : newGuest;
  const finger = step?.kind === 'finger' ? fingers.find((f) => f.slot === step.slot) : undefined;

  // deleted, here or on another device; or no longer one this account may change
  const gone = loaded && !enrolling && !saving && (subject.kind === 'resident' ? !resident?.canEdit : subject.kind === 'guest' && !guest);
  useEffect(() => {
    if (gone) onClose();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [gone]);
  const lost = step?.kind === 'finger' && !finger;
  useEffect(() => {
    if (lost) setStep(null);
  }, [lost]);

  // an answer that comes after the window was closed must not touch the one opened after it
  const shown = useRef(false);
  useEffect(() => {
    shown.current = true;
    return () => {
      shown.current = false;
    };
  }, []);
  const ifShown = useCallback((then: () => void) => () => {
    if (shown.current) then();
  }, []);

  /** Its notice stands over the window when it fails; the window then stays as it is. */
  const run = (change: () => Promise<void>, then: () => void) => {
    if (saving) return;
    setSaving(true);
    change().then(ifShown(then), () => undefined).finally(() => setSaving(false));
  };

  /** "Weiteren Finger anlernen": the choice again, for the same person; a new guest is one of the list by now. */
  const more = (e: DoorEnrolling) => {
    setSaving(true);
    void closeDoorEnroll().finally(ifShown(() => {
      if (subject.kind === 'new') onSubject({ kind: 'guest', name: e.person });
      setStep({ kind: 'add' });
      setSaving(false);
    }));
  };

  // ---- the guest's own changes ----
  const now = Date.now();
  const storedForever = guest?.until === null;
  const storedDay = guest?.until && guest.until > now ? guest.until : now + 7 * DAY_MS;
  const forever = edit.forever ?? storedForever;
  const day = edit.day ?? storedDay;
  const typed = tidyDoorName(edit.name ?? guest?.name ?? '');
  const takenNames = [...guests.map((g) => g.name).filter((n) => n !== guest?.name), ...residents.map((r) => r.name)];
  // the name it already has is fine, even if a resident is called the same
  const problem = typed === guest?.name ? null : doorNameProblem(typed, takenNames, true);
  const newEnd = !!edit.extending || forever !== storedForever || (!forever && new Date(day).toDateString() !== new Date(storedDay).toDateString());
  const changed = !!guest && (typed !== guest.name || newEnd);
  const draftName = tidyDoorName(draft.name);
  const draftProblem = doorNameProblem(draftName, takenNames, true);

  const save = (g: DoorGuest) => run(async () => {
    // the end first, under the name the controller knows
    if (newEnd) await setDoorGuestEnd(g.name, doorGuestUntil(forever ? 'never' : 'date', Date.now(), day));
    if (typed !== g.name) await renameDoorGuest(g.name, typed);
  }, onClose);

  const rows = (canAdd: boolean) => (
    <>
      {fingers.map((f) => (
        <PersonRow
          key={f.slot}
          id={`finger-${f.slot}`}
          lead={<span className="g-door-person__icon" aria-hidden="true"><Fingerprint size={22} strokeWidth={1.75} /></span>}
          title={doorFingerName(f.name, t)}
          sub={doorEnrolledText(f, t, locale)}
          warn={!f.print}
          onClick={() => setStep({ kind: 'finger', slot: f.slot })}
        />
      ))}
      {canAdd && <AddRow id="add-finger" title={t('door.fp.add')} disabled={full} onClick={() => setStep({ kind: 'add' })} />}
    </>
  );

  let title: string;
  let subtitle: string | undefined;
  let icon = <Fingerprint {...HEAD} />;
  let trailing: ReactNode;
  let footer: ReactNode;
  let body: ReactNode;
  if (enrolling) {
    const person = doorPersonName(enrolling.person, names);
    title = doorFingerName(enrolling.finger, t);
    subtitle = person;
    footer = <EnrollFooter enrolling={enrolling} onClose={onClose} onMore={() => more(enrolling)} />;
    body = <Enroll enrolling={enrolling} person={person} you={residents.some((r) => r.id === enrolling.person && r.me)} />;
  } else if (subject.kind === 'new') {
    title = t('door.guest.add');
    icon = <Users {...HEAD} />;
    footer = (
      <button
        type="button"
        className="g-door-btn g-door-btn--main"
        disabled={draftProblem !== null}
        data-door-do="to-finger"
        onClick={() => {
          setNewGuest({ id: draftName, until: doorGuestUntil(draft.term, Date.now(), draft.day) });
          setStep({ kind: 'add' });
        }}
      >
        {t('door.guest.toFinger')}
      </button>
    );
    body = (
      <>
        <NameField value={draft.name} onChange={(name) => setDraft({ ...draft, name })} foot={t('door.guest.nameFoot')} problem={draftProblem} />
        <Terms term={draft.term} day={draft.day} onChange={(term, d) => setDraft({ ...draft, term, day: d })} />
      </>
    );
  } else if (guest) {
    title = guest.name;
    subtitle = t('door.act.guest');
    icon = <Users {...HEAD} />;
    trailing = changed && <SaveButton disabled={problem !== null || saving} onClick={() => save(guest)} />;
    body = (
      <>
        <NameField value={edit.name ?? guest.name} onChange={(name) => setEdit({ ...edit, name })} foot={t('door.guest.nameFoot')} problem={problem} />
        {guest.expired && !edit.extending ? (
          <Group title={t('door.guest.may')}>
            <div className="g-set-row">
              <span className="g-set-row__label">
                {t('door.guest.expired')}
                {guest.until !== null && <span className="g-set-row__sub">{t('door.guest.on', { date: doorDate(guest.until, now, locale) })}</span>}
              </span>
              <button type="button" className="g-door-link" data-door-do="extend" onClick={() => setEdit({ ...edit, extending: true })}>
                {t('door.guest.extend')}
              </button>
            </div>
          </Group>
        ) : (
          <Group title={t('door.guest.may')} foot={t('door.guest.termFoot')}>
            {!forever && (
              <div className="g-set-row">
                <span className="g-set-row__label">{t('door.guest.untilLabel')}</span>
                <DayField value={day} label={t('door.guest.untilLabel')} onChange={(d) => setEdit({ ...edit, day: d })} />
              </div>
            )}
            <div className="g-set-row">
              <span className="g-set-row__label">{t('door.guest.term.never')}</span>
              <HeatingSwitch on={forever} label={t('door.guest.term.never')} onChange={(on) => setEdit({ ...edit, forever: on })} />
            </div>
          </Group>
        )}
        {(fingers.length > 0 || !guest.expired) && <Group title={t('door.fp.group')}>{rows(!guest.expired)}</Group>}
        <DeleteRow title={t('door.guest.delete')} foot={t('door.guest.deleteFoot')} busy={saving} onClick={() => setAsks(true)} />
      </>
    );
  } else {
    title = resident?.name ?? '';
    subtitle = doorFingerCount(fingers.length, t);
    body = <Group foot={t('door.fp.foot')}>{rows(true)}</Group>;
  }

  const running = !!enrolling && enrolling.state.step !== 'done' && enrolling.state.step !== 'failed';
  const written = subject.kind === 'new' ? draft.name !== '' : changed;
  return (
    <Modal
      open
      onClose={onClose}
      title={title}
      subtitle={subtitle}
      icon={icon}
      trailing={trailing}
      footer={footer}
      contentKey={enrolling ? 'enroll' : subject.kind}
      swipeToClose={!running && !saving && (!!enrolling || !written)}
    >
      <div className="g-door-w" data-door-window={enrolling ? 'enroll' : subject.kind}>{body}</div>
      {owner && (
        <AddFinger
          open={!enrolling && step?.kind === 'add'}
          onClose={() => setStep(null)}
          person={doorPersonName(owner.id, names)}
          taken={fingers.map((f) => f.name)}
          onNext={(label) => {
            setStep(null);
            void startDoorEnroll(owner.id, label, owner.until);
          }}
        />
      )}
      {owner && finger && (
        <FingerPage
          key={finger.slot}
          finger={finger}
          person={doorPersonName(owner.id, names)}
          others={fingers.filter((f) => f.slot !== finger.slot).map((f) => f.name)}
          log={log}
          saving={saving}
          onClose={() => setStep(null)}
          onRename={(to) => run(() => renameDoorFinger(owner.id, finger.name, to), () => setStep(null))}
          onDelete={() => run(() => deleteDoorFinger(owner.id, finger.name), () => setStep(null))}
        />
      )}
      {guest && (
        <DeleteQuestion
          open={asks && !enrolling}
          title={t('door.guest.deleteTitle', { name: guest.name })}
          question={t('door.guest.deleteQuestion', { count: guest.fingers.length })}
          onClose={() => setAsks(false)}
          onConfirm={() => run(() => deleteDoorGuest(guest.name), onClose)}
        />
      )}
    </Modal>
  );
}

// ---------------------------------------------------------------------------
// Its parts
// ---------------------------------------------------------------------------

/** "✓": keeps what was changed; shown once there is something to keep. */
function SaveButton({ disabled, onClick }: { disabled: boolean; onClick: () => void }) {
  const t = useT();
  return (
    <button type="button" className="g-sched-done" aria-label={t('heatingPlan.save')} disabled={disabled} data-door-do="save" onClick={onClick}>
      <span className="g-sched-done__circle" aria-hidden="true"><Check size={18} strokeWidth={2.5} /></span>
    </button>
  );
}

function problemText(p: DoorNameProblem | null, t: TFunction): string | null {
  // an empty name says nothing: the button waits
  return p === null || p === 'empty' ? null : t(`door.name.${p}`);
}

function NameField({ value, onChange, foot, problem }: { value: string; onChange: (v: string) => void; foot: string; problem: DoorNameProblem | null }) {
  const t = useT();
  const wrong = problemText(problem, t);
  return (
    <Group title={t('door.fp.name')} foot={wrong ? <span className="g-door-foot-warn" role="alert">{wrong}</span> : foot}>
      <input
        className="g-set-field admin-text-input g-door-field"
        value={value}
        aria-label={t('door.fp.name')}
        aria-invalid={wrong ? true : undefined}
        autoComplete="off"
        autoCorrect="off"
        spellCheck={false}
        enterKeyHint="done"
        onChange={(e) => onChange(e.target.value)}
        onKeyDown={(e) => {
          if (e.key === 'Enter') e.currentTarget.blur();
        }}
      />
    </Group>
  );
}

function DeleteRow({ title, foot, busy, onClick }: { title: string; foot: string; busy: boolean; onClick: () => void }) {
  return (
    <Group foot={foot}>
      <button type="button" className="g-set-row g-set-row--danger" disabled={busy} data-door-do="delete" onClick={onClick}>
        <span className="g-set-row__label">{title}</span>
      </button>
    </Group>
  );
}

function DeleteQuestion({ open, title, question, onClose, onConfirm }: {
  open: boolean;
  title: string;
  question: string;
  onClose: () => void;
  onConfirm: () => void;
}) {
  const t = useT();
  return (
    <Modal
      open={open}
      onClose={onClose}
      title={title}
      icon={<Trash2 {...HEAD} />}
      footer={(
        <div className="lock-confirm__actions">
          <button type="button" className="btn btn--secondary" onClick={onClose}>{t('glas.sheet.cancel')}</button>
          <button
            type="button"
            className="btn btn--danger"
            onClick={() => {
              onClose();
              onConfirm();
            }}
          >
            {t('door.delete')}
          </button>
        </div>
      )}
    >
      <div className="lock-confirm"><p className="lock-confirm__text">{question}</p></div>
    </Modal>
  );
}

const pad = (n: number, len = 2) => String(n).padStart(len, '0');
const isoDay = (at: number) => {
  const d = new Date(at);
  return `${pad(d.getFullYear(), 4)}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
};

/** A day as a chip; the browser's own date picker opens over it. From today to ten years on (the controller's number ends in 2038). */
function DayField({ value, label, onChange, onPick }: {
  value: number;
  label: string;
  onChange: (at: number) => void;
  /** it was tapped: the picker says nothing when the day stays as it is */
  onPick?: () => void;
}) {
  const locale = useLocale();
  const today = new Date();
  const min = isoDay(today.getTime());
  const max = isoDay(new Date(today.getFullYear() + 10, today.getMonth(), today.getDate()).getTime());
  const iso = isoDay(value);
  const [typed, setTyped] = useState(iso);
  useEffect(() => setTyped(iso), [iso]);
  return (
    <span className="g-door-day">
      <span aria-hidden="true">{new Intl.DateTimeFormat(locale, { day: 'numeric', month: 'short', year: 'numeric' }).format(value)}</span>
      <input
        type="date"
        value={typed}
        min={min}
        max={max}
        required
        aria-label={label}
        onClick={(e) => {
          onPick?.();
          try {
            e.currentTarget.showPicker?.();
          } catch {
            // not allowed here: the field still takes the keys
          }
        }}
        onChange={(e) => {
          const v = e.target.value;
          setTyped(v);
          // a year being typed is 0002 for a moment
          if (v >= min && v <= max && v.length === min.length) {
            const [y, m, d] = v.split('-').map(Number);
            onChange(new Date(y!, m! - 1, d!, 12).getTime());
          }
        }}
        onKeyDown={(e) => {
          // its own keys, not those of the choice around it (`useRadioKeys`)
          if (e.key.startsWith('Arrow') || e.key === 'Home' || e.key === 'End') e.stopPropagation();
        }}
        onBlur={() => setTyped(iso)}
      />
    </span>
  );
}

/** How long a new guest may open. */
function Terms({ term, day, onChange }: { term: DoorGuestTerm; day: number; onChange: (term: DoorGuestTerm, day: number) => void }) {
  const t = useT();
  const keys = useRadioKeys(DOOR_GUEST_TERMS.length, DOOR_GUEST_TERMS.indexOf(term));
  return (
    <Group title={t('door.guest.may')} foot={t('door.guest.termFoot')}>
      <div role="radiogroup" aria-label={t('door.guest.may')} {...keys.group}>
        {DOOR_GUEST_TERMS.map((x, i) => (
          <div key={x} className="g-door-opt">
            <button
              type="button"
              role="radio"
              aria-checked={x === term}
              tabIndex={keys.tabIndex(i)}
              className="g-set-row"
              data-door-term={x}
              onClick={() => onChange(x, day)}
            >
              <span className="g-set-row__label">{t(`door.guest.term.${x}`)}</span>
            </button>
            {x === 'date' && <DayField value={day} label={t('door.guest.term.date')} onChange={(d) => onChange('date', d)} onPick={() => onChange('date', day)} />}
            {x === term && <Check className="g-set-row__check" size={20} strokeWidth={2.4} aria-hidden="true" />}
          </div>
        ))}
      </div>
    </Group>
  );
}

/** One finger: its name, when it was enrolled and opened last, "Finger löschen". */
function FingerPage({ finger, person, others, log, saving, onClose, onRename, onDelete }: {
  finger: DoorFinger;
  person: string;
  /** as stored */
  others: string[];
  log: DoorFingerLog;
  saving: boolean;
  onClose: () => void;
  onRename: (to: string) => void;
  onDelete: () => void;
}) {
  const t = useT();
  const locale = useLocale();
  /** null = as stored */
  const [typed, setTyped] = useState<string | null>(null);
  const [asks, setAsks] = useState(false);
  const shown = doorFingerName(finger.name, t);
  // a finger's own word goes to the controller in the firmware's language
  const name = doorFingerToStore(typed ?? shown, t);
  const problem = doorNameProblem(name, others, false);
  const changed = typed !== null && name !== finger.name;
  const now = Date.now();
  const use = doorFingerUse(finger, person, [...others, finger.name], log, now);
  return (
    <Modal
      open
      onClose={onClose}
      title={shown}
      subtitle={person}
      icon={<Fingerprint {...HEAD} />}
      trailing={changed && <SaveButton disabled={problem !== null || saving} onClick={() => onRename(name)} />}
      swipeToClose={!changed && !saving}
    >
      <div className="g-door-w" data-door-window="finger">
        <NameField value={typed ?? shown} onChange={setTyped} foot={t('door.fp.nameFoot')} problem={problem} />
        {(finger.enrolledAt !== null || !finger.print || use !== null) && (
          <Group>
            {finger.enrolledAt !== null && (
              <div className="g-set-row">
                <span className="g-set-row__label">{t('door.fp.enrolled')}</span>
                <span className="g-set-row__value">{doorDate(finger.enrolledAt, now, locale)}</span>
              </div>
            )}
            {use !== null && (
              <div className="g-set-row" data-door-used>
                <span className="g-set-row__label">{t('door.fp.used')}</span>
                <span className="g-set-row__value">{doorUseText(use, now, t, locale)}</span>
              </div>
            )}
            {!finger.print && <div className="g-set-row"><span className="g-set-row__label g-door-warn">{t('door.fp.noPrint')}</span></div>}
          </Group>
        )}
        <DeleteRow title={t('door.fp.delete')} foot={t('door.fp.deleteFoot')} busy={saving} onClick={() => setAsks(true)} />
      </div>
      <DeleteQuestion
        open={asks}
        title={t('door.fp.deleteTitle', { finger: shown })}
        question={t('door.fp.deleteQuestion', { name: person })}
        onClose={() => setAsks(false)}
        onConfirm={onDelete}
      />
    </Modal>
  );
}

/** the index finger first: it is the one people use */
const FIRST: readonly DoorFingerName[] = ['index', 'thumb', 'middle', 'ring', 'little'];

/** Which finger is enrolled: the hand, the finger; those that already open are grey. */
function AddFinger({ open, onClose, person, taken, onNext }: {
  open: boolean;
  onClose: () => void;
  person: string;
  /** as stored */
  taken: string[];
  onNext: (stored: string) => void;
}) {
  const t = useT();
  const [hand, setHand] = useState<DoorHand>('right');
  const [chosen, setChosen] = useState<DoorFingerName | null>(null);
  useEffect(() => {
    if (!open) return;
    setHand('right');
    setChosen(null);
  }, [open]);
  const known = new Set(taken.map(doorFingerKey));
  const free = FIRST.filter((f) => !known.has(`${f}_${hand}`));
  const finger = chosen && free.includes(chosen) ? chosen : free[0];
  const keys = useRadioKeys(DOOR_FINGERS.length, finger ? DOOR_FINGERS.indexOf(finger) : 0);
  return (
    <Modal
      open={open}
      onClose={onClose}
      title={t('door.fp.add')}
      subtitle={person}
      icon={<Fingerprint {...HEAD} />}
      footer={(
        <button
          type="button"
          className="g-door-btn g-door-btn--main"
          disabled={!finger}
          data-door-do="enroll"
          onClick={() => {
            if (finger) onNext(doorFingerStored(finger, hand));
          }}
        >
          {t('door.fp.next')}
        </button>
      )}
    >
      <div className="g-door-w" data-door-window="add">
        <Segment<DoorHand>
          label={t('door.fp.which')}
          value={hand}
          onChange={setHand}
          options={DOOR_HANDS.map((h) => ({ value: h, label: t(h === 'left' ? 'door.fp.handLeft' : 'door.fp.handRight') }))}
        />
        <Group title={t('door.fp.which')}>
          <div role="radiogroup" aria-label={t('door.fp.which')} {...keys.group}>
            {DOOR_FINGERS.map((f, i) => {
              const there = !free.includes(f);
              return (
                <button
                  key={f}
                  type="button"
                  role="radio"
                  aria-checked={f === finger}
                  // not `disabled`: the arrows pass over it with its reason
                  aria-disabled={there || undefined}
                  tabIndex={keys.tabIndex(i)}
                  className="g-set-row"
                  data-door-finger={f}
                  onClick={there ? undefined : () => setChosen(f)}
                >
                  <span className="g-set-row__label">{t(`door.fp.finger.${f}`)}</span>
                  {there && <span className="g-set-row__value">{t('door.fp.already')}</span>}
                  {f === finger && <Check className="g-set-row__check" size={20} strokeWidth={2.4} aria-hidden="true" />}
                </button>
              );
            })}
          </div>
        </Group>
      </div>
    </Modal>
  );
}

// ---------------------------------------------------------------------------
// Enrolling
// ---------------------------------------------------------------------------

/**
 * What the sensor at the door waits for: the circle fills with every touch, as the ring at the sensor does. Green when
 * the finger is stored.
 */
function Enroll({ enrolling, person, you }: { enrolling: DoorEnrolling; person: string; you: boolean }) {
  const t = useT();
  const e = enrolling.state;
  const running = e.step !== 'done' && e.step !== 'failed';
  const now = useNow(1_000, running);
  const words = doorEnrollText(e, enrolling.finger, person, you, t);
  const full = e.step === 'done' ? 1 : e.step === 'failed' ? 0 : e.progress;
  // who stands at the door looks at the sensor, not at the phone
  useWakeLock(true);
  return (
    <div className="g-door-enroll" data-step={e.step}>
      <span className="g-door-enroll__ring" role="progressbar" aria-label={doorFingerName(enrolling.finger, t)} aria-valuemin={0} aria-valuemax={100} aria-valuenow={Math.round(full * 100)}>
        <svg viewBox="0 0 160 160" aria-hidden="true">
          <circle cx="80" cy="80" r="75" />
          <circle cx="80" cy="80" r="75" strokeDasharray={`${full * CIRCLE} ${CIRCLE}`} data-empty={full === 0 || undefined} transform="rotate(-90 80 80)" />
        </svg>
        <span className="g-door-enroll__icon" key={e.step === 'done' ? 'done' : e.step === 'failed' ? 'failed' : 'run'} aria-hidden="true">
          {e.step === 'done'
            ? <Check size={72} strokeWidth={1.75} />
            : e.step === 'failed'
              ? e.reason === 'timeout' ? <Clock size={68} strokeWidth={1.5} /> : <CircleAlert size={68} strokeWidth={1.5} />
              : <Fingerprint size={76} strokeWidth={1.25} />}
        </span>
      </span>
      <div className="g-door-enroll__words" aria-live="polite">
        <b>{words.title}</b>
        <p>{words.text}</p>
      </div>
      {running && (
        <span className="g-door-enroll__time">
          <Clock size={16} strokeWidth={2} aria-hidden="true" />
          {t('door.enroll.left', { count: doorEnrollLeft(enrolling.since, now) })}
        </span>
      )}
    </div>
  );
}

function EnrollFooter({ enrolling, onClose, onMore }: { enrolling: DoorEnrolling; onClose: () => void; onMore: () => void }) {
  const t = useT();
  const [busy, setBusy] = useState(false);
  const { step } = enrolling.state;
  if (step === 'done') {
    return (
      <div className="g-door-stack">
        <button type="button" className="g-door-btn g-door-btn--main" data-door-do="done" onClick={onClose}>{t('glas.edit.done')}</button>
        <button
          type="button"
          className="g-door-btn g-door-btn--plain"
          data-door-do="more"
          disabled={busy}
          onClick={() => {
            setBusy(true);
            onMore();
          }}
        >
          {busy && <LoaderCircle className="g-door-spin" size={18} strokeWidth={2} aria-hidden="true" />}
          {t('door.enroll.more')}
        </button>
      </div>
    );
  }
  if (step === 'failed') {
    return (
      <div className="g-door-stack">
        <button
          type="button"
          className="g-door-btn g-door-btn--main"
          data-door-do="retry"
          onClick={() => void startDoorEnroll(enrolling.person, enrolling.finger, enrolling.until)}
        >
          {t('door.enroll.retry')}
        </button>
        <button type="button" className="g-door-btn g-door-btn--plain" data-door-do="cancel" onClick={onClose}>{t('glas.sheet.cancel')}</button>
      </div>
    );
  }
  return null;
}
