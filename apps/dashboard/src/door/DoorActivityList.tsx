/**
 * [fork] The door's activity as rows grouped by day (draft 3): a person's initial, a coloured circle per kind for rings,
 * wrong fingers and the lockout (a deliberate difference from the overview's activity, which has no colour). A ring with
 * a camera shows the visitor and opens the recording there.
 */

import React, { useMemo } from 'react';
import { useNavigate } from 'react-router';
import { Bell, ChevronRight, DoorOpen, Fingerprint, House, ShieldAlert } from 'lucide-react';
import { doorGuests, doorPersonName, sameDoorName, splitDoorSource } from '@hapulse/core';
import type { DoorActivityRow, DoorbellConfig } from '@hapulse/core';
import { useLocale, useT } from '../i18n/useT';
import type { TFunction } from '../i18n/useT';
import { cameraPath } from '../nvr/paths';
import { RingThumb } from '../doorbell/RingThumb';
import { useDoorFingers } from './doorFingersStore';
import { doorFingerName } from './doorText';
import { usePersonNames } from './useDoor';

/** A ring's recording starts a moment before the press. */
const LEAD_MS = 5_000;

/** One letter, like the people on "Sicherheit" and the avatar. */
export function doorInitial(name: string): string {
  return Array.from(name.trim())[0]?.toUpperCase() ?? '?';
}

interface Shown {
  lead: React.ReactNode;
  title: string;
  sub: string;
  guest?: boolean;
}

/** "30 Sekunden", "2 Minuten" in the UI language */
function duration(seconds: number, locale: string): string {
  const s = Math.max(1, Math.round(seconds));
  const [n, unit] = s < 60 ? [s, 'second'] : [Math.round(s / 60), 'minute'];
  return new Intl.NumberFormat(locale, { style: 'unit', unit, unitDisplay: 'long' }).format(n);
}

function shown(raw: DoorActivityRow, t: TFunction, locale: string, names: Record<string, string>, guests: readonly string[]): Shown {
  // residents are stored as `person.<id>`: show their current name
  const row: DoorActivityRow = {
    ...raw,
    person: raw.person === undefined ? undefined : doorPersonName(raw.person, names),
    openedBy: raw.openedBy ? doorPersonName(raw.openedBy, names) : raw.openedBy,
  };
  const isGuest = raw.person !== undefined && guests.some((g) => sameDoorName(g, raw.person!));
  const ic = (kind: 'ring' | 'warn' | 'grey', icon: React.ReactNode) => (
    <span className="g-door-ic" data-kind={kind} aria-hidden="true">{icon}</span>
  );
  const p = { size: 17, strokeWidth: 2 };
  const avatar = (name: string) => <span className="g-door-ic" aria-hidden="true">{doorInitial(name)}</span>;
  switch (row.kind) {
    case 'ring':
      return {
        lead: ic('ring', <Bell {...p} />),
        title: t('door.act.ring'),
        sub: row.openedBy === null || row.openedBy === undefined
          ? t('door.act.ringNotOpened')
          : row.openedBy
            ? t('door.act.ringOpenedBy', { name: row.openedBy })
            : t('door.act.ringOpened'),
      };
    case 'erkannt': {
      const name = row.person ?? '';
      return {
        lead: avatar(name),
        title: name,
        sub: row.finger ? t('door.act.fingerWith', { finger: doorFingerName(row.finger, t) }) : t('door.act.finger'),
        guest: isGuest,
      };
    }
    case 'geoeffnet': {
      const { name, via } = splitDoorSource(row.person ?? '');
      if (!name) {
        return { lead: ic('grey', <House {...p} />), title: t('door.act.opened'), sub: via ? t('door.act.openedIn', { app: via }) : t('door.act.openedUnknown') };
      }
      return { lead: avatar(name), title: name, sub: via ? t('door.act.openedIn', { app: via }) : t('door.act.opened') };
    }
    case 'door-open':
      return {
        lead: ic('grey', <DoorOpen {...p} />),
        title: t('door.act.leftOpen', { time: duration(row.seconds ?? 0, locale) }),
        sub: t('door.act.leftOpenFrom', { time: new Intl.DateTimeFormat(locale, { hour: '2-digit', minute: '2-digit' }).format(row.from ?? row.at) }),
      };
    case 'opened-unknown':
      return { lead: ic('grey', <DoorOpen {...p} />), title: t('door.act.opened'), sub: t('door.act.openedUnknown') };
    case 'unbekannt':
    case 'ohne_name':
    case 'gesperrt':
      return {
        lead: ic('warn', <Fingerprint {...p} />),
        title: t('door.act.wrongFinger'),
        sub: (row.count ?? 1) > 1 || row.kind === 'unbekannt'
          ? t('door.act.tries', { count: row.count ?? 1 })
          : row.kind === 'gesperrt' ? t('door.act.duringLockout') : t('door.act.noName'),
      };
    case 'abgelaufen':
      return { lead: avatar(row.person ?? ''), title: row.person ?? '', sub: t('door.act.expired'), guest: true };
    case 'ohne_uhrzeit':
      return { lead: avatar(row.person ?? ''), title: row.person ?? '', sub: t('door.act.noClock'), guest: true };
    case 'sperre':
      return {
        lead: ic('warn', <ShieldAlert {...p} />),
        title: t('door.act.lockout'),
        sub: t('door.act.lockoutFor', { time: duration(row.seconds ?? 30, locale) }),
      };
    default:
      return { lead: ic('grey', <DoorOpen {...p} />), title: t('door.act.opened'), sub: '' };
  }
}

