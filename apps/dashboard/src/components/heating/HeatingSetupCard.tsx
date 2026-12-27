/**
 * [fork] "Heizplan einrichten" in a room's "Klima", for admins, while the room has a thermostat but no plan
 * (useHeatingSetupRoom), as in the app. "Einrichten" opens the window (HeatingSetupSheet); "Nicht nötig" puts the label
 * "Ohne Heizplan" on the room's thermostats, the card then stays small with "Doch einrichten". After a setup the room
 * has its plan and the plan card takes this place; the window stays for its end, and "Zeiten einstellen" opens the
 * times of the new plan.
 */

import { useEffect, useState } from 'react';
import { CalendarClock } from 'lucide-react';
import type { HeatingSetupRoom } from '@hapulse/core';
import { Card } from '../ui/Card';
import { useT } from '../../i18n/useT';
import { setHeatingSetupSkipped } from '../../ha/heatingSetup';
import { useToastStore } from '../../stores/toastStore';
import { useHeatingPlan } from './useHeatingPlan';
import { useHeatingSetupRoom } from './useHeatingSetup';
import { HeatingSetupSheet } from './HeatingSetupSheet';
import { HeatingTimesPage } from './HeatingTimesPage';
import { heatingTimesDraft } from './heatingTimes';
import type { HeatingTimesDraft } from './heatingTimes';
import './heating.css';

interface HeatingSetupCardProps {
  areaId: string;
  roomEntityIds: readonly string[];
}

/** The times of the plan just made, as soon as its schedule has been read. */
function NewPlanTimes({ areaId, roomEntityIds, open, onClose }: HeatingSetupCardProps & { open: boolean; onClose: () => void }) {
  const view = useHeatingPlan(areaId, roomEntityIds);
  const week = view?.week ?? null;
  const [start, setStart] = useState<HeatingTimesDraft | null>(null);
  useEffect(() => {
    if (week) setStart((s) => s ?? heatingTimesDraft(week, null));
  }, [week]);
  if (!view || !start) return null;
  return (
    <HeatingTimesPage
      open={open}
      scheduleId={view.plan.schedule ?? ''}
      week={week}
      start={start}
      returnFocus={() => document.querySelector<HTMLElement>('.heating-card__open')}
      onSaved={view.adoptWeek}
      onClose={onClose}
    />
  );
}

export function HeatingSetupCard({ areaId, roomEntityIds }: HeatingSetupCardProps) {
  const t = useT();
  const found = useHeatingSetupRoom(areaId);
  // the window keeps its room while the room gets its plan
  const [sheet, setSheet] = useState<{ key: number; open: boolean; room: HeatingSetupRoom } | null>(null);
  const [times, setTimes] = useState<'open' | 'closed' | null>(null);
  const [busy, setBusy] = useState(false);

  const skip = async (on: boolean) => {
    if (!found || busy) return;
    setBusy(true);
    try {
      await setHeatingSetupSkipped(found.thermostats, on);
    } catch (err) {
      console.warn('[HAPulse] heating setup: label failed:', err);
      useToastStore.getState().push('energy.battery.notSaved');
    } finally {
      setBusy(false);
    }
  };

  const openSheet = () => {
    setTimes(null);
    if (found) setSheet((s) => ({ key: (s?.key ?? 0) + 1, open: true, room: found }));
  };
  const closeSheet = () => setSheet((s) => (s ? { ...s, open: false } : s));

  const button = (text: string, onClick: () => void, look: string) => (
    <button type="button" className={`btn ${look}`} disabled={busy} onClick={onClick}>
      {text}
    </button>
  );

  // the windows keep their place in the tree when the card goes: the end of a setup must not start afresh
  return (
    <>
      {found && (
        <Card className={`heating-card heating-setup-card${found.skipped ? ' heating-setup-card--skipped' : ''}`}>
          <div className="heating-card__head">
            <div className="icon-chip heating-card__chip" aria-hidden="true">
              <CalendarClock size={20} strokeWidth={1.75} />
            </div>
            <div className="heating-card__titles">
              <div className="heating-card__name">{t(found.skipped ? 'heatingSetup.skippedTitle' : 'heatingSetup.title')}</div>
              <div className="heating-card__status">{t(found.skipped ? 'heatingSetup.skippedText' : 'heatingSetup.cardText')}</div>
              <div className="heating-setup-card__actions">
                {found.skipped ? (
                  button(t('heatingSetup.unskip'), () => void skip(false), 'btn--secondary heating-setup-card__unskip')
                ) : (
                  <>
                    {button(t('heatingSetup.action'), openSheet, 'btn--primary')}
                    {button(t('heatingSetup.notNeeded'), () => void skip(true), 'btn--secondary')}
                  </>
                )}
              </div>
            </div>
          </div>
        </Card>
      )}
      {sheet && (
        <HeatingSetupSheet
          key={sheet.key}
          open={sheet.open}
          room={sheet.room}
          roomEntityIds={roomEntityIds}
          onClose={closeSheet}
          onTimes={() => {
            closeSheet();
            setTimes('open');
          }}
        />
      )}
      {times && <NewPlanTimes areaId={areaId} roomEntityIds={roomEntityIds} open={times === 'open'} onClose={() => setTimes('closed')} />}
    </>
  );
}
