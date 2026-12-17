/**
 * [fork] The ring window: "Es klingelt an der Haustür" with the door's picture (still at once, live on a tap or at
 * once on a wall tablet), the quick-reply messages of the doorbell (a Home Assistant `select`, Reolink) and the way
 * to the camera page. Opens on every device that wants it (Settings → Klingel → "Fenster öffnen").
 *
 * It closes by itself `autoCloseSec` after the last ring (or the last touch). Closed that way without a touch, nobody
 * has seen the ring here: it stays in "missed" (the hint on the overview). Closed by hand or touched, the ring counts
 * as seen on this device. "Probeklingeln" (`test`) never changes what counts as seen.
 */

import { useEffect, useRef, useState } from 'react';
import { useNavigate } from 'react-router';
import { BellRing, Lock, LockOpen, MessageSquare, Video } from 'lucide-react';
import { doorbellName, formatNumber, quickReplyOptions } from '@hapulse/core';
import type { DoorbellConfig } from '@hapulse/core';
import { Modal } from '../components/ui/Modal';
import { useEntityStore } from '../stores/entityStore';
import { callService } from '../ha/service';
import { nvrUsable, useNvrConfig } from '../nvr/config';
import { cameraPath } from '../nvr/paths';
import { useT, useLocale } from '../i18n/useT';
import { useDoorbellDevice, useDoorbellUi } from './doorbellStore';
import { chimeUnlocked, subscribeChime, unlockChime } from './chime';
import { DoorbellLive } from './DoorbellLive';
import { useLockAction } from '../components/security/LockConfirm';
import { lockBusy } from '../components/security/lockLogic';
import './doorbell.css';

