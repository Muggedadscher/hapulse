/**
 * [fork] Home "Hinweise" — only what deviates from normal (docs/GLAS-PLAN.md §2.11, GLAS-DESIGN §7.6, user decisions
 * E3/E4, docs/glas/PLAN-ETAPPE-4.md K76). A normal, hideable Home section in both styles; Home renders it while there
 * is a hint, and always in edit mode (then empty: "nothing deviates"), so it can be hidden and shown again. Every row
 * opens what already exists: the garage, locks, doors or alarm window, the bin, the sensor's detail, the NVR page or,
 * for a room without a heating plan (admins only), the room.
 * The windows live in Home (`HintWindows`), outside the grid: when an action in a window resolves the last hint, the
 * card goes away but the window stays open.
 * A list card on the phone, side by side as tiles from 600 px (styles/glas/home-lists.css).
 */

import React, { useMemo, useRef } from 'react';
import { useNavigate } from 'react-router';
import { BellRing, CalendarClock, ChevronRight, Droplets, Flame, Grid2x2, DoorClosed, DoorOpen, Fingerprint, Lock, LockOpen, ShieldAlert, ShieldCheck, Cctv, Trash2, Users } from 'lucide-react';
import { lockUnreachable } from '@hapulse/core';
import type { Hint, WasteBin } from '@hapulse/core';
import { Card } from '../ui/Card';
import { HomeCardHead } from '../glas/home/HomeCardHead'; // [fork]
import { RowsMotion } from '../glas/RowsMotion';
import { GarageSummaryIcon } from '../garage/GarageIcon';
import { AlarmModal, DoorsModal, GarageModal, LocksModal } from './chipmodals';
import { WasteBinModal } from '../waste/WasteBinModal';
import { formatWasteDate } from '../waste/wasteDisplay';
import { useOverviewEntities, useOverviewExtra, useRooms } from '../../ha/hooks';
import { useUIStore } from '../../stores/uiStore';
import { useLocale, useStateLabel, useT } from '../../i18n/useT';
import { useEntityName } from '../../lib/entityName';
import type { TFunction } from '../../i18n/useT';
import { NVR_ROOT } from '../../nvr/paths';
import { useDoorbellUi } from '../../doorbell/doorbellStore'; // doorbell: the list of rings
import { HintRingThumb, useDoorbellNameOf } from '../../doorbell/RingThumb'; // doorbell: picture + name of the ring
import { useTwoFactorStore } from '../../account/twoFactorStore';
import './HintsCard.css';

/** The window a hint opens; Home keeps it (`HintWindows`). */
export type HintWindow = { kind: 'alarm' | 'garage' | 'locks' | 'doors' } | { kind: 'bin'; bin: WasteBin };

/** At most three names, then "+N". */
function nameList(names: string[], t: TFunction): string {
  const unique = [...new Set(names.filter(Boolean))];
  if (unique.length <= 3) return unique.join(', ');
  return `${unique.slice(0, 3).join(', ')} ${t('hints.more', { n: unique.length - 3 })}`;
}

