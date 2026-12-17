/**
 * [fork] Settings → Appearance: the Glas strength and "Transparenz reduzieren". Both are GLOBAL customization fields:
 * under the admin management the admin's choice applies to every user and device; per device only light/dark can
 * differ (docs/GLAS-PLAN.md §7.3, E1/E2). Shown to everybody (plan docs/glas/PLAN-ETAPPE-7.md K111); only admins change
 * them (E1, E2): non-admins see them read-only — under the admin management (`locked`) with its hint, without it with
 * "nur Administratoren".
 *
 * Since 2026-12-17 there is no style row any more: Klassisch is being removed, the style is always Glas. The choices are
 * segments with manual activation (they write; plan docs/glas/PLAN-ETAPPE-5.md K92).
 */

import { Blend, Contrast } from 'lucide-react';
import type { GlasStrength } from '@hapulse/core';
import { useSettingsStore } from '../../stores/settingsStore';
import { useCanEdit } from '../../ha/hooks';
import { normalizeGlassStrength } from '../../theme/glasAppearance';
import { Segment } from '../glas/Segment';
import { useT } from '../../i18n/useT';
import type { TKey } from '../../i18n/useT';
import './GlobalSettings.css';

const STRENGTH_OPTIONS: { id: GlasStrength; labelKey: TKey }[] = [
  { id: 'clear', labelKey: 'glas.strength.clear' },
  { id: 'tinted', labelKey: 'glas.strength.tinted' },
  { id: 'opaque', labelKey: 'glas.strength.opaque' },
];

export function StyleSettings({ locked, managed }: { locked: boolean; managed: boolean }) {
  const t = useT();
  const canEdit = useCanEdit();
  const glassStrength = useSettingsStore((s) => normalizeGlassStrength(s.customization.glassStrength));
  const reduceTransparency = useSettingsStore((s) => s.customization.reduceTransparency === true);
  const updateCustomization = useSettingsStore((s) => s.updateCustomization);

  return (
    <fieldset className="managed-fieldset" disabled={locked || !canEdit}>
      <div className="settings-card__row settings-card__row--inline">
        <span className="settings-card__row-label">
          <span className="settings-card__icon-chip" style={{ background: 'var(--info-soft)', color: 'var(--info)' }}>
            <Blend size={14} strokeWidth={1.75} />
          </span>
          {t('glas.strength.label')}
        </span>
        <Segment
          className="g-seg--settings"
          label={t('glas.strength.groupAria')}
          value={glassStrength}
          onChange={(id) => updateCustomization({ glassStrength: id })}
          activation="manual"
          options={STRENGTH_OPTIONS.map((o) => ({ value: o.id, label: t(o.labelKey) }))}
        />
        {(managed || !canEdit) && (
          <p className="managed-row-hint">{managed ? t('globalSettings.mode.hintGlobal') : t('glas.style.adminOnly')}</p>
        )}
      </div>

      <div className="settings-card__row settings-card__row--inline">
        <span className="settings-card__row-label">
          <span className="settings-card__icon-chip" style={{ background: 'var(--info-soft)', color: 'var(--info)' }}>
            <Contrast size={14} strokeWidth={1.75} />
          </span>
          {t('glas.reduceTransparency.label')}
        </span>
        <button
          type="button"
          role="switch"
          aria-checked={reduceTransparency}
          aria-label={t('glas.reduceTransparency.label')}
          className={`admin-toggle${reduceTransparency ? ' admin-toggle--on' : ''}`}
          onClick={() => updateCustomization({ reduceTransparency: !reduceTransparency })}
        >
          <span className="admin-toggle__thumb" />
        </button>
        <p className="managed-row-hint">{t('glas.reduceTransparency.hint')}</p>
      </div>
    </fieldset>
  );
}
