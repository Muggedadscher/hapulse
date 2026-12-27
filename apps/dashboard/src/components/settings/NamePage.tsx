/**
 * [fork] Settings → Name und Farbe, as the app's "SettingsLookPage": what the home is called, its accent colour and its
 * symbol. A choice holds at once, for everybody where the settings are shared; the small window on top shows it. The
 * symbol also drives favicon and home-screen icon (app/appIcon.ts).
 */

import { useRef } from 'react';
import type { CSSProperties } from 'react';
import { Activity, EyeOff, Palette, Shapes, Type, X } from 'lucide-react';
import { ACCENT_PRESETS, accentPresetOf, glasAccent } from '@hapulse/core';
import type { AccentPresetId } from '@hapulse/core';
import { effectiveMode, useSettingsStore } from '../../stores/settingsStore';
import { useIsManaged, useSettingsLocked } from '../../ha/managedHooks';
import { resolveMode } from '../../theme/themes';
import { useT } from '../../i18n/useT';
import type { TKey } from '../../i18n/useT';
import { APP_ICON_ALTERNATES, APP_ICON_IDS } from '../ui/PulseLogo';
import type { AppIconId } from '../ui/PulseLogo';
import { Card } from '../ui/Card';
import { SettingsGroup, useRadioKeys } from './parts';

const ICON_LABELS: Record<AppIconId, TKey> = {
  pulse: 'settings.appearance.appIcon.pulse',
  home: 'settings.appearance.appIcon.home',
  sparkles: 'settings.appearance.appIcon.sparkles',
  zap: 'settings.appearance.appIcon.zap',
  star: 'settings.appearance.appIcon.star',
  heart: 'settings.appearance.appIcon.heart',
  flame: 'settings.appearance.appIcon.flame',
  leaf: 'settings.appearance.appIcon.leaf',
};

const ACCENT_LABELS: Record<AccentPresetId, TKey> = {
  orange: 'settings.accent.orange',
  red: 'settings.accent.red',
  pink: 'settings.accent.pink',
  purple: 'settings.accent.purple',
  indigo: 'settings.accent.indigo',
  blue: 'settings.accent.blue',
  teal: 'settings.accent.teal',
  green: 'settings.accent.green',
};

const iconOf = (id: string | undefined): AppIconId => ((APP_ICON_IDS as readonly string[]).includes(id ?? '') ? (id as AppIconId) : 'pulse');

function Glyph({ id, size, strokeWidth }: { id: AppIconId; size: number; strokeWidth: number }) {
  const Icon = APP_ICON_ALTERNATES[id] ?? Activity;
  return <Icon size={size} strokeWidth={strokeWidth} aria-hidden="true" />;
}

export function NamePage() {
  const locked = useSettingsLocked();
  return (
    <fieldset className="managed-fieldset g-set-fields" disabled={locked}>
      <Preview />
      <NameGroup />
      <AccentGroup />
      <SymbolGroup />
    </fieldset>
  );
}

/** HAPulse in small: symbol and name, a chosen and another pill, a card. */
function Preview() {
  const t = useT();
  const managed = useIsManaged();
  const name = useSettingsStore((s) => s.appName);
  const icon = useSettingsStore((s) => iconOf(s.appIcon));
  const hidden = useSettingsStore((s) => s.appIconHidden);
  return (
    <Card className="g-look">
      <span className="g-look__window" aria-hidden="true">
        <span className="g-look__name">
          {!hidden && <span key={icon} className="g-look__icon"><Glyph id={icon} size={17} strokeWidth={2.4} /></span>}
          <span className="g-look__text">{name?.trim() || 'HAPulse'}</span>
        </span>
        <span className="g-look__pills"><i /><i /></span>
        <span className="g-look__card" />
      </span>
      <p className="g-look__say">{t(managed ? 'manage.name.preview' : 'manage.name.previewMine')}</p>
    </Card>
  );
}