/** "zuletzt 09:22", or with the day when it was not today ("zuletzt Mo., 15. Dez., 18:03"). */
function ringWhen(at: number, locale: string, t: TFunction): string {
  const today = new Date().toDateString() === new Date(at).toDateString();
  const fmt = new Intl.DateTimeFormat(locale, today
    ? { hour: '2-digit', minute: '2-digit' }
    : { weekday: 'short', day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' });
  return t('doorbell.hintLast', { time: fmt.format(at) });
}

function HintIcon({ kind }: { kind: Hint['kind'] }) {
  const p = { size: 18, strokeWidth: 2 };
  switch (kind) {
    case 'alarm-triggered':
    case 'alarm-pending':
      return <ShieldAlert {...p} />;
    case 'leak':
      return <Droplets {...p} />;
    case 'smoke':
      return <Flame {...p} />;
    case 'garage-open':
      return <GarageSummaryIcon tone="open" size={18} />;
    case 'garage-fault':
      return <GarageSummaryIcon tone="unavailable" size={18} />;
    case 'lock-open':
      return <LockOpen {...p} />;
    case 'lock-fault':
      return <Lock {...p} />;
    case 'window-open':
      return <Grid2x2 {...p} />;
    case 'door-open':
      return <DoorOpen {...p} />;
    case 'camera-not-recording':
      return <Cctv {...p} />;
    case 'heating-missing':
      return <CalendarClock {...p} />;
    case 'doorbell-missed':
      return <BellRing {...p} />;
    case 'two-factor':
      return <ShieldCheck {...p} />;
    case 'door-controller-offline':
      return <DoorClosed {...p} />;
    case 'door-finger-lockout':
      return <Fingerprint {...p} />;
    case 'door-guest-expired':
      return <Users {...p} />;
    case 'waste-soon':
      return <Trash2 {...p} />;
  }
}

export interface HintsCardProps {
  hints: Hint[];
  cameraNames: string[];
  /** Opens a hint's window (Home renders it with `HintWindows`). */
  onOpen: (target: HintWindow) => void;
}

export function HintsCard({ hints, cameraNames, onOpen }: HintsCardProps) {
  const list = useRef<HTMLUListElement>(null);
  const t = useT();
  const sl = useStateLabel();
  const locale = useLocale();
  const navigate = useNavigate();
  const entities = useOverviewEntities(useOverviewExtra());
  const nameOf = useEntityName();
  const rooms = useRooms();
  const openEntityDetail = useUIStore((s) => s.openEntityDetail);
  const editMode = useUIStore((s) => s.editMode);
  const doorbellName = useDoorbellNameOf(hints.find((h) => h.kind === 'doorbell-missed')?.entityIds[0]); // [fork]

  // entity → room name, for "2 windows open · Bedroom, Bath"
  const roomOf = useMemo(() => {
    const m = new Map<string, string>();
    for (const r of rooms) for (const id of r.entityIds) m.set(id, r.name);
    return m;
  }, [rooms]);
  const nameOfId = (id: string): string => {
    const e = entities[id], short = id.split('.')[1] ?? id;
    return e ? nameOf(e, short) : short;
  };
  const placeOf = (id: string): string => roomOf.get(id) ?? nameOfId(id);

  const text = (h: Hint): { title: string; sub: string } => {
    const places = nameList(h.entityIds.map(placeOf), t);
    const names = nameList(h.entityIds.map(nameOfId), t);
    switch (h.kind) {
      case 'alarm-triggered':
      case 'alarm-pending': {
        const id = h.entityIds[0] ?? '';
        return { title: t('hints.alarm', { state: sl('alarm_control_panel', entities[id]?.state ?? '') }), sub: nameOfId(id) };
      }
      case 'leak':
        return { title: t('hints.leak'), sub: places };
      case 'smoke':
        return { title: t('hints.smoke'), sub: places };
      case 'garage-open':
        return { title: t('hints.garageOpen', { count: h.count }), sub: t('hints.tapToClose') };
      case 'garage-fault':
        return { title: t('hints.garageFault', { count: h.count }), sub: names };
      case 'lock-open':
        return { title: t('hints.lockOpen', { count: h.count }), sub: t('hints.tapToLock') };
      case 'lock-fault':
        // [fork] a fault only when one is jammed
        return {
          title: t(h.entityIds.every((id) => lockUnreachable(entities[id]?.state ?? 'unknown')) ? 'hints.lockUnreachable' : 'hints.lockFault', { count: h.count }),
          sub: names,
        };
      case 'window-open':
        return { title: t('hints.windowOpen', { count: h.count }), sub: places };
      case 'door-open':
        return { title: t('hints.doorOpen', { count: h.count }), sub: places };
      case 'camera-not-recording':
        return { title: t('hints.cameraNotRecording', { count: h.count }), sub: nameList(cameraNames, t) };
      case 'heating-missing':
        return { title: t('hints.heatingMissing'), sub: h.room?.name ?? places };
      case 'doorbell-missed':
        return { title: t('doorbell.hintMissed', { count: h.count }), sub: [doorbellName, h.lastAt ? ringWhen(h.lastAt, locale, t) : ''].filter(Boolean).join(' · ') };
      case 'two-factor':
        return { title: t('twoFactor.setUp'), sub: t('twoFactor.hintSub') };
      case 'door-controller-offline':
        return { title: t('hints.doorOffline'), sub: names };
      case 'door-finger-lockout':
        return { title: t('hints.doorLockout'), sub: t('hints.doorLockoutSub') };
      case 'door-guest-expired':
        return { title: t('hints.doorGuestExpired', { count: h.count }), sub: nameList(h.names ?? [], t) };
      case 'waste-soon': {
        const b = h.bin;
        const name = b?.name ?? '';
        return {
          title: b?.daysTo === 0 ? t('hints.wasteToday', { name }) : t('hints.wasteTomorrow', { name }),
          sub: b?.nextDate ? formatWasteDate(b.nextDate, locale, new Date().getFullYear()) : '',
        };
      }
    }
  };

  const act = (h: Hint) => {
    switch (h.kind) {
      case 'alarm-triggered':
      case 'alarm-pending':
        onOpen({ kind: 'alarm' });
        break;
      case 'garage-open':
      case 'garage-fault':
        onOpen({ kind: 'garage' });
        break;
      case 'lock-open':
      case 'lock-fault':
        onOpen({ kind: 'locks' });
        break;
      case 'window-open':
      case 'door-open':
        onOpen({ kind: 'doors' });
        break;
      case 'leak':
      case 'smoke':
        if (h.entityIds[0]) openEntityDetail(h.entityIds[0]);
        break;
      case 'camera-not-recording':
        void navigate(NVR_ROOT);
        break;
      case 'heating-missing':
        if (h.room) void navigate(`/room/${h.room.areaId}`);
        break;
      case 'doorbell-missed':
        useDoorbellUi.getState().setHistoryOpen(true);
        break;
      case 'two-factor':
        useTwoFactorStore.getState().open('setup');
        break;
      case 'door-controller-offline':
      case 'door-finger-lockout':
      case 'door-guest-expired':
        void navigate('/security/door');
        break;
      case 'waste-soon':
        if (h.bin) onOpen({ kind: 'bin', bin: h.bin });
        break;
    }
  };

  return (
    <Card className={`hints-card${editMode && hints.length === 0 ? ' hints-card--edit' : ''}`}>
      <HomeCardHead title={t('hints.title')} id="hints-card-title" />
      {hints.length === 0 ? (
        <p className="hints-card__empty">{t('hints.empty')}</p>
      ) : (
        <ul className="hints-card__list" aria-labelledby="hints-card-title" ref={list}>
          {hints.map((h) => {
            const { title, sub } = text(h);
            return (
              <li key={h.id} className="hints-card__item">
                <button
                  type="button"
                  className="hint-row"
                  data-severity={h.severity}
                  data-kind={h.kind}
                  onClick={() => act(h)}
                  aria-haspopup={h.kind === 'camera-not-recording' || h.kind === 'heating-missing' ? undefined : 'dialog'}
                >
                  {h.kind === 'doorbell-missed' && h.lastAt ? (
                    <HintRingThumb entityId={h.entityIds[0]} at={h.lastAt} />/* [fork] doorbell: the picture of the ring */
                  ) : (
                    <span className="hint-row__icon" aria-hidden="true"><HintIcon kind={h.kind} /></span>
                  )}
                  <span className="hint-row__text">
                    <span className="hint-row__title">{title}</span>
                    {sub && <span className="hint-row__sub">{sub}</span>}
                  </span>
                  <ChevronRight className="hint-row__chev" size={16} strokeWidth={2} aria-hidden="true" />
                </button>
              </li>
            );
          })}
        </ul>
      )}
      <RowsMotion of={list} order={hints.map((h) => h.id).join()} off={editMode} />
    </Card>
  );
}

/** The windows the hints open, kept by Home outside the grid so they outlive the card. */
export function HintWindows({ target, onClose }: { target: HintWindow | null; onClose: () => void }) {
  const kind = target?.kind ?? null;
  return (
    <>
      <AlarmModal open={kind === 'alarm'} onClose={onClose} />
      <GarageModal open={kind === 'garage'} onClose={onClose} />
      <LocksModal open={kind === 'locks'} onClose={onClose} />
      <DoorsModal open={kind === 'doors'} onClose={onClose} />
      <WasteBinModal bin={target?.kind === 'bin' ? target.bin : null} onClose={onClose} />
    </>
  );
}
