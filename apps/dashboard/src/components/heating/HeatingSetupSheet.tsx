/**
 * [fork] The window "Heizplan einrichten" (plan: glas/heizung-zeitplan/PLAN-ETAPPE-4.md; calls: ha/heatingSetup.ts), as
 * the app's: which thermostats, which windows switch the heating off, comfort and eco to start with. Before the button
 * it asks Home Assistant whether the setup can work at all (blueprint, "Heizplan speichern", REST from this address) and
 * says what is missing instead. Then the steps with a check each; one that fails is named and "Noch einmal versuchen"
 * continues there. At the end the way to the times, which the room's card opens once this window has gone.
 */

import { useEffect, useMemo, useRef, useState } from 'react';
import { CalendarClock, Check, CircleAlert, Info, X } from 'lucide-react';
import { heatingCanCool, heatingPriorStates, heatingSetupContacts, heatingSetupTemps, heatingSnapTemp } from '@hapulse/core';
import type { HassEntity, HeatingSetupRoom } from '@hapulse/core';
import { Modal } from '../ui/Modal';
import { useLocale, useStateLabel, useT } from '../../i18n/useT';
import { useConnectionStore } from '../../stores/connectionStore';
import { useEntityStore } from '../../stores/entityStore';
import { checkHeatingSetup, HEATING_SETUP_STEPS, HeatingSetupError, runHeatingSetup } from '../../ha/heatingSetup';
import type { HeatingSetupProblem, HeatingSetupRequest } from '../../ha/heatingSetup';
import { TempRow } from './HeatingPlanSheet';
import { heatingTempParts } from './heatingFormat';

/** Each step is shown long enough to be read, however fast Home Assistant is; at once with reduced motion. */
const STEP_MS = 400;
const END_MS = 450;

interface HeatingSetupSheetProps {
  open: boolean;
  room: HeatingSetupRoom;
  roomEntityIds: readonly string[];
  onClose: () => void;
  /** "Zeiten einstellen": this window closes, the caller opens the times. */
  onTimes: () => void;
}

type Phase = 'form' | 'running' | 'failed' | 'done';
type StepLook = 'done' | 'now' | 'waiting' | 'failed';

const nameOf = (e: HassEntity | undefined, id: string) => String(e?.attributes['friendly_name'] ?? id);
const calm = () => window.matchMedia('(prefers-reduced-motion: reduce)').matches;

function CheckRow({ checked, label, sub, onToggle }: { checked: boolean; label: string; sub?: string; onToggle: () => void }) {
  return (
    <button type="button" role="checkbox" aria-checked={checked} className="heating-sheet__row heating-setup__check" onClick={onToggle}>
      <span className="heating-setup__check-text">
        <span className="heating-setup__check-name">{label}</span>
        {sub && <span className="heating-setup__check-sub">{sub}</span>}
      </span>
      <span className={`heating-setup__box${checked ? ' heating-setup__box--on' : ''}`} aria-hidden="true">
        <Check size={14} strokeWidth={3} />
      </span>
    </button>
  );
}

function Note({ text, problem = false, children }: { text: string; problem?: boolean; children?: React.ReactNode }) {
  const Icon = problem ? CircleAlert : Info;
  return (
    <div className={`heating-setup__note${problem ? ' heating-setup__note--problem' : ''}`} role={problem ? 'alert' : undefined}>
      <Icon size={20} strokeWidth={2} aria-hidden="true" />
      <div className="heating-setup__note-text">
        <p>{text}</p>
        {children}
      </div>
    </div>
  );
}

function StepRow({ title, look }: { title: string; look: StepLook }) {
  return (
    <li className="heating-setup__step" data-look={look} aria-current={look === 'now' ? 'step' : undefined}>
      <span key={look} className="heating-setup__dot" aria-hidden="true">
        {look === 'done' && <Check size={16} strokeWidth={3} />}
        {look === 'failed' && <X size={16} strokeWidth={3} />}
      </span>
      <span>{title}</span>
    </li>
  );
}

