/**
 * [fork] The door's picture in the ring window.
 *
 * At once Sentinel's current still (refreshed every 2 s), then the live picture through the package's
 * `PlayerController` (the same player as the camera page: WebRTC, else MSE, else MJPEG), without a timeline.
 * On a "Wand-Display" (stores/deviceStore.ts) it starts right away, otherwise a tap on the picture does: Sentinel serves at most six
 * live pictures at a time (recorded playback counts too), so phones do not take them away from the wall tablets.
 * Talking to the door (Gegensprechen): on the page "Haustür" the microphone sits on the picture (`mic`), in the ring window
 * below it (the window calls `talk` through `ref`; it also starts the live picture).
 * When Sentinel refuses (too many), the controller falls back on its own; the still keeps showing until a picture runs.
 */

import { useEffect, useId, useImperativeHandle, useRef, useState, type Ref } from 'react';
import { flushSync } from 'react-dom';
import { Play, Volume2, VolumeX } from 'lucide-react';
import { PlayerController } from '@sentinel-nvr/web/player';
import type { PlayerState, TalkFailure, TalkState } from '@sentinel-nvr/web/player';
import { TalkButton } from '@sentinel-nvr/web/ui';
import type { SentinelClient } from '@sentinel-nvr/web/api';
import { useNvrT } from '../nvr/ui';
import { useDoorbellUi } from './doorbellStore';
import { useLocale, useT } from '../i18n/useT';
import type { TKey } from '../i18n/useT';

/** Build id from vite.config.ts (`define`); undefined outside a vite build (vitest). */
declare const __HAPULSE_BUILD__: string | undefined;
const TELEMETRY_BRAND = `hapulse-doorbell-${typeof __HAPULSE_BUILD__ !== 'undefined' ? __HAPULSE_BUILD__ : 'dev'}`;
const STILL_MS = 2000;
const STILL_W = 960;

export interface DoorbellLiveHandle {
  /** Call it in the tap itself: the browser may ask for the microphone, and the sound needs the tap. */
  talk: (on: boolean) => void;
  onVoice: (cb: (voice: number) => void) => (() => void) | undefined;
}

