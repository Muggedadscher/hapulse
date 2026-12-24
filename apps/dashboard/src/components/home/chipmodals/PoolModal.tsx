/**
 * [fork] PoolModal — the pool summary chip's window, after the native app (`PoolWindowBody`): the pump with its mode, what
 * matters now in short lines, and the way to the page.
 */

import { useState } from 'react';
import type { ReactNode } from 'react';
import { BatteryFull, ChevronRight, Clock, Hourglass, Timer, Waves } from 'lucide-react';
import type { LucideIcon } from 'lucide-react';
import { useNavigate } from 'react-router';
import { formatEntityState, formatNumber } from '@hapulse/core';
import { Modal } from '../../ui/Modal';
import { useEntity } from '../../../ha/hooks';
import { useLocale, useT } from '../../../i18n/useT';
import { POOL_BATTERY_ENTITIES, POOL_ENTITIES, POOL_TARGET_ENTITIES } from '../../pool/poolConfig';
import { useShallow } from 'zustand/react/shallow';
import { useEntityStore } from '../../../stores/entityStore';
import { usePoolTimer, formatCountdown } from '../../pool/usePoolTimer';
import { PumpManualModal } from '../../pool/PumpManualModal';
import { PumpPanel } from '../../pool/PumpPanel';

interface PoolModalProps {
  open: boolean;
  onClose: () => void;
}

function Line({ icon: Icon, title, tone, children }: { icon: LucideIcon; title: string; tone?: 'green' | 'teal' | false; children: ReactNode }) {
  return (
    <div className="pool-row">
      <span className="pool-row__icon" aria-hidden="true"><Icon size={20} strokeWidth={2} /></span>
      <span className="pool-row__title">{title}</span>
      <span className="pool-row__value" data-tone={tone || undefined}>{children}</span>
    </div>
  );
}

function PoolGlance({ onManual, onOpenPage }: { onManual: () => void; onOpenPage: () => void }) {
  const t = useT();
  const locale = useLocale();
  // with the daily filter time it replaces the plain runtime; the battery's charge shows while its entities exist
  const { hasTarget, hasBattery } = useEntityStore(
    useShallow((s) => ({
      hasTarget: POOL_TARGET_ENTITIES.every((id) => s.entities[id] != null),
      hasBattery: POOL_BATTERY_ENTITIES.every((id) => s.entities[id] != null),
    })),
  );
  const runtime = useEntity(POOL_ENTITIES.runtimeToday);
  const target = useEntity(POOL_ENTITIES.dailyTarget);
  const soc = useEntity(POOL_ENTITIES.batterySoc);
  const timer = usePoolTimer(useEntity(POOL_ENTITIES.manualTimer));
  const targetH = target ? parseFloat(target.state) : NaN;
  const runtimeH = runtime ? parseFloat(runtime.state) : NaN;
  const socPct = soc ? parseFloat(soc.state) : NaN;
  const showTarget = hasTarget && !Number.isNaN(targetH) && !Number.isNaN(runtimeH);
  const number = (v: number, maxDecimals: number) => formatNumber(v, locale, { maxDecimals });

  const lines: ReactNode[] = [];
  if (showTarget) {
    lines.push(
      <Line key="target" icon={Hourglass} title={t('pool.target.title')} tone={targetH > 0 && runtimeH >= targetH && 'green'}>
        {number(runtimeH, 1)} / {number(targetH, 1)} h
      </Line>,
    );
  } else if (runtime && !Number.isNaN(runtimeH)) {
    lines.push(<Line key="runtime" icon={Clock} title={t('pool.data.runtimeToday')}>{formatEntityState(runtime, locale)}</Line>);
  }
  if (hasBattery) {
    lines.push(
      <Line key="battery" icon={BatteryFull} title={t('pool.battery.glance')}>
        {Number.isNaN(socPct) ? '—' : `${number(socPct, 0)} %`}
      </Line>,
    );
  }
  if (timer.state !== 'idle') {
    lines.push(<Line key="timer" icon={Timer} title={t('pool.manual.remaining')} tone="teal">{formatCountdown(timer.remainingSec)}</Line>);
  }

  return (
    <div className="pool-modal">
      <PumpPanel onManual={onManual} />
      {lines.length > 0 && <div className="pool-modal__list">{lines}</div>}
      <div className="pool-modal__list">
        <button type="button" className="pool-row" onClick={onOpenPage}>
          <span className="pool-row__icon" aria-hidden="true"><Waves size={20} strokeWidth={2} /></span>
          <span className="pool-row__title">{t('home.chipmodals.pool.footerLink')}</span>
          <ChevronRight className="pool-row__chevron" size={17} strokeWidth={2} aria-hidden="true" />
        </button>
      </div>
    </div>
  );
}

export function PoolModal({ open, onClose }: PoolModalProps) {
  const t = useT();
  const navigate = useNavigate();
  // Manuell asks for the run length first; the chip's window closes so dialogs don't stack
  const [manualOpen, setManualOpen] = useState(false);

  return (
    <>
      <Modal
        open={open}
        onClose={onClose}
        title={t('pool.title')}
        icon={<Waves size={20} strokeWidth={1.75} />}
      >
        <PoolGlance
          onManual={() => {
            onClose();
            setManualOpen(true);
          }}
          onOpenPage={() => {
            onClose();
            void navigate('/pool');
          }}
        />
      </Modal>
      <PumpManualModal open={manualOpen} onClose={() => setManualOpen(false)} />
    </>
  );
}
