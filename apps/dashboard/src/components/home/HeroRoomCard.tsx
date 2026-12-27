/**
 * [fork] The overview's main room as in the native app (`MainRoomCard`, GLAS-DESIGN §7.8): the most active room with its
 * climate, all its lights at once, the thermostat's target and a pause for the music; its name above the card leads to
 * the room. Where the card is wide every light has its own circle (styles/glas/overview-controls.css).
 */
import { useEffect, useState } from 'react';
import { Lightbulb, Minus, Pause, Plus } from 'lucide-react';
import { useNavigate } from 'react-router';
import { useShallow } from 'zustand/react/shallow';
import { formatNumber, roomSummary } from '@hapulse/core';
import type { HassEntity, HassEntityMap, Room } from '@hapulse/core';
import { Card } from '../ui/Card';
import { HeroGlance } from '../glas/home/HeroGlance';
import { HeroLights } from '../glas/home/HeroLights';
import { HomeCardHead } from '../glas/home/HomeCardHead';
import { RollingValue } from '../glas/RollingValue';
import { useTarget } from '../glas/room/useTarget';
import { callService } from '../../ha/service';
import { useTemperatureUnit } from '../../ha/temperatureUnit';
import { useLocale, useT } from '../../i18n/useT';
import { useSettingsStore } from '../../stores/settingsStore';
import { climateSetpoint, stepSetpoint } from './climateLogic';

interface HeroRoomCardProps {
  rooms: Room[];
  entities: HassEntityMap;
}

/** The room you act in stays the card's room this long; it would otherwise jump to the next one under your finger. */
const HOLD_MS = 60_000;

/** Lights that are on count most, then music, then motion; the first of equal rooms wins. */
export function mostActive(rooms: readonly Room[], entities: HassEntityMap): Room | undefined {
  let best: { room: Room; score: number } | undefined;
  for (const room of rooms) {
    const s = roomSummary(room, entities);
    const score = s.lightsOn * 10 + (s.mediaPlaying ? 5 : 0) + (s.anyMotion ? 3 : 0);
    if (!best || score > best.score) best = { room, score };
  }
  return best?.room;
}