export function DoorActivityList({ rows, doorbell, cameraId, limit }: {
  rows: DoorActivityRow[];
  doorbell: DoorbellConfig | undefined;
  cameraId: string | null;
  limit?: number;
}) {
  const t = useT();
  const locale = useLocale();
  const navigate = useNavigate();
  const names = usePersonNames();
  const list = useDoorFingers((s) => s.list);
  const guests = useMemo(() => doorGuests(list, Date.now()).map((g) => g.name), [list]);
  const days = useMemo(() => {
    const list = limit ? rows.slice(0, limit) : rows;
    const dayFmt = new Intl.DateTimeFormat(locale, { weekday: 'long', day: 'numeric', month: 'long' });
    const today = new Date();
    const yesterday = new Date(today.getFullYear(), today.getMonth(), today.getDate() - 1);
    const label = (at: number) => {
      const d = new Date(at);
      if (d.toDateString() === today.toDateString()) return t('door.act.today');
      if (d.toDateString() === yesterday.toDateString()) return t('door.act.yesterday');
      return dayFmt.format(at);
    };
    const out: { key: string; rows: DoorActivityRow[] }[] = [];
    for (const r of list) {
      const key = label(r.at);
      const last = out[out.length - 1];
      if (last && last.key === key) last.rows.push(r);
      else out.push({ key, rows: [r] });
    }
    return out;
  }, [rows, limit, locale, t]);
  const timeFmt = new Intl.DateTimeFormat(locale, { hour: '2-digit', minute: '2-digit' });

  return (
    <div className="g-door-act">
      {days.map((d) => (
        <section key={d.key}>
          <h3 className="g-door-act__day">{d.key}</h3>
          <ul className="g-door-act__list" role="list">
            {d.rows.map((r) => {
              const s = shown(r, t, locale, names, guests);
              const time = timeFmt.format(r.at);
              const picture = r.kind === 'ring' && cameraId !== null;
              const body = (
                <>
                  {s.lead}
                  <span className="g-door-act__text">
                    <span className="g-door-act__title">
                      {s.title}
                      {s.guest && <span className="g-door-act__tag">{t('door.act.guest')}</span>}
                    </span>
                    {s.sub && <span className="g-door-act__sub">{s.sub}</span>}
                  </span>
                  {picture && <RingThumb doorbell={doorbell} at={r.at} width={160} className="g-door-act__pic" />}
                  <span className="g-door-act__time">{time}</span>
                </>
              );
              return (
                <li key={`${r.kind}-${r.at}`} data-door-act={r.kind}>
                  {picture ? (
                    <button
                      type="button"
                      className="g-door-act__row g-door-act__row--go"
                      aria-label={`${t('door.act.ringAria', { time })}. ${s.sub}`}
                      onClick={() => void navigate(cameraPath(cameraId, r.at - LEAD_MS))}
                    >
                      {body}
                      <ChevronRight className="g-door-act__chev" size={16} strokeWidth={2} aria-hidden="true" />
                    </button>
                  ) : (
                    <div className="g-door-act__row">{body}</div>
                  )}
                </li>
              );
            })}
          </ul>
        </section>
      ))}
    </div>
  );
}
