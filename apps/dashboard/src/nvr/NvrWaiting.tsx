/**
 * [fork] The NVR page until Sentinel has answered, as in the native app (NvrOverviewPage.swift, `blank`): its cards stand
 * in their places, the figures, pictures and events grey (styles/glas/nvr.css, `.nvr-waits`), so nothing moves when they
 * come. As many cameras as the last time, the events only if there were some; cameras another part of HAPulse has loaded already show at once.
 */

import { Cctv, Zap } from 'lucide-react';
import type { SentinelCamera, SentinelStats } from '@sentinel-nvr/web/api';
import { GlassCameras, Hero, HistogramCard, StorageCard } from '@sentinel-nvr/web/ui';
import { waits } from '../components/glas/waits';
import { useT } from '../i18n/useT';
import { lastOverview } from '../lib/lastOverview';
import { GREY_COLUMNS, Loading } from '../components/glas/Grey';

/** Figures as wide as most. No cameras: the head then says "all online", as long as its usual words. */
const usual = (now: number): SentinelStats => ({
  cameras: 0, recording: 0, eventsToday: 88, segments: 88_888, bytes: 800e9, earliest: now - 14 * 86_400_000,
  retentionDays: 14, diskFree: 2000e9, diskTotal: 3300e9, minFreeBytes: 100e9,
});

const COLUMNS = Array.from({ length: 24 }, (_, i) => GREY_COLUMNS[i % GREY_COLUMNS.length]! * 100);
const EVENTS = Array.from({ length: 8 }, (_, i) => i);

export function NvrWaiting({ cameras }: { cameras: SentinelCamera[] }) {
  const t = useT();
  const stats = usual(Date.now());
  const last = lastOverview();
  const places = Array.from({ length: last.cameras ?? 1 }, (_, i) => i);
  return (
    <div className="nvr-layout nvr-overview nvr-waits">
      <Loading text={t('nvr.loading')} />
      <div aria-hidden="true"><Hero cameras={[]} stats={stats} /></div>
      <div className="nvr-gl-page">
        <section className="nvr-section nvr-gl-page__cams">
          <h2 className="nvr-section__label">
            <span className="nvr-section__icon" aria-hidden="true"><Cctv size={18} strokeWidth={2} /></span>
            {t('nvr.cameras.title')}
          </h2>
          {cameras.length > 0 ? <GlassCameras cameras={cameras} /> : (
            <div className="nvr-gl__cams" data-several={places.length > 1 ? '' : undefined} aria-hidden="true">
              {places.map((i) => <div key={i} className="nvr-gl__cam-item"><div className="nvr-gl__wait g-grey" /></div>)}
            </div>
          )}
        </section>
        {last.events !== false && <section className="nvr-section nvr-gl-page__events">
          <h2 className="nvr-section__label">
            <span className="nvr-section__icon" aria-hidden="true"><Zap size={18} strokeWidth={2} /></span>
            {t('nvr.events.title')}
          </h2>
          <div className="nvr-gl-page__list">
            <ul className="nvr-gl__events" aria-hidden="true">
              {EVENTS.map((i) => (
                <li key={i} className="nvr-gl__ev-item">
                  <span className="nvr-gl__ev">
                    <span className="nvr-gl__ev-img g-grey" />
                    <span className="nvr-gl__ev-text">
                      <span className="nvr-gl__ev-time"><span {...waits(true)}>08:08</span></span>
                      <span className="nvr-gl__ev-sub"><span {...waits(true)}>{t('nvr.class.person')}</span></span>
                    </span>
                  </span>
                </li>
              ))}
            </ul>
          </div>
        </section>}
      </div>
      <div className="nvr-grid" aria-hidden="true">
        <HistogramCard histogram={COLUMNS} />
        <StorageCard stats={stats} />
      </div>
    </div>
  );
}
