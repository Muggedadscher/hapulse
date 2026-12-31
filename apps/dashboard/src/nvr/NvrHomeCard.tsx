/**
 * [fork] Home overview card "Sentinel NVR": camera snapshots (tap → timeline)
 * and the latest events (tap → timeline at the event). Rendered only when the
 * NVR is configured (Home gates the section on `useNvrConfigured()`). The
 * body is the package's GlassNvr (docs/GLAS-DESIGN.md §7.15; @sentinel-nvr/web ≥ 0.21.0, moved there from HAPulse's
 * NvrHomeGlas so Sentinel's own UI shows the same), header and error stay.
 */

import { memo, useEffect } from 'react';
import { useNavigate } from 'react-router';
import { Cctv, WifiOff } from 'lucide-react';
import { sentinelRecordingState } from '@sentinel-nvr/web/api';
import { Card } from '../components/ui/Card';
import { HomeCardHead } from '../components/glas/home/HomeCardHead';
import { useT } from '../i18n/useT';
import { useConnectionStore } from '../stores/connectionStore';
import { lastOverview, keepOverview } from '../lib/lastOverview';
import { useNvrOverview, useNvrStore } from './store';
import { GlassNvr } from '@sentinel-nvr/web/ui';
import { NvrUi } from './ui';
import { NVR_ROOT } from './paths';
import './nvr.css';

const SNAPSHOT_MS = 10_000;

/** How many cameras to keep a place for (before Sentinel answers those of the last time) and whether there are events. */
export interface NvrHomeShape {
  cameras: number;
  events: boolean;
}

export function useNvrHomeShape(): NvrHomeShape {
  const cameras = useNvrStore((s) => (s.status === 'ready' ? s.cameras.length : s.status === 'error' ? 0 : -1));
  const events = useNvrStore((s) => s.status !== 'ready' || s.recent.length > 0);
  return { cameras: cameras < 0 ? (lastOverview().cameras ?? 1) : cameras, events };
}

/**
 * The columns it takes of the overview's (the app's `HomeGrid.span`): one camera stands beside the other cards, two
 * columns wide with its events below; in two columns it fills the row with them beside it. Several share a full row.
 */
export function nvrHomeSpan({ cameras, events }: NvrHomeShape, columns: number): number {
  if (cameras !== 1) return 4;
  return columns === 2 && !events ? 1 : 2;
}

/** Memo: Home renders on every entity update, this card lives on the NVR's own data (15 s poll, 10 s pictures). */
export const NvrHomeCard = memo(function NvrHomeCard() {
  const t = useT();
  const navigate = useNavigate();
  const { cfg, status, cameras, recent, errorStatus } = useNvrOverview(15_000);
  const known = status === 'ready' ? cameras.length : 0;
  const demo = useConnectionStore((s) => s.demo);
  useEffect(() => {
    if (known > 0 && !demo) keepOverview({ cameras: known });
  }, [known, demo]);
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
      <HomeCardHead
        title={t('nvr.home.title')}
        alert={problem || status === 'error' ? <Cctv size={18} strokeWidth={2} /> : null}
        onOpen={() => navigate(NVR_ROOT)}
      />

      {status === 'error' ? (
        <p className="nvr-muted nvr-home__error"><WifiOff size={14} strokeWidth={2} />{errorStatus === 401 ? t('nvr.error.unauthorized') : t('nvr.error.unreachable')}</p>
      ) : (
        <NvrUi client={cfg.client}>
          {/* its shape beside other cards: styles/glas/level.css; a single picture gives way to the cards beside it */}
          <div
            className="nvr-home__body"
            data-cameras={status !== 'ready' ? 1 : cameras.length <= 4 ? cameras.length : 'more'}
            data-events={Math.min(6, recent.length)}
            {...(status !== 'ready' || cameras.length === 1 ? { 'data-level': 'area', 'data-level-less': 60, 'data-level-more': 45 } : {})}
          >
            <GlassNvr cameras={cameras} events={recent} loading={status !== 'ready'} refreshMs={SNAPSHOT_MS} />
          </div>
        </NvrUi>
      )}
    </Card>
  );
});
