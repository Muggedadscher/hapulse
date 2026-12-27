/**
 * [fork] Settings → Darstellung (draft 2): three small overviews for light, dark and automatic (this device only,
 * Jannick 2026-12-22), the Glas strength with "Transparenz reduzieren" (the accent is on "Name und Farbe"). The small overviews
 * carry the real Glas variables of their mode (`glasCssVars`), so an accent, a strength or the reduced transparency
 * shows in them at once.
 */

import { useMemo } from 'react';
import type { CSSProperties } from 'react';
import { Check, Layers, SunMoon } from 'lucide-react';
import { glasCssVars, homeName } from '@hapulse/core';
import type { GlasStrength } from '@hapulse/core';
import { useEntityStore } from '../../stores/entityStore';
import { effectiveMode, useSettingsStore } from '../../stores/settingsStore';
import { useCanEdit } from '../../ha/hooks';
import { useSettingsLocked } from '../../ha/managedHooks';
import { effectiveStrength, normalizeGlassStrength, readMediaEnv } from '../../theme/glasAppearance';
import type { ThemeMode } from '../../theme/themes';
import { Segment } from '../glas/Segment';
import { SettingsSwitch } from '../../doorbell/DoorbellSettings';
import { useT } from '../../i18n/useT';
import type { TKey } from '../../i18n/useT';
import { SettingsGroup, useRadioKeys, useSharedFoot } from './parts';

const MODES: { id: ThemeMode; labelKey: TKey }[] = [
  { id: 'light', labelKey: 'settings.appearance.mode.light' },
  { id: 'dark', labelKey: 'settings.appearance.mode.dark' },
  { id: 'auto', labelKey: 'settings.value.auto' },
];

const STRENGTHS: { id: GlasStrength; labelKey: TKey }[] = [
  { id: 'clear', labelKey: 'glas.strength.clear' },
  { id: 'tinted', labelKey: 'glas.strength.tinted' },
  { id: 'opaque', labelKey: 'glas.strength.opaque' },
];

export function AppearancePage() {
  return (
    <>
      <ModeGroup />
      <GlassGroup />
    </>
  );
}

/** The overview in small: the home's name, chips, a card with an accent button, a second card and the glass tab bar over it. */
function MiniOverview({ vars, strength }: { vars: Record<string, string>; strength: GlasStrength }) {
  const appName = useSettingsStore((s) => s.appName);
  const name = useEntityStore((s) => homeName(s.entities, appName));
  return (
    <span className="g-mini" data-strength={strength} style={vars as CSSProperties}>
      <span className="g-mini__hello">{name}</span>
      <span className="g-mini__chips"><i /><i /></span>
      <span className="g-mini__card"><i className="g-mini__line" /><i className="g-mini__accent" /></span>
      <span className="g-mini__card g-mini__card--low"><i className="g-mini__accent" /></span>
      <span className="g-mini__bar" />
    </span>
  );
}

function ModeGroup() {
  const t = useT();
  const mode = useSettingsStore(effectiveMode);
  const setMode = useSettingsStore((s) => s.setModeOverride);
  const accentHue = useSettingsStore((s) => s.accentHue);
  const glassStrength = useSettingsStore((s) => normalizeGlassStrength(s.customization.glassStrength));
  const reduceTransparency = useSettingsStore((s) => s.customization.reduceTransparency === true);
  const strength = effectiveStrength({ glassStrength, reduceTransparency }, readMediaEnv());
  const [light, dark] = useMemo(
    () => (['light', 'dark'] as const).map((m) => glasCssVars({ mode: m, accentHue, strength })) as [Record<string, string>, Record<string, string>],
    [accentHue, strength],
  );
  const chosen = MODES.findIndex((m) => m.id === mode);
  const keys = useRadioKeys(MODES.length, chosen);

  return (
    <SettingsGroup icon={<SunMoon size={18} strokeWidth={2} />} title={t('settings.look.title')} foot={t('settings.foot.device')}>
      <div className="g-modes" role="radiogroup" aria-label={t('settings.appearance.mode.groupAria')} {...keys.group}>
        {MODES.map((m, i) => (
          <button
            key={m.id}
            type="button"
            role="radio"
            aria-checked={i === chosen}
            tabIndex={keys.tabIndex(i)}
            className="g-modes__opt"
            data-mode={m.id}
            onClick={() => setMode(m.id)}
          >
            <span className="g-modes__pic" aria-hidden="true">
              {m.id !== 'dark' && <MiniOverview vars={light} strength={strength} />}
              {m.id === 'dark' && <MiniOverview vars={dark} strength={strength} />}
              {m.id === 'auto' && <span className="g-modes__half"><MiniOverview vars={dark} strength={strength} /></span>}
            </span>
            <span className="g-modes__name">{t(m.labelKey)}</span>
            <span className="g-modes__radio" aria-hidden="true">{i === chosen && <Check size={13} strokeWidth={3} />}</span>
          </button>
        ))}
      </div>
    </SettingsGroup>
  );
}

function GlassGroup() {
  const t = useT();
  const locked = useSettingsLocked();
  const canEdit = useCanEdit();
  const foot = useSharedFoot(true);
  const strength = useSettingsStore((s) => normalizeGlassStrength(s.customization.glassStrength));
  const reduce = useSettingsStore((s) => s.customization.reduceTransparency === true);
  const update = useSettingsStore((s) => s.updateCustomization);
  return (
    <SettingsGroup icon={<Layers size={18} strokeWidth={2} />} title={t('glas.style.glas')} foot={t(foot)}>
      <fieldset className="managed-fieldset" disabled={locked || !canEdit}>
        <div className="settings-card__row settings-card__row--inline g-set-row--segment">
          <span className="settings-card__row-label">{t('settings.look.strength')}</span>
          <Segment
            className="g-seg--settings"
            label={t('glas.strength.groupAria')}
            value={strength}
            onChange={(id) => update({ glassStrength: id })}
            activation="manual"
            options={STRENGTHS.map((o) => ({ value: o.id, label: t(o.labelKey) }))}
          />
        </div>
        <div className="settings-card__row settings-card__row--inline">
          <span className="settings-card__row-label">{t('glas.reduceTransparency.label')}</span>
          <SettingsSwitch checked={reduce} onChange={(v) => update({ reduceTransparency: v })} label={t('glas.reduceTransparency.label')} />
        </div>
      </fieldset>
    </SettingsGroup>
  );
}
