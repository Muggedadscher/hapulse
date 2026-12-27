/**
 * [fork] The ring window, built like an incoming call: the doorbell's name and "Es klingelt · 10:08" on top, the door's
 * picture (still at once, live at once on a "Wand-Display", else on a tap), round buttons below — Antworten (the
 * doorbell's quick replies, a Home Assistant `select`, Reolink), Sprechen (a camera with a speaker: live picture, sound and
 * microphone with one tap), Öffnen (the door's lock, always asks first) and
 * Schließen. Always dark (Glas: dark subtree, theme/glasAppearance.ts). In Glas a large sheet below 900 px, a dialog
 * above. Opens on every device that wants it (Settings → Klingel → "Bei Klingeln anzeigen").
 *
 * It closes by itself `autoCloseSec` after the last ring (or the last touch, or the end of the talk; never while talking). Closed that way without a touch, nobody
 * has seen the ring here: it stays in "missed" (the hint on the overview). Closed by hand or touched, the ring counts
 * as seen on this device. "Probeklingeln" (`test`) never changes what counts as seen.
 */

import { useEffect, useRef, useState } from 'react';
import { useNavigate } from 'react-router';
import { BellRing, Check, LockOpen, MessageSquareText, Mic, Video, X } from 'lucide-react';
import { TalkRings, talkNote } from '@sentinel-nvr/web/ui';
import type { TalkFailure, TalkState } from '@sentinel-nvr/web/player';
import { doorbellOpenService, formatNumber, quickReplyOptions } from '@hapulse/core';
import type { DoorbellConfig } from '@hapulse/core';
import { Modal } from '../components/ui/Modal';
import { useEntityStore } from '../stores/entityStore';
import { useDeviceStore } from '../stores/deviceStore';
import { callService } from '../ha/service';
import { nvrUsable, useNvrConfig } from '../nvr/config';
import { useCameraTalks } from '../nvr/store';
import { useNvrT } from '../nvr/ui';
import { cameraPath } from '../nvr/paths';
import { useT, useLocale } from '../i18n/useT';
import { useEntityName } from '../lib/entityName';
import { useLockAction } from '../components/security/LockConfirm';
import { lockBusy } from '../components/security/lockLogic';
import { useDoorbellDevice, useDoorbellUi } from './doorbellStore';
import { chimeUnlocked, doorbellGain, subscribeChime, unlockChime } from './chime';
import { DoorbellLive, type DoorbellLiveHandle } from './DoorbellLive';
import { wakeKiosk } from './wakeKiosk';
import './doorbell.css';

function CallButton({ icon, label, onClick, tone, disabled, pressed, name, ...rest }: {
  icon: React.ReactNode;
  label: string;
  onClick: () => void;
  tone?: 'go' | 'talk' | undefined;
  disabled?: boolean | undefined;
  pressed?: boolean | undefined;
  /** for screen readers, where the word below changes */
  name?: string | undefined;
} & Record<`data-${string}`, string>) {
  return (
    <button type="button" className={`doorbell-call__btn${tone ? ` doorbell-call__btn--${tone}` : ''}`} onClick={onClick} disabled={disabled} aria-pressed={pressed} aria-label={name} {...rest}>
      <span className="doorbell-call__disc" aria-hidden="true">{icon}</span>
      <span className="doorbell-call__btn-label">{label}</span>
    </button>
  );
}

