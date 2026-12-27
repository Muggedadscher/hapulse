/**
 * [fork] The weather window, as in the native app (`WeatherWindow`): now with a sentence about what comes, the next 24
 * hours as a curve, the days as bars in one span, the sun's way and what else the source measures. An admin chooses the
 * source for everybody behind "⋯". Looks in styles/glas/weather.css.
 */

import { useId } from 'react';
import type { ReactNode } from 'react';
import {
  CalendarDays, Clock, Cloud, CloudSun, Droplets, Ellipsis, Eye, Gauge, Sun, Sunrise, Sunset, Thermometer, Wind, type LucideIcon,
} from 'lucide-react';
import { homeName, sunToday, upcomingForecast, weatherBars } from '@hapulse/core';
import type { HassEntity, SunTimes, WeatherForecast } from '@hapulse/core';
import { Modal } from '../../ui/Modal';
import { EmptyState } from '../../ui/EmptyState';
import { weatherIcon } from '../../glas/weatherIcon';
import { Compass, HoursCurve, SunArc, TemperatureBar, UvScale } from '../../glas/weather/WeatherDrawings';
import {
  amount, clock, dayName, daylight, degrees, highLow, hour, sentence, shortHour, weatherTiles, type WeatherTile, type WeatherTileKind,
} from '../../glas/weather/weatherText';
import { useCanEdit, useSunEntity, useWeatherEntities, useWeatherEntity } from '../../../ha/hooks';
import { useWeatherForecast } from '../../../ha/useWeatherForecast';
import { useLocale, useStateLabel, useT } from '../../../i18n/useT';
import { useEntityName } from '../../../lib/entityName';
import { useNow } from '../../../lib/useNow';
import { useEntityStore } from '../../../stores/entityStore';
import { useSettingsStore } from '../../../stores/settingsStore';

const HOURS = 24;
const DAYS = 10;

interface WeatherModalProps {
  open: boolean;
  onClose: () => void;
}

export function WeatherModal({ open, onClose }: WeatherModalProps) {
  const t = useT();
  const entity = useWeatherEntity();
  const sources = useWeatherEntities();
  const canEdit = useCanEdit();
  const appName = useSettingsStore((s) => s.appName);
  const home = useEntityStore((s) => (open ? homeName(s.entities, appName) : undefined));

  return (
    <Modal
      open={open}
      onClose={onClose}
      title={t('home.chipmodals.weather.title')}
      subtitle={home}
      icon={<CloudSun size={20} strokeWidth={1.75} />}
      trailing={canEdit && sources.length > 1 ? <SourceMenu current={entity} sources={sources} /> : undefined}
    >
      {entity ? (
        <WeatherContent entity={entity} />
      ) : (
        <EmptyState
          icon={<Cloud size={32} strokeWidth={1.5} />}
          title={t('home.chipmodals.weather.emptyTitle')}
          description={t('home.chipmodals.weather.emptyDescription')}
        />
      )}
    </Modal>
  );
}

/** The home's weather sources behind "⋯": the system's own menu, with its check mark at the one in use. */
function SourceMenu({ current, sources }: { current: HassEntity | undefined; sources: readonly HassEntity[] }) {
  const t = useT();
  const nameOf = useEntityName();
  const updateCustomization = useSettingsStore((s) => s.updateCustomization);
  return (
    <span className="g-wx-more">
      <span className="g-sheet-header__close-circle" aria-hidden="true"><Ellipsis size={18} strokeWidth={2.25} /></span>
      <select
        value={current?.entity_id ?? ''}
        aria-label={t('glas.weather.sourceTitle')}
        title={t('glas.weather.sourceTitle')}
        onChange={(e) => updateCustomization({ weatherEntity: e.target.value })}
      >
        {sources.map((s) => <option key={s.entity_id} value={s.entity_id}>{nameOf(s)}</option>)}
      </select>
    </span>
  );
}

