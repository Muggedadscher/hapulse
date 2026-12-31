/**
 * [fork] Security page section "Sentinel NVR": the NVR's camera tiles (live
 * snapshots, tap → timeline) plus the recent-events strip (all of the NVR's last 24 h), next to Home
 * Assistant's own camera grid. Section id `nvr` (reorder / hide / resize like
 * the other Security sections); Security shows it only when the NVR is
 * configured (`useNvrConfigured`).
 */

import React from 'react';
import { useNavigate } from 'react-router';
import { Cctv, ChevronRight, WifiOff } from 'lucide-react';
import { useT } from '../i18n/useT';
import { useNvrOverview } from './store';
import { CameraTiles, EventsStrip } from '@sentinel-nvr/web/ui';
import { sentinelRecordingState } from '@sentinel-nvr/web/api';
import { NvrUi } from './ui';
import { NVR_ROOT } from './paths';
import './nvr.css';

export function NvrSecuritySection() {
  const t = useT();
  const navigate = useNavigate();
  const { cfg, status, cameras, recent, stats, errorStatus } = useNvrOverview(10_000);
  if (!cfg) return null;
  // recording hangs (Sentinel's watchdog restarts it) outranks offline — see sentinelRecordingState
  const offline = cameras.filter((c) => sentinelRecordingState(c) === 'offline').length;
  const stalled = cameras.filter((c) => sentinelRecordingState(c) === 'stalled').length;
  const problem = [
    offline ? t('nvr.hero.offline', { count: offline }) : null,
    stalled ? t('nvr.hero.stalled', { count: stalled }) : null,
  ].filter(Boolean).join(' · ');

  return (
    <div className="nvr-sec nvr-page">
      <div className="nvr-sec__head">
        <div className="nvr-home__title-row">
          <span className={`nvr-home__chip${problem ? ' nvr-home__chip--danger' : ''}`} aria-hidden="true">
            <Cctv size={16} strokeWidth={1.75} />
          </span>
          <span className="nvr-home__title">{t('nvr.home.title')}</span>
          {stats && (
            <span className="nvr-sec__meta">
              {/* in a narrow column only the problem stays (styles/glas/nvr.css) */}
              <span className="nvr-sec__count">{t('nvr.hero.eventsToday')}: <b className="data-font">{stats.eventsToday}</b>{problem && ' · '}</span>
              {problem && <span className="nvr-home__meta--danger">{problem}</span>}
            </span>
          )}
        </div>
        <button type="button" className="nvr-home__link" onClick={() => navigate(NVR_ROOT)}>
          {t('nvr.home.viewAll')}
          <ChevronRight size={14} strokeWidth={2} />
        </button>
      </div>

      {status === 'error' ? (
        <p className="nvr-muted"><WifiOff size={14} strokeWidth={2} />{errorStatus === 401 ? t('nvr.error.unauthorized') : t('nvr.error.unreachable')}</p>
      ) : (
        <NvrUi client={cfg.client}>
          {/* a single one is as large as its column (styles/glas/level.css) */}
          <div className="nvr-sec__cams" {...(cameras.length === 1 ? { 'data-level': 'area', 'data-level-less': 60, 'data-level-more': 45 } : {})}>
            <CameraTiles cameras={cameras} />
          </div>
          <EventsStrip events={recent} />
        </NvrUi>
      )}
    </div>
  );
}