export function DoorbellSheet({ doorbells }: { doorbells: DoorbellConfig[] }) {
  const t = useT();
  const nameOf = useEntityName();
  const locale = useLocale();
  const navigate = useNavigate();
  const ring = useDoorbellUi((s) => s.ring);
  const closeRing = useDoorbellUi((s) => s.closeRing);
  const markSeen = useDoorbellDevice((s) => s.markSeen);
  const wall = useDeviceStore((s) => s.wallDisplay);
  const cfg = useNvrConfig();
  const door = ring ? doorbells.find((d) => d.id === ring.doorbellId) : undefined;
  const reply = useEntityStore((s) => (door?.quickReplyEntity ? s.entities[door.quickReplyEntity] : undefined));
  const lock = useEntityStore((s) => (door?.lockEntity ? s.entities[door.lockEntity] : undefined));
  const lockAction = useLockAction();
  const [sent, setSent] = useState<string | null>(null);
  const [repliesOpen, setRepliesOpen] = useState(false);
  const [touched, setTouched] = useState(0);
  // "Öffnen" done in this window: the button says "Geöffnet" until the lock has left "locked" and come back (a buzzer
  // reports unlocked for a moment), or 15 s pass without it ever leaving "locked"
  const [opened, setOpened] = useState<{ at: number; left: boolean } | null>(null);
  const [unlocked, setUnlocked] = useState(chimeUnlocked);
  const seenRef = useRef(false);
  const nvrT = useNvrT();
  const live = useRef<DoorbellLiveHandle>(null);
  const [talk, setTalk] = useState<TalkState>('off');
  const [talkWhy, setTalkWhy] = useState<TalkFailure | null>(null);
  // the camera list is kept by useDoorbells: known before it rings, the row of buttons does not move under the finger
  const talks = useCameraTalks(door?.cameraId ?? null);

  useEffect(() => subscribeChime(() => setUnlocked(chimeUnlocked())), []);
  // every ring wakes a wall tablet, also one that counts up the open window
  useEffect(() => {
    if (ring?.lastAt) wakeKiosk();
  }, [ring?.doorbellId, ring?.lastAt]);
  // a new window starts unseen and without a sent message
  useEffect(() => {
    seenRef.current = false;
    setSent(null);
    setRepliesOpen(false);
    setOpened(null);
    setTalkWhy(null);
  }, [ring?.doorbellId, ring?.at]);

  const lockState = lock?.state ?? 'unavailable';
  useEffect(() => {
    if (!opened) return undefined;
    if (lockState !== 'locked') {
      if (!opened.left) setOpened({ ...opened, left: true });
      return undefined;
    }
    if (opened.left) {
      setOpened(null);
      return undefined;
    }
    const id = window.setTimeout(() => setOpened(null), Math.max(0, opened.at + 15_000 - Date.now()));
    return () => window.clearTimeout(id);
  }, [opened, lockState]);

  // the time to close counts from the end of the talk
  const talking = talk !== 'off';
  useEffect(() => {
    if (talking) return () => setTouched(Date.now());
    return undefined;
  }, [talking]);
  // close by itself after the last ring (or the last touch): then the ring stays "missed". Nobody is cut off while talking.
  useEffect(() => {
    if (!ring || !door || door.autoCloseSec <= 0 || talking) return undefined;
    const from = Math.max(ring.lastAt, touched);
    const left = from + door.autoCloseSec * 1000 - Date.now();
    const id = window.setTimeout(() => {
      if (seenRef.current && !ring.test) markSeen(ring.lastAt);
      closeRing();
    }, Math.max(0, left));
    return () => window.clearTimeout(id);
  }, [ring, door, touched, talking, closeRing, markSeen]);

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
  const time = new Intl.DateTimeFormat(locale, { hour: '2-digit', minute: '2-digit' }).format(ring.lastAt);
  const status = ring.count > 1 ? t('doorbell.ringCount', { n: formatNumber(ring.count, locale), time }) : t('doorbell.ringAt', { time });
  const camera = door.cameraId && nvrUsable(cfg) ? door.cameraId : null;
  const options = quickReplyOptions(reply);

  const sendReply = (option: string) => {
    if (!door.quickReplyEntity) return;
    touch();
    callService('select', 'select_option', { option }, { entity_id: door.quickReplyEntity })
      .then(() => setSent(option))
      .catch(() => undefined); // callService has shown Home Assistant's error
  };
  const toCamera = () => {
    if (!camera) return;
    if (!ring.test) markSeen(ring.lastAt);
    closeRing();
    navigate(cameraPath(camera));
  };

  // "Öffnen": always asks first ("Haustür öffnen?"), lock.open where the lock can open the door itself. Locking stays on
  // the security page: the call screen only opens.
  const lockMoving = lockState === 'locking' || lockState === 'unlocking' || lockState === 'opening';
  const lockUsable = !!lock && (lockState === 'locked' || lockState === 'unlocked' || lockState === 'open');
  const lockName = lock ? nameOf(lock) : (door.lockEntity ?? '');
  const lockPress = () => {
    if (!lock || !lockUsable || lockBusy(lockState)) return;
    touch();
    lockAction.request(doorbellOpenService(lock), [lock], {
      title: t('doorbell.openDoor'),
      question: t('doorbell.openQuestion', { name: lockName }),
      confirm: t('doorbell.openDoor'),
      onDone: () => setOpened({ at: Date.now(), left: false }),
    });
  };
  const canTalk = !!camera && !!cfg && talks;
  const talkPress = () => {
    touch();
    setTalkWhy(null);
    live.current?.talk(!talking);
  };
  const buttons = 1 + (options.length > 0 ? 1 : 0) + (canTalk ? 1 : 0) + (door.lockEntity ? 1 : 0);
  const lockLabel = opened ? t('doorbell.opened') : lockMoving ? t('doorbell.lockBusy') : !lockUsable ? t('doorbell.lockUnavailable') : t('doorbell.openDoor');

  return (
    <>
      <Modal open onClose={close} title={door.name} subtitle={status} className="doorbell-call" contentKey={`${ring.doorbellId}-${ring.at}`}>
        {/* any touch inside counts as seen and keeps the window open */}
        <div className="doorbell-call__body" onPointerDown={touch} onKeyDown={touch}>
          {camera && cfg && <img className="doorbell-call__glow" src={cfg.client.snapshotUrl(camera, Math.floor(ring.at / 1000), 320)} alt="" aria-hidden="true" crossOrigin="anonymous" />}
          <header className="doorbell-call__head">
            <h2 className="doorbell-call__name">{door.name}</h2>
            <p className="doorbell-call__status">{ring.test ? t('doorbell.testNote') : status}</p>
          </header>
          <div className="doorbell-call__picture">
            {camera && cfg ? (
              <DoorbellLive client={cfg.client} cameraId={camera} name={door.name} autoLive={wall} onTalk={setTalk} onTalkFail={setTalkWhy} ref={live} />
            ) : (
              <div className="doorbell-call__bell" aria-hidden="true"><BellRing size={56} strokeWidth={1.5} /></div>
            )}
            {camera && (
              <button type="button" className="doorbell-call__camera" onClick={toCamera} aria-label={t('doorbell.toCamera')}>
                <Video size={18} strokeWidth={1.75} />
              </button>
            )}
          </div>
          {!unlocked && doorbellGain(door, wall) > 0 && <p className="doorbell-call__note">{t('doorbell.soundLocked')}</p>}
          {sent && <p className="doorbell-call__note doorbell-call__note--sent" role="status">{t('doorbell.replySent', { text: sent })}</p>}
          {talkWhy && <p className="doorbell-call__note" role="status">{talkNote(talkWhy, nvrT)}</p>}
          <div className={`doorbell-call__btns${buttons > 3 ? ' doorbell-call__btns--four' : ''}`}>
            {options.length > 0 && (
              <CallButton icon={<MessageSquareText size={28} strokeWidth={1.75} />} label={t('doorbell.reply')} onClick={() => { touch(); setRepliesOpen(true); }} data-doorbell-action="reply" />
            )}
            {canTalk && (
              <CallButton
                icon={talk === 'connecting' ? <span className="nvr-mic__wait doorbell-call__wait" /> : <><Mic size={28} strokeWidth={1.75} />{talk === 'on' && <TalkRings onVoice={(cb) => live.current?.onVoice(cb)} />}</>}
                label={t(talk === 'connecting' ? 'nvr.talk.connecting' : 'nvr.talk.speak')}
                name={talk === 'connecting' ? `${t('nvr.talk.speak')}, ${t('nvr.talk.connecting')}` : t('nvr.talk.speak')}
                onClick={talkPress}
                tone="talk"
                pressed={talk === 'on'}
                data-doorbell-action="talk"
              />
            )}
            {door.lockEntity && (
              <CallButton
                icon={opened ? <Check size={28} strokeWidth={2} /> : <LockOpen size={28} strokeWidth={1.75} />}
                label={lockLabel}
                onClick={lockPress}
                tone="go"
                disabled={!opened && (!lockUsable || lockBusy(lockState))}
                data-doorbell-action="lock"
                data-lock-state={lockState}
              />
            )}
            <CallButton icon={<X size={28} strokeWidth={1.75} />} label={t('doorbell.close')} onClick={close} data-doorbell-action="close" />
          </div>
        </div>
      </Modal>
      {/* beside the call screen, not in it: a medium sheet on top, like the quick replies (a window inside a window
          would cover the call screen as a page) */}
      {lockAction.dialog}
      <Modal open={repliesOpen} onClose={() => setRepliesOpen(false)} title={t('doorbell.reply')} className="doorbell-replies">
        <ul className="doorbell-replies__list" role="list">
          {options.map((o) => (
            <li key={o}>
              <button type="button" className="doorbell-replies__row" onClick={() => { sendReply(o); setRepliesOpen(false); }}>
                <span>{o}</span>
                {sent === o && <Check size={20} strokeWidth={2} className="doorbell-replies__check" aria-label={t('doorbell.replyPlayed')} />}
              </button>
            </li>
          ))}
        </ul>
        <p className="doorbell-replies__hint">{t('doorbell.replyHint')}</p>
      </Modal>
    </>
  );
}
