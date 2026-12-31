/**
 * [fork] An alarm panel as in the native app (`AlarmPanelCard.swift`): its modes as one list (symbol, name, a tick at the
 * one that is on), the same in the window behind the alarm chip and on the security page. The row that stands out glides
 * along: grey while disarmed, green while armed; as long as the panel arms, waits for the code or has gone off, disarming
 * is the one prominent row. Above the list the state, where nothing else says it. Looks in styles/glas/alarm.css.
 */

import { useCallback, useLayoutEffect, useRef, useState } from 'react';
import ReactDOM from 'react-dom';
import {
  Check, Delete, House, LogOut, Luggage, Moon, Shield, ShieldAlert, ShieldCheck, ShieldOff, type LucideIcon,
} from 'lucide-react';
import { callService } from '../../ha/service';
import { useT, useStateLabel } from '../../i18n/useT';
import { useEntityName } from '../../lib/entityName'; // [fork]
import type { TKey } from '../../i18n/useT';
import { Card } from '../ui/Card';
import type { HassEntity } from '@hapulse/core';
import { useEntityStore } from '../../stores/entityStore';
import {
  ALARM_TARGET, alarmRefused, alarmTone, isAlarmActionDisabled, isAlarmActionSupported, markedAlarmAction, type AlarmAction,
} from './alarmLogic';
import { Modal } from '../ui/Modal'; // [fork] Glas: the keypad is a window (docs/glas/PLAN-ETAPPE-3.md K56)
import { shake } from '../glas/sheet/shake'; // [fork]
import { play, reducedMotion, spring } from '../glas/sheet/sheetMotion';
import './AlarmPanelCard.css';

const ACTIONS: { id: AlarmAction; labelKey: TKey; className: string; icon: LucideIcon }[] = [
  { id: 'arm_home', labelKey: 'security.alarmPanel.action.armHome', className: 'alarm-btn--home', icon: House },
  { id: 'arm_away', labelKey: 'security.alarmPanel.action.armAway', className: 'alarm-btn--away', icon: LogOut },
  { id: 'arm_night', labelKey: 'security.alarmPanel.action.armNight', className: 'alarm-btn--night', icon: Moon },
  { id: 'arm_vacation', labelKey: 'security.alarmPanel.action.vacation', className: 'alarm-btn--vacation', icon: Luggage },
  { id: 'disarm', labelKey: 'security.alarmPanel.action.disarm', className: 'alarm-btn--disarm', icon: ShieldOff },
];

// ---------------------------------------------------------------------------
// Numpad modal
// ---------------------------------------------------------------------------

interface NumpadModalProps {
  actionLabel: string;
  /** the panel the code is for */
  name: string;
  /** [fork] resolves true when HA accepted the code; on false the pad stays open and clears */
  onConfirm: (code: string) => Promise<boolean>;
  onCancel: () => void;
}