function WeatherContent({ entity }: { entity: HassEntity }) {
  const t = useT();
  const locale = useLocale();
  const nameOf = useEntityName();
  const now = useNow(60_000, true);
  const forecast = useWeatherForecast(entity);
  const sun = sunToday(useSunEntity(), now);
  const hours = upcomingForecast(forecast.hourly, true, new Date(now)).slice(0, HOURS);
  const days = upcomingForecast(forecast.daily, false, new Date(now)).slice(0, DAYS);

  return (
    <div className="weather-modal">
      <Now entity={entity} days={days} sentence={sentence(entity, forecast, now, t, locale)} now={now} />
      {hours.length > 1 && <Hours entity={entity} hours={hours} now={now} />}
      {days.length > 0 && <Days entity={entity} days={days} now={now} />}
      {sun && <SunCard sun={sun} now={now} />}
      <Tiles tiles={weatherTiles(entity, t, locale)} />
      <p className="g-wx-foot">
        {t('glas.weather.source', { name: nameOf(entity), time: clock(Date.parse(entity.last_updated), locale) })}
      </p>
    </div>
  );
}

/** A card of the window: its label small on top, a note at its end. */
function WeatherCard({ icon: Icon, title, note, className, children }: {
  icon: LucideIcon; title: string; note?: string | null; className: string; children: ReactNode;
}) {
  const id = useId();
  return (
    <section className={`g-wx-card ${className}`} aria-labelledby={id}>
      <div className="g-wx-card__head">
        <Icon size={14} strokeWidth={2} aria-hidden="true" />
        <h3 id={id}>{title}</h3>
        {note && <span>{note}</span>}
      </div>
      {children}
    </section>
  );
}

/** Now, large: temperature, condition, today's span, and what comes. */
function Now({ entity, days, sentence: next, now }: { entity: HassEntity; days: readonly WeatherForecast[]; sentence: string | null; now: number }) {
  const t = useT();
  const locale = useLocale();
  const sl = useStateLabel();
  const Icon = weatherIcon(entity.state);
  const v = entity.attributes.temperature;
  const today = days.find((d) => new Date(d.datetime).toDateString() === new Date(now).toDateString());
  const span = highLow(today, t, locale);
  return (
    <section className="g-wx-now">
      <Icon className="g-wx-now__icon" size={104} strokeWidth={1.1} aria-hidden="true" />
      {typeof v === 'number' && <p className="g-wx-now__temp">{degrees(v, locale)}</p>}
      <p className="g-wx-now__condition">{sl('weather', entity.state)}</p>
      {span && <p className="g-wx-now__span">{span}</p>}
      {next && <p className="g-wx-now__next">{next}</p>}
    </section>
  );
}

function Hours({ entity, hours, now }: { entity: HassEntity; hours: readonly WeatherForecast[]; now: number }) {
  const t = useT();
  const locale = useLocale();
  const sl = useStateLabel();
  const title = t('glas.weather.hourly');
  return (
    <WeatherCard icon={Clock} title={title} className="g-wx-hours">
      {/* the arrow keys scroll it */}
      <div className="g-wx-hours__scroll" tabIndex={0} role="group" aria-label={title}>
        <ul>
          {hours.map((h, i) => {
            const at = Date.parse(h.datetime);
            const running = at <= now;
            const falls = amount(h.precipitation, entity, locale);
            const Icon = weatherIcon(h.condition);
            const spoken = [running ? t('glas.weather.now') : hour(at, locale), h.condition && sl('weather', h.condition), degrees(h.temperature, locale), falls];
            return (
              <li key={h.datetime} data-first={i === 0 || undefined}>
                <span className="g-wx-spoken">{spoken.filter(Boolean).join(', ')}</span>
                <span className="g-wx-hours__time" aria-hidden="true">{running ? t('glas.weather.now') : shortHour(at, locale)}</span>
                <Icon size={22} strokeWidth={1.9} aria-hidden="true" data-wet={falls ? true : undefined} />
                <span className="g-wx-hours__amount" aria-hidden="true">{falls}</span>
                <span className="g-wx-hours__temp" aria-hidden="true">{degrees(h.temperature, locale)}</span>
              </li>
            );
          })}
        </ul>
        <HoursCurve values={hours.map((h) => h.temperature)} />
      </div>
    </WeatherCard>
  );
}

