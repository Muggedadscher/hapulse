/**
 * [fork] An automation's window: its switch, today's runs by hour, what started them and when it ran. Beside the page from
 * 1100 px, else a sheet. No "run now": Home Assistant would skip the automation's conditions.
 */

import { useState } from 'react';
import { ChevronRight, Workflow } from 'lucide-react';
import { automationHours, automationTriggers } from '@hapulse/core';
import type { AutomationItem, AutomationRun } from '@hapulse/core';
import { useLocale, useT } from '../../i18n/useT';
import { GreyRows } from '../glas/Grey';
import { HourBars } from '../glas/HourBars';
import { waits } from '../glas/waits';
import { Modal } from '../ui/Modal';
import { AutomationSwitch } from './AutomationSwitch';
import { groupText, hourMarks, hourRangeText, secondsText, whenText } from './automationText';
import { useTrigger } from './useTrigger';

/** Runs in the window until "Alle" is tapped. */
const FEW = 5;

interface AutomationWindowProps {
  item: AutomationItem;
  room: string | undefined;
  /** today's, newest first */
  runs: AutomationRun[];
  /** today's runs are still on their way */
  blank: boolean;
  /** today's runs could not be read */
  failed: boolean;
  now: number;
  /** counts up when a row is tapped */
  request: number;
  onClose: () => void;
}

export function AutomationWindow({ item, room, runs, blank, failed, now, request, onClose }: AutomationWindowProps) {
  const t = useT();
  // it ran today: then the bars and what started it are still to come
  const coming = blank && item.lastRun !== null && new Date(item.lastRun).toDateString() === new Date(now).toDateString();
  return (
    <Modal
      open
      onClose={onClose}
      title={item.name}
      subtitle={[room, groupText(item.category, t)].filter(Boolean).join(' · ')}
      lead={<span className="g-auto-window__symbol" aria-hidden="true"><Workflow size={22} strokeWidth={1.75} /></span>}
      presentation="inspector"
      requestKey={request}
      contentKey={item.id}
    >
      <div className="g-auto-window">
        <div className="g-auto-window__switch">
          <span data-off={item.state === 'unavailable' || undefined}>
            {t(item.state === 'unavailable' ? 'entityState.unavailable' : 'automations.window.active')}
          </span>
          <AutomationSwitch item={item} />
        </div>
        {coming && <Coming />}
        {/* another automation starts without a chosen hour */}
        {runs.length > 0 && <Today key={`day ${item.id}`} runs={runs} />}
        {runs.length > 0 && <Triggers runs={runs} />}
        <Runs key={`runs ${item.id}`} item={item} runs={runs} failed={failed} now={now} />
      </div>
    </Modal>
  );
}

/** The places of today's bars and of what started the runs. */
function Coming() {
  const t = useT();
  const marks = hourMarks(t, useLocale());
  return (
    <>
      <section>
        <div className="g-list-head">
          <h3>{t('entityDetail.today')}</h3>
          <span {...waits(true)}>{t('automations.day.times', { count: 8 })}</span>
        </div>
        <div className="g-auto-window__card" data-inset>
          <HourBars blank values={automationHours([])} selected={null} onSelect={() => undefined} marks={marks.at} end={marks.end} height={72}
            label={t('automations.day.chartAria')} valueText={t('common.loading')} />
        </div>
      </section>
      <section>
        <div className="g-list-head"><h3>{t('automations.window.triggers')}</h3></div>
        <div className="g-auto-window__card"><GreyRows count={1} height={60} sub bare /></div>
      </section>
    </>
  );
}

function Today({ runs }: { runs: AutomationRun[] }) {
  const t = useT();
  const locale = useLocale();
  const [hour, setHour] = useState<number | null>(null);
  const hours = automationHours(runs);
  const title = hour === null ? t('entityDetail.today') : hourRangeText(hour, t, locale);
  const count = t('automations.day.times', { count: hour === null ? runs.length : hours[hour]! });
  const marks = hourMarks(t, locale);
  return (
    <section>
      <div className="g-list-head">
        <h3>{title}</h3>
        <span>{count}</span>
      </div>
      <div className="g-auto-window__card" data-inset>
        <HourBars values={hours} selected={hour} onSelect={setHour} marks={marks.at} end={marks.end} height={72}
          label={t('automations.day.chartAria')} valueText={`${title}, ${count}`} />
      </div>
    </section>
  );
}

/** What started today's runs, with bars relative to the most frequent. */
function Triggers({ runs }: { runs: AutomationRun[] }) {
  const t = useT();
  const triggerOf = useTrigger();
  const found = automationTriggers(runs);
  const most = found[0]?.count;
  if (!most) return null;
  return (
    <section>
      <div className="g-list-head"><h3>{t('automations.window.triggers')}</h3></div>
      <ul className="g-auto-window__card">
        {found.map(({ trigger, count }) => {
          const { icon, text } = triggerOf(trigger);
          return (
            <li key={trigger} className="g-auto-trigger">
              <span className="g-auto-trigger__icon" aria-hidden="true">{icon}</span>
              <span className="g-auto-trigger__name">
                {text}
                <span className="g-auto-trigger__bar" aria-hidden="true"><span style={{ width: `${(count / most) * 100}%` }} /></span>
              </span>
              <span className="g-auto-trigger__count">{t('automations.day.times', { count })}</span>
            </li>
          );
        })}
      </ul>
    </section>
  );
}

/** The last runs of today; without one the time of the last run Home Assistant remembers. */
function Runs({ item, runs, failed, now }: { item: AutomationItem; runs: AutomationRun[]; failed: boolean; now: number }) {
  const t = useT();
  const locale = useLocale();
  const triggerOf = useTrigger();
  const [all, setAll] = useState(false);
  return (
    <section>
      <div className="g-list-head">
        <h3>{t('automations.window.runs')}</h3>
        {runs.length > FEW && !all && (
          <button type="button" className="g-card-head__link" onClick={() => setAll(true)}>
            {t('automations.activity.all')}
            <ChevronRight size={16} strokeWidth={2.25} aria-hidden="true" />
          </button>
        )}
      </div>
      <ul className="g-auto-window__card">
        {runs.length === 0 && <li className="g-auto-run">{whenText(item.lastRun, now, t, locale)}</li>}
        {(all ? runs : runs.slice(0, FEW)).map((run) => (
          <li key={run.when} className="g-auto-run">
            <span>{triggerOf(run.trigger).text ?? t('automations.window.runs')}</span>
            <time>{secondsText(run.when, locale)}</time>
          </li>
        ))}
      </ul>
      {failed && <p className="g-auto-window__note">{t('entityDetail.historyFailed')}</p>}
    </section>
  );
}