export function DoorbellSheet({ doorbells }: { doorbells: DoorbellConfig[] }) {
  const t = useT();
  const locale = useLocale();
  const navigate = useNavigate();
  const ring = useDoorbellUi((s) => s.ring);
  const closeRing = useDoorbellUi((s) => s.closeRing);
  const markSeen = useDoorbellDevice((s) => s.markSeen);
  const liveMode = useDoorbellDevice((s) => s.live);
  const soundOn = useDoorbellDevice((s) => s.sound);
  const cfg = useNvrConfig();
  const door = ring ? doorbells.find((d) => d.id === ring.doorbellId) : undefined;
  const entity = useEntityStore((s) => (door ? s.entities[door.entityId] : undefined));
  const reply = useEntityStore((s) => (door?.quickReplyEntity ? s.entities[door.quickReplyEntity] : undefined));
  const lock = useEntityStore((s) => (door?.lockEntity ? s.entities[door.lockEntity] : undefined));
  const lockAction = useLockAction();
  const [sent, setSent] = useState<string | null>(null);
  const [touched, setTouched] = useState(0);
  const [unlocked, setUnlocked] = useState(chimeUnlocked);
  const seenRef = useRef(false);

  useEffect(() => subscribeChime(() => setUnlocked(chimeUnlocked())), []);
  // a new window starts unseen and without a sent message
  useEffect(() => {
    seenRef.current = false;
    setSent(null);
  }, [ring?.doorbellId, ring?.at]);

  // close by itself after the last ring (or the last touch): then the ring stays "missed"
  useEffect(() => {
    if (!ring || !door || door.autoCloseSec <= 0) return undefined;
    const from = Math.max(ring.lastAt, touched);
    const left = from + door.autoCloseSec * 1000 - Date.now();
    const id = window.setTimeout(() => {
      if (seenRef.current && !ring.test) markSeen(ring.lastAt);
      closeRing();
    }, Math.max(0, left));
    return () => window.clearTimeout(id);
  }, [ring, door, touched, closeRing, markSeen]);

  if (!ring || !door) return null;

  const touch = () => {
    if (!ring.test) seenRef.current = true;
    setTouched(Date.now());
    unlockChime();
  };
  const close = () => {
    if (!ring.test) markSeen(ring.lastAt);
    closeRing();
  };
  const name = doorbellName(door, entity);
  const time = new Intl.DateTimeFormat(locale, { hour: '2-digit', minute: '2-digit' }).format(ring.lastAt);
  const subtitle = ring.count > 1 ? t('doorbell.ringCount', { n: formatNumber(ring.count, locale), time }) : t('doorbell.ringAt', { time });
  const camera = door.cameraId && nvrUsable(cfg) ? door.cameraId : null;
  const options = quickReplyOptions(reply);

  const sendReply = (option: string) => {
    if (!door.quickReplyEntity) return;
    touch();
    callService('select', 'select_option', { option }, { entity_id: door.quickReplyEntity })
      .then(() => setSent(option))
      .catch(() => undefined); // callService has shown Home Assistant's error
  };
  // "Tür öffnen": unlocking always asks first (useLockAction, as everywhere in HAPulse); an open door can be locked
  const lockState = lock?.state ?? 'unavailable';
  const lockLocked = lockState === 'locked';
  const lockUsable = !!lock && (lockLocked || lockState === 'unlocked' || lockState === 'open');
  const lockMoving = lockState === 'locking' || lockState === 'unlocking' || lockState === 'opening';
  const lockPress = () => {
    if (!lock || !lockUsable || lockBusy(lockState)) return;
    touch();
    lockAction.request(lockLocked ? 'unlock' : 'lock', [lock]);
  };
  const toCamera = () => {
    if (!camera) return;
    if (!ring.test) markSeen(ring.lastAt);
    closeRing();
    navigate(cameraPath(camera));
  };

  return (
    <Modal
      open
      onClose={close}
      title={t('doorbell.ringTitle', { name })}
      subtitle={subtitle}
      icon={<BellRing size={18} strokeWidth={1.75} />}
      className="doorbell-sheet"
      contentKey={`${ring.doorbellId}-${ring.at}`}
      footer={(
        <div className="doorbell-sheet__actions">
          {camera && (
            <button type="button" className="btn btn--ghost" onClick={toCamera}>
              <Video size={16} strokeWidth={1.75} />{t('doorbell.toCamera')}
            </button>
          )}
          <button type="button" className="btn btn--primary" onClick={close}>{t('doorbell.close')}</button>
        </div>
      )}
    >
      {/* any touch inside counts as seen and keeps the window open */}
      <div className="doorbell-sheet__body" onPointerDown={touch} onKeyDown={touch}>
        {ring.test && <p className="doorbell-sheet__note">{t('doorbell.testNote')}</p>}
        {camera && cfg ? (
          <DoorbellLive client={cfg.client} cameraId={camera} name={name} autoLive={liveMode === 'auto'} />
        ) : (
          <div className="doorbell-sheet__bell" aria-hidden="true"><BellRing size={48} strokeWidth={1.5} /></div>
        )}
        {soundOn && !unlocked && <p className="doorbell-sheet__note">{t('doorbell.soundLocked')}</p>}
        {door.lockEntity && (
          <button
            type="button"
            className={`btn doorbell-sheet__lock ${lockLocked ? 'btn--primary' : 'btn--ghost'}`}
            onClick={lockPress}
            disabled={!lockUsable || lockBusy(lockState)}
            data-doorbell-lock={lockState}
          >
            {lockLocked ? <LockOpen size={18} strokeWidth={1.75} /> : <Lock size={18} strokeWidth={1.75} />}
            {lockMoving ? t('doorbell.lockBusy') : !lockUsable ? t('doorbell.lockUnavailable') : lockLocked ? t('doorbell.openDoor') : t('doorbell.lockDoor')}
          </button>
        )}
        {lockAction.dialog}
        {options.length > 0 && (
          <div className="doorbell-sheet__replies" role="group" aria-label={t('doorbell.quickReply')}>
            <span className="doorbell-sheet__replies-label">
              <MessageSquare size={14} strokeWidth={1.75} />{t('doorbell.quickReply')}
            </span>
            <div className="doorbell-sheet__chips">
              {options.map((o) => (
                <button
                  key={o}
                  type="button"
                  className={`doorbell-chip${sent === o ? ' doorbell-chip--sent' : ''}`}
                  onClick={() => sendReply(o)}
                >
                  {o}
                </button>
              ))}
            </div>
            {sent && <p className="doorbell-sheet__sent" role="status">{t('doorbell.replySent', { text: sent })}</p>}
          </div>
        )}
      </div>
    </Modal>
  );
}