/** The days, each with its low and high as a bar in the span of all of them; today's has a mark for now. */
function Days({ entity, days, now }: { entity: HassEntity; days: readonly WeatherForecast[]; now: number }) {
  const t = useT();
  const locale = useLocale();
  const sl = useStateLabel();
  const current = entity.attributes.temperature;
  const bars = weatherBars(days, typeof current === 'number' ? current : undefined);
  return (
    <WeatherCard icon={CalendarDays} title={t('glas.weather.days', { count: days.length })} className="g-wx-days">
      <ul>
        {days.map((d, i) => {
          const at = Date.parse(d.datetime);
          const name = dayName(at, now, t, locale);
          const falls = amount(d.precipitation, entity, locale);
          const Icon = weatherIcon(d.condition);
          const bar = bars[i];
          const spoken = [name, d.condition && sl('weather', d.condition), falls, highLow(d, t, locale) ?? degrees(d.temperature, locale)];
          return (
            <li key={d.datetime} data-today={new Date(at).toDateString() === new Date(now).toDateString() || undefined}>
              <span className="g-wx-spoken">{spoken.filter(Boolean).join(', ')}</span>
              <span className="g-wx-days__name" aria-hidden="true">{name}</span>
              {/* blue from more than a few drops on */}
              <Icon size={21} strokeWidth={1.75} aria-hidden="true" data-wet={(d.precipitation ?? 0) > 1 || undefined} />
              <span className="g-wx-days__amount" aria-hidden="true">{falls}</span>
              <span className="g-wx-days__low" aria-hidden="true">{d.templow !== undefined && degrees(d.templow, locale)}</span>
              {bar ? <TemperatureBar bar={bar} index={i} /> : <span />}
              <span className="g-wx-days__high" aria-hidden="true">{degrees(d.temperature, locale)}</span>
            </li>
          );
        })}
      </ul>
    </WeatherCard>
  );
}

function SunCard({ sun, now }: { sun: SunTimes; now: number }) {
  const t = useT();
  const locale = useLocale();
  return (
    <WeatherCard icon={Sunset} title={t('glas.weather.sun')} note={daylight(sun, now, t, locale)} className="g-wx-daylight">
      <SunArc sun={sun} now={now} />
      <div className="g-wx-daylight__times">
        <span>
          <Sunrise size={16} strokeWidth={1.75} aria-hidden="true" />
          <span className="g-wx-spoken">{t('glas.weather.sunrise')}, </span>{clock(sun.rise, locale)}
        </span>
        <span>
          <span className="g-wx-spoken">{t('glas.weather.sunset')}, </span>{clock(sun.set, locale)}
          <Sunset size={16} strokeWidth={1.75} aria-hidden="true" />
        </span>
      </div>
    </WeatherCard>
  );
}

const TILE_ICON: Record<WeatherTileKind, LucideIcon> = {
  wind: Wind, gusts: Wind, humidity: Droplets, uvIndex: Sun, pressure: Gauge, feelsLike: Thermometer, dewPoint: Thermometer,
  cloudCover: Cloud, visibility: Eye,
};

function Tiles({ tiles }: { tiles: readonly WeatherTile[] }) {
  const t = useT();
  if (tiles.length === 0) return null;
  return (
    <ul className="g-wx-tiles">
      {tiles.map(({ kind, title, value, unit, note, number }) => {
        const Icon = TILE_ICON[kind];
        const wind = kind === 'wind';
        return (
          <li key={kind} className="g-wx-tile">
            <span className="g-wx-tile__title"><Icon size={14} strokeWidth={2} aria-hidden="true" />{title}</span>
            <span className="g-wx-tile__main">
              <span className={wind ? 'g-wx-tile__wind' : undefined}>
                <span className="g-wx-tile__value">{value}</span>{unit && <> <span className="g-wx-tile__unit">{unit}</span></>}
              </span>
              {wind && number !== undefined && (
                <Compass bearing={number} letters={(['n', 'e', 's', 'w'] as const).map((p) => t(`glas.weather.compass.${p}`))} />
              )}
            </span>
            {kind === 'uvIndex' && number !== undefined && <UvScale index={number} />}
            {note && <span className="g-wx-tile__note">{note}</span>}
          </li>
        );
      })}
    </ul>
  );
}
