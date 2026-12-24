/**
 * [fork] A room on the overview (docs/GLAS-DESIGN.md §7.17; the native app's `RoomsOverview`): a heading that opens the
 * room, below it the room's switchable devices as tiles. The heading carries the room's symbol in a circle, its name, a
 * line for what needs attention (open window or door, open gate, water, smoke) and on the right temperature and humidity.
 * The status symbol replaces the room's own (roomDisplayIcon); the circle turns warning or alarm, or yellow while a
 * light is on. RoomsQuickAccess works out the values; looks in styles/glas/home-lists.css.
 */

import { ChevronRight } from 'lucide-react';
import type { ReactNode } from 'react';
import { formatNumber } from '@hapulse/core';
import type { Room } from '@hapulse/core';
import { useLocale, useT } from '../../../i18n/useT';
import { RoomDisplayIcon } from '../../ui/RoomDisplayIcon';
import { roomStatusText, roomTone } from './roomTone';

interface GlasRoomSectionProps {
  room: Room;
  iconName: string;
  isStatus: boolean;
  temperature: number | null | undefined;
  humidity: number | null | undefined;
  /** The room's visible lights, and how many of them are on. */
  lights: number;
  lightsOn: number;
  onOpen: () => void;
  /** The devices' tiles, if it has any. */
  children?: ReactNode;
}

export function GlasRoomSection({ room, iconName, isStatus, temperature, humidity, lights, lightsOn, onOpen, children }: GlasRoomSectionProps) {
  const t = useT();
  const locale = useLocale();

  const climate = [
    temperature != null ? `${formatNumber(temperature, locale, { minDecimals: 1, maxDecimals: 1 })}°` : null,
    humidity != null ? new Intl.NumberFormat(locale, { style: 'percent', maximumFractionDigits: 0 }).format(humidity / 100) : null,
  ]
    .filter(Boolean)
    .join(' · ');
  const status = roomStatusText(t, iconName, isStatus);
  const lightLine = lights > 0 ? (lightsOn > 0 ? t('glas.hero.lightsOn', { count: lightsOn }) : t('glas.hero.lightsOff')) : null;
  const label = [t('home.roomsQuickAccess.roomAria', { name: room.name }), climate, status ?? lightLine].filter(Boolean).join(', ');

  return (
    <section className="g-room">
      <h2 className="g-room__heading">
        <button type="button" className="g-room__head" data-tone={roomTone(iconName, isStatus, lightsOn)} onClick={onOpen} aria-label={label}>
          <span className="g-room__circle" aria-hidden="true">
            <RoomDisplayIcon roomIcon={room.icon} iconName={iconName} isStatus={isStatus} size={15} />
          </span>
          <span className="g-room__text">
            <span className="g-room__title">
              <span className="g-room__name">{room.name}</span>
              <ChevronRight className="g-room__chevron" size={16} strokeWidth={2.5} aria-hidden="true" />
            </span>
            {status && <span className="g-room__status">{status}</span>}
          </span>
          {climate && <span className="g-room__climate">{climate}</span>}
        </button>
      </h2>
      {children}
    </section>
  );
}