export function HeroRoomCard({ rooms, entities }: HeroRoomCardProps) {
  const t = useT();
  const navigate = useNavigate();
  const hidden = useSettingsStore(useShallow((s) => s.customization.hiddenEntities));
  const [pulse, setPulse] = useState(0);
  const [held, setHeld] = useState<{ id: string; until: number } | null>(null);
  useEffect(() => {
    if (!held) return;
    const timer = window.setTimeout(() => setHeld(null), Math.max(0, held.until - Date.now()));
    return () => window.clearTimeout(timer);
  }, [held]);
  const room = rooms.find((r) => r.id === held?.id) ?? mostActive(rooms, entities);

  if (!room) {
    return (
      <Card className="hero-room-card">
        <HomeCardHead title={t('glas.hero.main')} />
        <p className="g-hero__about">{t('home.hero.emptyText')}</p>
      </Card>
    );
  }

  const hold = () => setHeld({ id: room.id, until: Date.now() + HOLD_MS });
  const of = (domain: string) => (room.domains[domain] ?? []).map((id) => entities[id]).filter((e): e is HassEntity => e !== undefined);
  const visible = (e: HassEntity) => !hidden.includes(e.entity_id);
  const lights = of('light').filter(visible);
  const on = lights.filter((e) => e.state === 'on').length;
  const climate = of('climate').find(visible);
  const music = of('media_player').find((e) => e.state === 'playing');
  const devices = Object.values(room.domains).flat().length;

  return (
    <Card className="hero-room-card card--scroll-body">
      <HomeCardHead title={room.name} onOpen={() => void navigate(`/room/${room.id}`)} />
      <div className="g-hero card-scroll-body">
        <div className="g-hero__top">
          <p className="g-hero__about">
            {t('glas.hero.main')} · {t('home.hero.deviceCount', { count: devices })}
            {lights.length > 0 && <span className="g-hero__wide">{` · ${on > 0 ? t('glas.hero.lightsOn', { count: on }) : t('glas.hero.lightsOff')}`}</span>}
          </p>
          <HeroGlance room={room} entities={entities} short />
        </div>
        <HeroLights lights={lights} roomName={room.name} onAct={hold} />
        <div className="g-hero__row">
          {lights.length > 0 && (
            <button
              type="button"
              className="g-hero-pill g-hero-pill--lights"
              data-on={on > 0 || undefined}
              data-pulse={pulse > 0 ? (pulse % 2 ? 'a' : 'b') : undefined}
              aria-label={t(on > 0 ? 'home.hero.lightsOffAria' : 'home.hero.lightsOnAria')}
              aria-pressed={on > 0}
              onClick={() => {
                setPulse((n) => n + 1);
                hold();
                void callService('light', on > 0 ? 'turn_off' : 'turn_on', {}, { entity_id: lights.map((e) => e.entity_id) });
              }}
            >
              <Lightbulb size={19} strokeWidth={2} aria-hidden="true" />
              {on > 0 ? (
                // on a narrow phone the count alone stays: the word, last here and first on the line, wraps out of sight
                <span className="g-hero-pill__words">
                  <span>{t('home.hero.onCount', { count: on })}</span>
                  <span>{t('home.hero.lightsLabel')}</span>
                </span>
              ) : (
                // one phrase ("Licht aus"), "Aus" alone on a narrow phone
                <span className="g-hero-pill__off">
                  <span>{t('glas.hero.lightsOff')}</span>
                  <span>{t('home.hero.off')}</span>
                </span>
              )}
            </button>
          )}
          {climate && <HeroTarget key={climate.entity_id} entity={climate} onAct={hold} />}
          {music && (
            <button
              type="button"
              className="g-hero-pill g-hero-pill--pause"
              aria-label={t('home.hero.toggleMediaAria')}
              onClick={() => {
                hold();
                void callService('media_player', 'media_play_pause', {}, { entity_id: music.entity_id });
              }}
            >
              <Pause size={17} fill="currentColor" strokeWidth={0} aria-hidden="true" />
              <span className="g-hero__wide">{t('home.hero.playing')}</span>
            </button>
          )}
        </div>
      </div>
    </Card>
  );
}

/** − 22,0° + of the room's thermostat; nothing while it is off or has no single target. */
function HeroTarget({ entity, onAct }: { entity: HassEntity; onAct: () => void }) {
  const t = useT();
  const locale = useLocale();
  const sp = climateSetpoint(entity.attributes as Record<string, unknown>, useTemperatureUnit());
  const target = useTarget(
    entity.state === 'off' || entity.state === 'unavailable' || sp.min >= sp.max ? null : sp.value,
    (from, dir) => stepSetpoint(from, dir, sp),
    (temperature) => callService('climate', 'set_temperature', { temperature }, { entity_id: entity.entity_id }),
  );
  if (target.shown === null) return null;
  const step = (dir: 1 | -1) => (
    <button
      type="button"
      aria-label={t(dir > 0 ? 'home.hero.raiseTempAria' : 'home.hero.lowerTempAria')}
      disabled={target.peek(dir) === target.shown}
      onClick={() => {
        onAct();
        target.step(dir);
      }}
    >
      {dir > 0 ? <Plus size={18} strokeWidth={2} aria-hidden="true" /> : <Minus size={18} strokeWidth={2} aria-hidden="true" />}
    </button>
  );
  return (
    <div className="g-hero-step">
      {step(-1)}
      <output>
        <RollingValue text={`${formatNumber(target.shown, locale, { minDecimals: sp.decimals, maxDecimals: 1 })}°`} value={target.shown} />
      </output>
      {step(1)}
    </div>
  );
}