function NumpadModal({ actionLabel, name, onConfirm, onCancel }: NumpadModalProps) {
  const t = useT();
  const [digits, setDigits] = useState('');
  const [sending, setSending] = useState(false);
  const dotsRef = useRef<HTMLDivElement>(null); // [fork] Glas: a wrong code shakes the dots

  const addDigit = useCallback((d: string) => {
    setDigits((prev) => (prev.length >= 8 ? prev : prev + d));
  }, []);

  const removeDigit = useCallback(() => {
    setDigits((prev) => prev.slice(0, -1));
  }, []);

  const confirm = useCallback(() => {
    if (digits.length === 0 || sending) return;
    setSending(true);
    void onConfirm(digits).then((ok) => {
      // accepted → the parent closes the pad; rejected (wrong code) → stay open, start over
      if (!ok) {
        setDigits('');
        setSending(false);
        shake(dotsRef.current); // [fork] Glas only
      }
    });
  }, [digits, onConfirm, sending]);

  const KEYS = ['1','2','3','4','5','6','7','8','9'];

  // [fork] the pad's content, the same in both styles
  const pad = (
    <>{/* [fork] */}
        <p className="numpad-modal__subtitle">{t('security.alarmPanel.numpad.subtitle')}</p>

        {/* Pin dots display */}
        <div
          className="numpad-modal__display"
          aria-label={t('security.alarmPanel.numpad.digitsEntered', { count: digits.length })}
          ref={dotsRef} // [fork]
        >
          {Array.from({ length: Math.max(4, digits.length) }, (_, i) => (
            <span
              key={i}
              className={`numpad-modal__dot${i < digits.length ? ' numpad-modal__dot--filled' : ''}`}
            />
          ))}
        </div>

        {/* Grid: 1–9, backspace, 0, confirm */}
        <div className="numpad-modal__grid">
          {KEYS.map((d) => (
            <button
              key={d}
              type="button"
              className="numpad-key"
              onClick={() => addDigit(d)}
            >
              {d}
            </button>
          ))}
          <button
            type="button"
            className="numpad-key numpad-key--action"
            onClick={removeDigit}
            aria-label={t('security.alarmPanel.numpad.backspace')}
            disabled={digits.length === 0}
          >
            <Delete size={18} strokeWidth={1.75} />
          </button>
          <button
            type="button"
            className="numpad-key"
            onClick={() => addDigit('0')}
          >
            0
          </button>
          <button
            type="button"
            className="numpad-key numpad-key--confirm"
            onClick={confirm}
            aria-label={t('security.alarmPanel.numpad.confirm')}
            disabled={digits.length === 0 || sending}
          >
            ✓
          </button>
        </div>

        <button type="button" className="numpad-modal__cancel" onClick={onCancel}>
          {t('security.alarmPanel.numpad.cancel')}
        </button>
    </> // [fork]
  );

  // [fork] Glas: a window with the action as its title — a page in the alarm window, elsewhere a sheet of its own,
  // with Esc and focus; it never closes by dragging (K51, K56)
  return (
    <Modal open onClose={onCancel} title={actionLabel} subtitle={name} swipeToClose={false}>
      <div className="numpad-modal">{pad}</div>
    </Modal>
  );
}

// ---------------------------------------------------------------------------
// The panel
// ---------------------------------------------------------------------------

function StateIcon({ state }: { state: string }) {
  const tone = alarmTone(state);
  const Icon = tone === 'triggered' ? ShieldAlert : tone === 'armed' ? ShieldCheck : state === 'disarmed' ? ShieldOff : Shield;
  return <Icon strokeWidth={1.5} aria-hidden="true" />;
}

interface AlarmPanelCardProps {
  entity: HassEntity;
  /** `alone`: the window's only panel, a big shield with the state below it; `named`: one of several in the window;
   *  `page`: a card of the security page, whose tafel has the state */
  place: 'alone' | 'named' | 'page';
  /** The page has several panels and shows the most severe one: its name becomes the title. */
  several?: boolean;
}