export function DoorbellLive({ client, cameraId, name, autoLive, stamp = false, mic = false, onTalk, onTalkFail, ref }: {
  client: SentinelClient;
  cameraId: string;
  name: string;
  autoLive: boolean;
  /** the still says when it was taken ("Heute, 08:46"; the page "Haustür") */
  stamp?: boolean;
  /** the microphone button on the picture (only for a camera with a speaker) */
  mic?: boolean;
  onTalk?: (state: TalkState) => void;
  onTalkFail?: (why: TalkFailure) => void;
  ref?: Ref<DoorbellLiveHandle>;
}) {
  const t = useT();
  const nvrT = useNvrT();
  const locale = useLocale();
  const [stillAt, setStillAt] = useState<number | null>(null);
  const [live, setLive] = useState(autoLive);
  const [still, setStill] = useState(() => client.snapshotUrl(cameraId, Date.now(), STILL_W));
  const [ps, setPs] = useState<PlayerState | null>(null);
  const stage = useRef<HTMLDivElement>(null);
  const video = useRef<HTMLVideoElement>(null);
  const freeze = useRef<HTMLCanvasElement>(null);
  const img = useRef<HTMLImageElement>(null);
  const ctl = useRef<PlayerController | null>(null);
  const id = useId();
  const talkSoon = useRef(false);
  const cbs = useRef({ onTalk, onTalkFail });
  cbs.current = { onTalk, onTalkFail };

  // the still: a fresh picture every 2 s until the live picture runs
  const running = live && !!ps && ps.transport !== 'none' && ps.label !== 'loading' && ps.label !== '';
  useEffect(() => {
    if (running) return undefined;
    const id = window.setInterval(() => setStill(client.snapshotUrl(cameraId, Date.now(), STILL_W)), STILL_MS);
    return () => window.clearInterval(id);
  }, [client, cameraId, running]);

  useEffect(() => {
    if (!live || !stage.current || !video.current || !freeze.current || !img.current) return undefined;
    const c = new PlayerController(client, { onState: setPs, onClipsRefresh: async () => [], onTalkFail: (why) => cbs.current.onTalkFail?.(why), brand: TELEMETRY_BRAND, storagePrefix: 'hapulse-nvr-ar-' });
    c.attach({ video: video.current, freeze: freeze.current, img: img.current, stage: stage.current });
    c.setCamera(cameraId, name);
    c.posterFromSnapshot(client.snapshotUrl(cameraId, Date.now(), 1280));
    c.goLive();
    ctl.current = c;
    if (talkSoon.current) c.setTalk(true);
    talkSoon.current = false;
    return () => {
      c.destroy();
      ctl.current = null;
      setPs(null);
    };
  }, [client, cameraId, name, live]);

  const doTalk = (on: boolean) => {
    if (ctl.current) ctl.current.setTalk(on);
    else if (on) {
      talkSoon.current = true;
      flushSync(() => setLive(true)); // the player starts within the tap
    }
  };
  const onVoice = (cb: (voice: number) => void) => ctl.current?.onVoice(cb);
  useImperativeHandle(ref, () => ({ talk: doTalk, onVoice }));

  // one door at a time: whoever talks last goes on
  const talk = ps?.talk ?? 'off';
  const talks = talk !== 'off';
  useEffect(() => cbs.current.onTalk?.(talk), [talk]);
  useEffect(() => {
    if (!talks) return undefined;
    const ui = useDoorbellUi.getState();
    ui.setTalker(id, true);
    const off = useDoorbellUi.subscribe((s) => {
      if (s.talker !== null && s.talker !== id) ctl.current?.setTalk(false);
    });
    return () => {
      off();
      useDoorbellUi.getState().setTalker(id, false);
    };
  }, [talks, id]);

  const sound = !!ps?.sound;
  const label = ps?.label ? t(`nvr.player.${ps.label}` as TKey) : '';

  return (
    <div className="doorbell-live">
      {live ? (
        <div ref={stage} className="nvr-stage doorbell-live__stage" data-doorbell-live="on">
          <video ref={video} playsInline autoPlay muted crossOrigin="anonymous" className="nvr-stage__video" />
          <img ref={img} crossOrigin="anonymous" className="nvr-stage__video nvr-stage__img hidden" alt="" />
          <canvas ref={freeze} className="nvr-stage__video nvr-stage__freeze hidden" />
          {!running && <img className="nvr-stage__video doorbell-live__still" src={still} crossOrigin="anonymous" alt="" />}
          {running ? (
            <span className="doorbell-live__pill"><i aria-hidden="true" />{talk === 'on' ? `${t('doorbell.live')} · ${t('nvr.talk.on')}` : t('doorbell.live')}</span>
          ) : (
            label && <span className="doorbell-live__label">{label}</span>
          )}
          {mic && <TalkButton state={talk} onToggle={doTalk} onVoice={onVoice} t={nvrT} />}
          <button
            type="button"
            className="doorbell-live__sound"
            aria-pressed={sound}
            aria-label={sound ? t('doorbell.soundOff') : t('doorbell.soundOn')}
            onClick={() => ctl.current?.setSound(!sound)}
          >
            {sound ? <Volume2 size={20} strokeWidth={1.75} /> : <VolumeX size={20} strokeWidth={1.75} />}
          </button>
        </div>
      ) : (
        <button type="button" className="nvr-stage doorbell-live__stage doorbell-live__tap" onClick={() => setLive(true)} data-doorbell-live="tap">
          <img className="nvr-stage__video" src={still} crossOrigin="anonymous" alt={name} onLoad={() => setStillAt(Date.now())} />
          {stamp && stillAt !== null && (
            <span className="doorbell-live__pill doorbell-live__pill--still">
              {t('door.act.today')}, {new Intl.DateTimeFormat(locale, { hour: '2-digit', minute: '2-digit' }).format(stillAt)}
            </span>
          )}
          <span className="doorbell-live__play">
            <Play size={22} strokeWidth={1.75} />
            {t('doorbell.watchLive')}
          </span>
        </button>
      )}
    </div>
  );
}
