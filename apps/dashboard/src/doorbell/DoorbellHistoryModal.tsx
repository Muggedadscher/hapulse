/**
 * [fork] "Es hat geklingelt": every ring of the last days (Home Assistant's history, 10 days) and of this session,
 * newest first, by day. Rings not seen on this device are marked. A row with a camera opens the recording at that
 * moment (Sentinel camera page with `?at=`). Opened from the hint on the overview and from Settings → Klingel;
 * closing it counts all rings as seen on this device.
 */

import { useEffect, useMemo, useState } from 'react';
import { useNavigate } from 'react-router';
import { Bell, ChevronRight } from 'lucide-react';
import type { DoorbellConfig } from '@hapulse/core';
import { Modal } from '../components/ui/Modal';
import { EmptyState } from '../components/ui/EmptyState';
import { useEntityStore } from '../stores/entityStore';
import { nvrUsable, useNvrConfig } from '../nvr/config';
import { cameraPath } from '../nvr/paths';
import { useT, useLocale } from '../i18n/useT';
import { useDoorbellDevice, useDoorbellUi } from './doorbellStore';
import { useAllRings } from './useDoorbells';
import { doorbellName } from '@hapulse/core';
import './doorbell.css';

/** A recording starts a few seconds before the ring (the visitor walks up). */
const LEAD_MS = 10_000;

export function DoorbellHistoryModal({ doorbells }: { doorbells: DoorbellConfig[] }) {
  const t = useT();
  const locale = useLocale();
  const navigate = useNavigate();
  const open = useDoorbellUi((s) => s.historyOpen);
  const setOpen = useDoorbellUi((s) => s.setHistoryOpen);
  const seenAt = useDoorbellDevice((s) => s.seenAt);
  const markSeen = useDoorbellDevice((s) => s.markSeen);
  const entities = useEntityStore((s) => s.entities);
  const cfg = useNvrConfig();
  const rings = useAllRings(doorbells);
  // the marks stay while the window is open, the rings count as seen when it closes
  const [seenWhenOpened, setSeenWhenOpened] = useState(seenAt);
  useEffect(() => { if (open) setSeenWhenOpened(useDoorbellDevice.getState().seenAt); }, [open]);

  const days = useMemo(() => {
    const dayFmt = new Intl.DateTimeFormat(locale, { weekday: 'long', day: 'numeric', month: 'long' });
    const out: { key: string; label: string; rows: typeof rings }[] = [];
    for (const r of rings) {
      const label = dayFmt.format(r.at);
      const last = out[out.length - 1];
      if (last && last.key === label) last.rows.push(r);
      else out.push({ key: label, label, rows: [r] });
    }
    return out;
  }, [rings, locale]);

  const close = () => {
    markSeen();
    setOpen(false);
  };
  const timeFmt = new Intl.DateTimeFormat(locale, { hour: '2-digit', minute: '2-digit' });
  const usable = nvrUsable(cfg);

  return (
    <Modal open={open} onClose={close} title={t('doorbell.historyTitle')} icon={<Bell size={18} strokeWidth={1.75} />}>
      {rings.length === 0 ? (
        <EmptyState icon={<Bell size={28} strokeWidth={1.5} />} title={t('doorbell.historyEmpty')} />
      ) : (
        <div className="doorbell-history">
          {days.map((d) => (
            <section key={d.key} className="doorbell-history__day">
              <h3 className="doorbell-history__date">{d.label}</h3>
              <ul className="doorbell-history__list">
                {d.rows.map((r) => {
                  const name = doorbellName(r.doorbell, entities[r.doorbell.entityId]);
                  const missed = r.at > seenWhenOpened;
                  const cam = usable && r.doorbell.cameraId ? r.doorbell.cameraId : null;
                  const body = (
                    <>
                      <span className={`doorbell-history__dot${missed ? ' doorbell-history__dot--new' : ''}`} aria-hidden="true" />
                      <span className="doorbell-history__time">{timeFmt.format(r.at)}</span>
                      <span className="doorbell-history__name">
                        {name}
                        {missed && <span className="doorbell-history__new">{t('doorbell.missedTag')}</span>}
                      </span>
                      {cam && <ChevronRight size={16} strokeWidth={1.75} className="doorbell-history__go" aria-hidden="true" />}
                    </>
                  );
                  return (
                    <li key={`${r.doorbell.id}-${r.at}`}>
                      {cam ? (
                        <button
                          type="button"
                          className="doorbell-history__row"
                          aria-label={t('doorbell.historyOpenAria', { name, time: timeFmt.format(r.at) })}
                          onClick={() => {
                            close();
                            navigate(cameraPath(cam, r.at - LEAD_MS));
                          }}
                        >
                          {body}
                        </button>
                      ) : (
                        <div className="doorbell-history__row">{body}</div>
                      )}
                    </li>
                  );
                })}
              </ul>
            </section>
          ))}
        </div>
      )}
    </Modal>
  );
}