export function HeatingSetupSheet({ open, room, roomEntityIds, onClose, onTimes }: HeatingSetupSheetProps) {
  const t = useT();
  const sl = useStateLabel();
  const locale = useLocale();
  const entities = useEntityStore((s) => s.entities);
  const connected = useConnectionStore((s) => s.status === 'connected' || s.demo);

  const [phase, setPhase] = useState<Phase>('form');
  const [problems, setProblems] = useState<HeatingSetupProblem[] | null>(null);
  // an air conditioner is not chosen in advance: the plan would put it on heat
  const [thermostats, setThermostats] = useState<string[]>(() => room.thermostats.filter((id) => !heatingCanCool(useEntityStore.getState().entities[id])));
  const contacts = useMemo(() => heatingSetupContacts(roomEntityIds, entities), [roomEntityIds, entities]);
  const [chosenContacts, setChosenContacts] = useState<string[]>(() => contacts.filter((c) => c.preselected).map((c) => c.id));
  const [comfort, setComfort] = useState<number | null>(null);
  const [eco, setEco] = useState<number | null>(null);
  /** How many steps the window shows as done. */
  const [shown, setShown] = useState(0);
  const [failure, setFailure] = useState<HeatingSetupError | null>(null);
  // what the first try asked for: a second one, and what the end shows, must not start from what the plan has set since
  const [request, setRequest] = useState<HeatingSetupRequest | null>(null);
  const busy = useRef(false);
  const mounted = useRef(true);
  const bodyRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    mounted.current = true;
    return () => {
      mounted.current = false;
    };
  }, []);

  // offline says so by itself; back again it is worth another look
  useEffect(() => {
    let live = true;
    setProblems(null);
    void checkHeatingSetup(room.areaId).then((p) => {
      if (live) setProblems(p);
    });
    return () => {
      live = false;
    };
  }, [room.areaId, connected]);

  // the pressed button is gone: the focus stays in the window, on what came instead
  useEffect(() => {
    if (phase !== 'form') bodyRef.current?.focus({ preventScroll: true });
  }, [phase]);

  const temps = heatingSetupTemps(thermostats.map((id) => entities[id]));
  const helper = (id: string) => ({ id, value: null, min: temps.min, max: temps.max, step: temps.step, unit: '°C' });
  const shownComfort = heatingSnapTemp(comfort ?? temps.comfort, temps);
  const shownEco = heatingSnapTemp(eco ?? temps.eco, temps);
  const ready = problems !== null && problems.length === 0 && thermostats.length > 0;

  const toggle = (list: string[], id: string) => (list.includes(id) ? list.filter((x) => x !== id) : [...list, id]);
  const close = () => {
    if (!busy.current) onClose();
  };

  function newRequest(): HeatingSetupRequest {
    const prior = heatingPriorStates(thermostats.map((id) => entities[id]))
      .map((p) => `${p.name} ${sl('climate', p.mode)}${p.temperature === null ? '' : ` ${heatingTempParts(p.temperature, locale)} °C`}`)
      .join(', ');
    return {
      areaId: room.areaId,
      roomName: room.name,
      thermostats,
      contacts: chosenContacts,
      comfort: shownComfort,
      eco: shownEco,
      min: temps.min,
      max: temps.max,
      step: temps.step,
      description: t('heatingSetup.description', { room: room.name, prior }),
    };
  }

  async function setUp() {
    if (busy.current) return;
    busy.current = true;
    const req = phase === 'failed' && request ? request : newRequest();
    setRequest(req);
    setFailure(null);
    setShown(0);
    setPhase('running');

    let reached = 0;
    let ended = false;
    let failed: HeatingSetupError | null = null;
    let wake = () => {};
    const run = runHeatingSetup(req, (s) => {
      reached = HEATING_SETUP_STEPS.indexOf(s);
      wake();
    })
      .then(() => {
        reached = HEATING_SETUP_STEPS.length;
      })
      .catch((err: unknown) => {
        failed = err instanceof HeatingSetupError ? err : new HeatingSetupError('prepare', null, err);
        reached = HEATING_SETUP_STEPS.indexOf(failed.step);
      })
      .finally(() => {
        ended = true;
        wake();
      });

    // checks one step after the other
    const pause = (ms: number) => (calm() ? Promise.resolve() : new Promise<void>((resolve) => setTimeout(resolve, ms)));
    for (let done = 0; !ended || done < reached; ) {
      if (done < reached) {
        await pause(STEP_MS);
        if (mounted.current) setShown(++done);
        else done++;
      } else {
        await new Promise<void>((resolve) => {
          wake = resolve;
        });
      }
    }
    await run;
    await pause(END_MS);
    busy.current = false;
    if (!mounted.current) return;
    const error = failed as HeatingSetupError | null;
    if (!error) setPhase('done');
    else if (error.step === 'prepare' && error.problem) {
      // nothing was begun: back to the form, which says what is missing
      setProblems([error.problem]);
      setPhase('form');
    } else {
      setFailure(error);
      setPhase('failed');
    }
  }

  const problemText = (p: HeatingSetupProblem) => t(p === 'blueprint' || p === 'taken' ? `heatingSetup.short.${p}` : `heatingSetup.problem.${p}`);
  const problem = problems?.[0];

  const form = (
    <>
      <div className="heating-sheet__col">
        <h3 className="heating-sheet__title">{t(room.thermostats.length === 1 ? 'heatingSetup.thermostat' : 'heatingSetup.thermostats')}</h3>
        <div className="heating-sheet__list">
          {room.thermostats.map((id) => {
            const e = entities[id];
            const target = e && e.state !== 'off' && typeof e.attributes['temperature'] === 'number' ? `${heatingTempParts(e.attributes['temperature'], locale)} °C` : null;
            const sub = [e && sl('climate', e.state), target, heatingCanCool(e) && t('heatingSetup.cools')].filter(Boolean).join(' · ');
            return <CheckRow key={id} checked={thermostats.includes(id)} label={nameOf(e, id)} sub={sub} onToggle={() => setThermostats((l) => toggle(l, id))} />;
          })}
        </div>
        {thermostats.length === 0 && <p className="heating-sheet__note heating-setup__pick">{t('heatingSetup.pickThermostat')}</p>}

        <h3 className="heating-sheet__title">{t('heatingSetup.offWhenOpen')}</h3>
        {contacts.length === 0 ? (
          <p className="heating-sheet__note">{t('heatingSetup.noContacts')}</p>
        ) : (
          <div className="heating-sheet__list">
            {contacts.map((c) => (
              <CheckRow key={c.id} checked={chosenContacts.includes(c.id)} label={nameOf(entities[c.id], c.id)} onToggle={() => setChosenContacts((l) => toggle(l, c.id))} />
            ))}
          </div>
        )}
      </div>

      <div className="heating-sheet__col">
        <h3 className="heating-sheet__title">{t('heatingPlan.sheet.temperatures')}</h3>
        <div className="heating-sheet__list">
          <TempRow plain kind="comfort" helper={helper('comfort')} value={shownComfort} onChange={setComfort} />
          <TempRow plain kind="eco" helper={helper('eco')} value={shownEco} onChange={setEco} />
        </div>
        <p className="heating-sheet__note">{t('heatingSetup.startTemp')}</p>

        {problem ? (
          <Note problem text={problemText(problem)}>
            {problem === 'cors' && <code className="heating-setup__origin">{window.location.origin}</code>}
          </Note>
        ) : (
          <Note text={t('heatingSetup.effectShort')} />
        )}
      </div>
    </>
  );

  const progress = (
    <div className="heating-sheet__col heating-setup__only">
      <ol className="heating-setup__steps">
        {HEATING_SETUP_STEPS.map((s, i) => (
          <StepRow key={s} title={t(`heatingSetup.step.${s}`)} look={i < shown ? 'done' : i > shown ? 'waiting' : phase === 'failed' ? 'failed' : 'now'} />
        ))}
      </ol>
      {failure ? (
        <Note problem text={failure.problem ? problemText(failure.problem) : t(`heatingSetup.stepFailed.${failure.step}`)} />
      ) : (
        <p className="heating-sheet__note">{t('heatingSetup.runFoot')}</p>
      )}
    </div>
  );

  const finished = (
    <div className="heating-sheet__col heating-setup__only">
      <div className="heating-setup__done" role="status">
        <span className="heating-setup__done-check" aria-hidden="true">
          <Check size={34} strokeWidth={2.6} />
        </span>
        <p className="heating-setup__done-value">
          {t('heatingPlan.phase.eco')} · {heatingTempParts(request?.eco ?? shownEco, locale)} °C
        </p>
        <p className="heating-setup__done-text">{t('heatingSetup.doneText')}</p>
      </div>
    </div>
  );

  const button = (text: string, onClick: () => void, extra = 'btn--primary', disabled = false) => (
    <button type="button" className={`btn ${extra}`} disabled={disabled} onClick={onClick}>
      {text}
    </button>
  );
  const foot =
    phase === 'form'
      ? button(t('heatingSetup.action'), () => void setUp(), 'btn--primary heating-setup__go', !ready)
      : phase === 'failed'
        ? button(t('heatingSetup.again'), () => void setUp(), 'btn--primary heating-setup__go')
        : phase === 'done' && (
            <>
              {button(t('heatingSetup.setTimes'), onTimes, 'btn--primary heating-setup__times')}
              {button(t('heatingSetup.later'), close, 'btn--secondary')}
            </>
          );

  return (
    <Modal
      open={open}
      onClose={close}
      title={t(phase === 'done' ? 'heatingSetup.doneTitle' : 'heatingSetup.title')}
      subtitle={room.name}
      icon={<CalendarClock size={18} strokeWidth={1.75} />}
      className={`heating-sheet-panel heating-setup-panel${phase === 'form' ? ' modal-panel--wide' : ' heating-setup-panel--narrow'}`}
      swipeToClose={phase !== 'running'}
      footer={foot && <div className="heating-setup__foot">{foot}</div>}
    >
      <div className="heating-sheet heating-setup" ref={bodyRef} tabIndex={-1} data-phase={phase}>
        {phase === 'form' ? form : phase === 'done' ? finished : progress}
      </div>
    </Modal>
  );
}