export function AlarmPanelCard({ entity, place, several = false }: AlarmPanelCardProps) {
  const t = useT();
  const nameOf = useEntityName();
  const sl = useStateLabel();
  const { state } = entity;
  const name = nameOf(entity, t('security.alarmPanel.fallbackName'));
  const words = sl('alarm_control_panel', state);
  const tone = alarmTone(state);
  const actions = ACTIONS.filter((a) => isAlarmActionSupported(a.id, entity.attributes['supported_features']));
  const marked = markedAlarmAction(state, actions.map((a) => a.id));

  // the pad remembers WHICH panel it was opened for: the page may show another (more severe) panel in this card
  // meanwhile, and the code must not go there
  const [pad, setPad] = useState<{ action: AlarmAction; labelKey: TKey; entityId: string; name: string } | null>(null);
  // the call without a code that is on its way: a quick second tap must not send it twice
  const running = useRef<string | null>(null);

  function choose(action: AlarmAction, labelKey: TKey) {
    const entityId = entity.entity_id;
    if (entity.attributes['code_format']) {
      setPad((open) => open ?? { action, labelKey, entityId, name });
      return;
    }
    const call = `${entityId} ${action}`;
    if (running.current === call) return;
    running.current = call;
    // a failure is shown as a toast by callService
    void callService('alarm_control_panel', `alarm_${action}`, {}, { entity_id: entityId }).catch(() => {}).finally(() => {
      if (running.current === call) running.current = null;
    });
  }

  /** false = Home Assistant refused the code: the pad starts over */
  async function confirm(code: string): Promise<boolean> {
    if (!pad) return false;
    const now = useEntityStore.getState().entities[pad.entityId]?.state;
    // someone else switched the panel meanwhile: a mode it cannot take any more is not sent
    if (now !== undefined && !isAlarmActionDisabled(now, pad.action, ALARM_TARGET[pad.action])) {
      try {
        await callService('alarm_control_panel', `alarm_${pad.action}`, { code }, { entity_id: pad.entityId });
      } catch (e) {
        // without an answer the alarm may have switched: the pad closes and the state shows what happened
        if (alarmRefused(e)) return false;
      }
    }
    setPad(null);
    return true;
  }

  const list = (
    <AlarmModes
      actions={actions}
      marked={marked}
      state={state}
      onChoose={choose}
      label={place === 'page' ? undefined : name}
      spread={place === 'page'}
    />
  );

  return (
    <>
      {place === 'page' ? (
        <Card className="alarm-panel-card">
          <div className="alarm-panel-card__header">
            <div className="alarm-panel-card__title-row">
              <span className="alarm-panel-card__icon-chip"><Shield size={18} strokeWidth={2} aria-hidden="true" /></span>
              <span className="alarm-panel-card__title">{several ? name : t('home.chipmodals.alarm.title')}</span>
              {/* the tick says the state; what has none is said here, too, should the tafel be hidden */}
              {ALARM_TARGET[marked ?? 'disarm'] !== state && (
                <span className="alarm-panel-card__count" data-tone={tone}>{words}</span>
              )}
            </div>
          </div>
          {list}
        </Card>
      ) : (
        <section className="alarm-panel" data-place={place}>
          <div className="alarm-panel__head" data-tone={tone}>
            <span className="alarm-panel__shield"><StateIcon key={tone === 'calm' ? state : tone} state={state} /></span>
            <div>
              {place === 'named' && <h3 className="alarm-panel__name">{name}</h3>}
              <p className="alarm-panel__state">{words}</p>
            </div>
          </div>
          {list}
        </section>
      )}

      {pad && ReactDOM.createPortal(
        <NumpadModal actionLabel={t(pad.labelKey)} name={pad.name} onConfirm={confirm} onCancel={() => setPad(null)} />,
        document.body
      )}
    </>
  );
}

interface AlarmModesProps {
  actions: typeof ACTIONS;
  marked: AlarmAction | undefined;
  state: string;
  onChoose: (action: AlarmAction, labelKey: TKey) => void;
  label: string | undefined;
  /** its rows get a little more room so that the page's columns end on one line (useLevelGrid) */
  spread: boolean;
}

function AlarmModes({ actions, marked, state, onChoose, label, spread }: AlarmModesProps) {
  const t = useT();
  const mark = useRef<HTMLSpanElement>(null);
  const last = useRef<number | null>(null);

  // the ground of the row that stands out glides over from the row before
  useLayoutEffect(() => {
    const top = mark.current?.parentElement?.offsetTop ?? null;
    const from = last.current;
    last.current = top;
    if (!mark.current || top === null || from === null || from === top || reducedMotion()) return;
    play(mark.current, [{ transform: `translateY(${from - top}px)` }, { transform: 'none' }], { duration: 400, easing: spring('snappy') });
  }, [marked]);

  return (
    <div className="alarm-list" data-level={spread ? 'spread' : undefined} role="group" aria-label={label ?? t('home.chipmodals.alarm.title')}>
      {actions.map(({ id, labelKey, className, icon: Icon }) => {
        const active = state === ALARM_TARGET[id];
        return (
          <button
            key={id}
            type="button"
            className={`alarm-btn ${className}${active ? ' alarm-btn--active' : ''}`}
            data-marked={id !== marked ? undefined : !active ? 'urged' : id === 'disarm' ? 'calm' : 'armed'}
            disabled={isAlarmActionDisabled(state, id, ALARM_TARGET[id])}
            aria-pressed={active}
            onClick={() => onChoose(id, labelKey)}
          >
            {id === marked && <span ref={mark} className="alarm-btn__mark" aria-hidden="true" />}
            <Icon size={22} strokeWidth={1.75} aria-hidden="true" />
            <span className="alarm-btn__label">{t(labelKey)}</span>
            {active && <Check size={20} strokeWidth={2.25} aria-hidden="true" />}
          </button>
        );
      })}
    </div>
  );
}
