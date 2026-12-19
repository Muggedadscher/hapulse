/**
 * [fork] Home overview card "Sentinel NVR": camera snapshots (tap → timeline)
 * and the latest events (tap → timeline at the event). Rendered only when the
 * NVR is configured (Home gates the section on `useNvrConfigured()`). The
 * body is the package's GlassNvr (docs/GLAS-DESIGN.md §7.15; @sentinel-nvr/web ≥ 0.21.0, moved there from HAPulse's
 * NvrHomeGlas so Sentinel's own UI shows the same), header and error stay.
 */

import { memo } from 'react';
import { useNavigate } from 'react-router';
import { Cctv, ChevronRight, WifiOff } from 'lucide-react';
import { sentinelRecordingState } from '@sentinel-nvr/web/api';
import { Card } from '../components/ui/Card';
import { useT } from '../i18n/useT';
import { useNvrOverview } from './store';
import { GlassNvr } from '@sentinel-nvr/web/ui';
import { NvrUi } from './ui';
import { NVR_ROOT } from './paths';
import './nvr.css';

const SNAPSHOT_MS = 10_000;

/** Memo: Home renders on every entity update, this card lives on the NVR's own data (15 s poll, 10 s pictures). */
export const NvrHomeCard = memo(function NvrHomeCard() {
  const t = useT();
  const navigate = useNavigate();
  const { cfg, status, cameras, recent, errorStatus } = useNvrOverview(15_000);
  if (!cfg) return null;
  // recording hangs (Sentinel's watchdog restarts it) outranks offline — see sentinelRecordingState
  const offline = cameras.filter((c) => sentinelRecordingState(c) === 'offline').length;
  const stalled = cameras.filter((c) => sentinelRecordingState(c) === 'stalled').length;
  const problem = [
    offline ? t('nvr.hero.offline', { count: offline }) : null,
    stalled ? t('nvr.hero.stalled', { count: stalled }) : null,
  ].filter(Boolean).join(' · ');

  return (
    <Card className="nvr-home">
      <div className="nvr-home__header">
        <div className="nvr-home__title-row">
          <span className={`nvr-home__chip${problem ? ' nvr-home__chip--danger' : ''}`} aria-hidden="true">
            <Cctv size={16} strokeWidth={1.75} />
          </span>
          <span className="nvr-home__title">{t('nvr.home.title')}</span>
        </div>
        <button type="button" className="nvr-home__link" onClick={() => navigate(NVR_ROOT)}>
          {t('nvr.home.viewAll')}
          <ChevronRight size={14} strokeWidth={2} />
        </button>
      </div>

      {status === 'error' ? (
        <p className="nvr-muted nvr-home__error"><WifiOff size={14} strokeWidth={2} />{errorStatus === 401 ? t('nvr.error.unauthorized') : t('nvr.error.unreachable')}</p>
      ) : (
        <NvrUi client={cfg.client}>
          <GlassNvr cameras={cameras} events={recent} loading={status !== 'ready'} refreshMs={SNAPSHOT_MS} />
        </NvrUi>
      )}
    </Card>
  );
});
