/**
 * [fork] The door's picture in the ring window.
 *
 * At once Sentinel's current still (refreshed every 2 s), then the live picture through the package's
 * `PlayerController` (the same player as the camera page: WebRTC, else MSE, else MJPEG), without a timeline.
 * On a "Wand-Display" (stores/deviceStore.ts) it starts right away, otherwise a tap on the picture does: Sentinel serves at most six
 * live pictures at a time (recorded playback counts too), so phones do not take them away from the wall tablets.
 * When Sentinel refuses (too many), the controller falls back on its own; the still keeps showing until a picture runs.
 */

import { useEffect, useRef, useState } from 'react';
import { Play, Volume2, VolumeX } from 'lucide-react';
import { PlayerController } from '@sentinel-nvr/web/player';
import type { PlayerState } from '@sentinel-nvr/web/player';
import type { SentinelClient } from '@sentinel-nvr/web/api';
import { useLocale, useT } from '../i18n/useT';
import type { TKey } from '../i18n/useT';

/** Build id from vite.config.ts (`define`); undefined outside a vite build (vitest). */
declare const __HAPULSE_BUILD__: string | undefined;
const TELEMETRY_BRAND = `hapulse-doorbell-${typeof __HAPULSE_BUILD__ !== 'undefined' ? __HAPULSE_BUILD__ : 'dev'}`;
const STILL_MS = 2000;
const STILL_W = 960;

export function DoorbellLive({ client, cameraId, name, autoLive, stamp = false }: {
  client: SentinelClient;
  cameraId: string;
  name: string;
  autoLive: boolean;
  /** the still says when it was taken ("Heute, 08:46"; the page "Haustür") */
  stamp?: boolean;
}) {
  const t = useT();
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

  // the still: a fresh picture every 2 s until the live picture runs
  const running = live && !!ps && ps.transport !== 'none' && ps.label !== 'loading' && ps.label !== '';
  useEffect(() => {
    if (running) return undefined;
    const id = window.setInterval(() => setStill(client.snapshotUrl(cameraId, Date.now(), STILL_W)), STILL_MS);
    return () => window.clearInterval(id);
  }, [client, cameraId, running]);

  useEffect(() => {
    if (!live || !stage.current || !video.current || !freeze.current || !img.current) return undefined;
    const c = new PlayerController(client, { onState: setPs, onClipsRefresh: async () => [], brand: TELEMETRY_BRAND, storagePrefix: 'hapulse-nvr-ar-' });
    c.attach({ video: video.current, freeze: freeze.current, img: img.current, stage: stage.current });
    c.setCamera(cameraId, name);
    c.posterFromSnapshot(client.snapshotUrl(cameraId, Date.now(), 1280));
    c.goLive();
    ctl.current = c;
    return () => {
      c.destroy();
      ctl.current = null;
    };
  }, [client, cameraId, name, live]);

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
            <span className="doorbell-live__pill"><i aria-hidden="true" />{t('doorbell.live')}</span>
          ) : (
            label && <span className="doorbell-live__label">{label}</span>
          )}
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
