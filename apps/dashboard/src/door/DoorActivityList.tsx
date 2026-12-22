/**
 * [fork] The door's activity as rows grouped by day (plan: like draft 1 — a person's initials, a coloured circle per
 * kind for rings, wrong fingers and the lockout; a deliberate difference from the overview's activity, which has no
 * colour). A ring with a camera opens the recording there.
 */

import React, { useMemo } from 'react';
import { useNavigate } from 'react-router';
import { BellRing, ChevronRight, DoorOpen, Fingerprint, House, ShieldAlert } from 'lucide-react';
import { doorPersonName, splitDoorSource } from '@hapulse/core';
import type { DoorActivityRow } from '@hapulse/core';
import { useLocale, useT } from '../i18n/useT';
import type { TFunction } from '../i18n/useT';
import { cameraPath } from '../nvr/paths';
import { usePersonNames } from './useDoor';

/** A ring's recording starts a moment before the press. */
const LEAD_MS = 5_000;

function initials(name: string): string {
  const parts = name.trim().split(/\s+/).filter(Boolean);
  const a = parts[0]?.[0] ?? '';
  const b = parts.length > 1 ? (parts[parts.length - 1]?.[0] ?? '') : '';
  return (a + b).toUpperCase() || '?';
}

interface Shown {
  lead: React.ReactNode;
  title: string;
  sub: string;
}

/** "30 Sekunden", "2 Minuten" in the UI language */
function duration(seconds: number, locale: string): string {
  const s = Math.max(1, Math.round(seconds));
  const [n, unit] = s < 60 ? [s, 'second'] : [Math.round(s / 60), 'minute'];
  return new Intl.NumberFormat(locale, { style: 'unit', unit, unitDisplay: 'long' }).format(n);
}

function shown(raw: DoorActivityRow, t: TFunction, locale: string, names: Record<string, string>): Shown {
  // residents are stored as `person.<id>`: show their current name
  const row: DoorActivityRow = {
    ...raw,
    person: raw.person === undefined ? undefined : doorPersonName(raw.person, names),
    openedBy: raw.openedBy ? doorPersonName(raw.openedBy, names) : raw.openedBy,
  };
  const ic = (tone: 'accent' | 'warn' | 'grey', icon: React.ReactNode) => (
    <span className={`door-act__ic door-act__ic--${tone}`} aria-hidden="true">{icon}</span>
  );
  const p = { size: 16, strokeWidth: 1.75 };
  const avatar = (name: string) => <span className="door-act__av" aria-hidden="true">{initials(name)}</span>;
  switch (row.kind) {
    case 'ring':
      return {
        lead: ic('accent', <BellRing {...p} />),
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
        sub: row.finger ? t('door.act.fingerWith', { finger: row.finger }) : t('door.act.finger'),
      };
    }
    case 'geoeffnet': {
      const { name, via } = splitDoorSource(row.person ?? '');
      if (!name) {
        return { lead: ic('grey', <House {...p} />), title: via ?? t('door.act.opened'), sub: t('door.act.openedIn', { app: via ?? '' }) };
      }
      return { lead: avatar(name), title: name, sub: via ? t('door.act.openedIn', { app: via }) : t('door.act.opened') };
    }
    case 'opened-unknown':
      return { lead: ic('grey', <DoorOpen {...p} />), title: t('door.act.opened'), sub: t('door.act.openedUnknown') };
    case 'unbekannt':
    case 'ohne_name':
    case 'gesperrt':
      return {
        lead: ic('warn', <Fingerprint {...p} />),
        title: t('door.act.wrongFinger'),
        sub: (row.count ?? 1) > 1
          ? t('door.act.tries', { count: row.count ?? 1 })
          : row.kind === 'gesperrt' ? t('door.act.duringLockout') : row.kind === 'ohne_name' ? t('door.act.noName') : t('door.act.unknownFinger'),
      };
    case 'abgelaufen':
      return { lead: avatar(row.person ?? ''), title: row.person ?? '', sub: t('door.act.expired') };
    case 'ohne_uhrzeit':
      return { lead: avatar(row.person ?? ''), title: row.person ?? '', sub: t('door.act.noClock') };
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

export function DoorActivityList({ rows, cameraId, limit }: { rows: DoorActivityRow[]; cameraId: string | null; limit?: number }) {
  const t = useT();
  const locale = useLocale();
  const navigate = useNavigate();
  const names = usePersonNames();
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
    <div className="door-act">
      {days.map((d) => (
        <section key={d.key} className="door-act__day">
          <h3 className="door-act__date">{d.key}</h3>
          <ul className="door-act__list">
            {d.rows.map((r) => {
              const s = shown(r, t, locale, names);
              const time = timeFmt.format(r.at);
              const body = (
                <>
                  {s.lead}
                  <span className="door-act__text">
                    <span className="door-act__title">{s.title}</span>
                    {s.sub && <span className="door-act__sub">{s.sub}</span>}
                  </span>
                  <span className="door-act__time">{time}</span>
                </>
              );
              const ring = r.kind === 'ring' && cameraId;
              return (
                <li key={`${r.kind}-${r.at}`} data-door-act={r.kind}>
                  {ring ? (
                    <button
                      type="button"
                      className="door-act__row door-act__row--go"
                      aria-label={t('door.act.ringAria', { time })}
                      onClick={() => void navigate(cameraPath(cameraId, r.at - LEAD_MS))}
                    >
                      {body}
                      <ChevronRight className="door-act__chev" size={16} strokeWidth={1.75} aria-hidden="true" />
                    </button>
                  ) : (
                    <div className="door-act__row">{body}</div>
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