function NameGroup() {
  const t = useT();
  const appName = useSettingsStore((s) => s.appName);
  const setAppName = useSettingsStore((s) => s.setAppName);
  const field = useRef<HTMLInputElement>(null);
  return (
    <SettingsGroup icon={<Type size={18} strokeWidth={2} />} title={t('manage.device.name')}>
      <div className="g-look__field">
        <input
          ref={field}
          type="text"
          className="g-set-row g-set-field"
          placeholder="HAPulse"
          autoComplete="off"
          enterKeyHint="done"
          value={appName ?? ''}
          onChange={(e) => setAppName(e.target.value)}
          onKeyDown={(e) => { if (e.key === 'Enter') e.currentTarget.blur(); }}
          maxLength={40}
          aria-label={t('settings.appearance.appName.label')}
        />
        {appName && (
          <button
            type="button"
            className="g-look__clear"
            aria-label={t('manage.device.clear')}
            onClick={() => {
              setAppName('');
              field.current?.focus();
            }}
          >
            <X size={12} strokeWidth={3} aria-hidden="true" />
          </button>
        )}
      </div>
    </SettingsGroup>
  );
}

function AccentGroup() {
  const t = useT();
  const accentHue = useSettingsStore((s) => s.accentHue);
  const setAccentHue = useSettingsStore((s) => s.setAccentHue);
  const resolved = resolveMode(useSettingsStore(effectiveMode));
  const preset = accentPresetOf(accentHue);
  // a colour from the former hue slider that is none of the eight stays, as a ninth dot, until another is chosen
  const dots: { key: string; hue: number | undefined; label: string }[] = [
    ...ACCENT_PRESETS.map((p) => ({ key: p.id, hue: p.hue, label: t(ACCENT_LABELS[p.id]) })),
    ...(preset === null ? [{ key: 'custom', hue: accentHue, label: t('settings.accent.custom') }] : []),
  ];
  const chosen = dots.findIndex((d) => d.key === (preset ?? 'custom'));
  const keys = useRadioKeys(dots.length, chosen);
  return (
    <SettingsGroup icon={<Palette size={18} strokeWidth={2} />} title={t('settings.appearance.accent.label')}>
        <div className="g-dots" role="radiogroup" aria-label={t('settings.appearance.accent.label')} {...keys.group}>
          {dots.map((d, i) => (
            <button
              key={d.key}
              type="button"
              role="radio"
              aria-checked={i === chosen}
              aria-label={d.label}
              title={d.label}
              tabIndex={keys.tabIndex(i)}
              className="g-dots__dot"
              data-accent={d.key}
              style={{ '--g-dot': glasAccent(d.hue, resolved).accent } as CSSProperties}
              onClick={() => setAccentHue(d.hue)}
            />
          ))}
        </div>
    </SettingsGroup>
  );
}

function SymbolGroup() {
  const t = useT();
  const appIcon = useSettingsStore((s) => s.appIcon);
  const hidden = useSettingsStore((s) => s.appIconHidden);
  const setAppIcon = useSettingsStore((s) => s.setAppIcon);
  const setHidden = useSettingsStore((s) => s.setAppIconHidden);
  const tiles: (AppIconId | 'none')[] = [...APP_ICON_IDS, 'none'];
  const chosen = tiles.indexOf(hidden ? 'none' : iconOf(appIcon));
  const keys = useRadioKeys(tiles.length, chosen);
  const choose = (id: AppIconId | 'none') => {
    setHidden(id === 'none');
    if (id !== 'none') setAppIcon(id === 'pulse' ? undefined : id);
  };
  return (
    <SettingsGroup icon={<Shapes size={18} strokeWidth={2} />} title={t('settings.appearance.appIcon.label')} foot={t('manage.name.foot')}>
      <div className="g-appicons" role="radiogroup" aria-label={t('settings.appearance.appIcon.label')} {...keys.group}>
        {tiles.map((id, i) => {
          const label = t(id === 'none' ? 'settings.appearance.appIcon.none' : ICON_LABELS[id]!);
          return (
            <button
              key={id}
              type="button"
              role="radio"
              aria-checked={i === chosen}
              aria-label={label}
              title={label}
              tabIndex={keys.tabIndex(i)}
              className="g-appicons__opt"
              data-icon={id}
              onClick={() => choose(id)}
            >
              {id === 'none' ? <EyeOff size={22} strokeWidth={2} aria-hidden="true" /> : <Glyph id={id} size={22} strokeWidth={2} />}
            </button>
          );
        })}
      </div>
    </SettingsGroup>
  );
}
