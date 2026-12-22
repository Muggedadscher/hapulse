/**
 * [fork] Settings → Name und Symbol (draft 2): the app's name and its symbol as small home-screen tiles with their
 * names; the chosen one is raised a little. The symbol also drives favicon and home-screen icon (app/appIcon.ts).
 */

import { EyeOff, Shapes, Type } from 'lucide-react';
import { useSettingsStore } from '../../stores/settingsStore';
import { useSettingsLocked } from '../../ha/managedHooks';
import { useT } from '../../i18n/useT';
import type { TKey } from '../../i18n/useT';
import { APP_ICON_IDS, PulseLogo } from '../ui/PulseLogo';
import type { AppIconId } from '../ui/PulseLogo';
import { SettingsGroup, useRadioKeys, useSharedFoot } from './parts';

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

export function NamePage() {
  const t = useT();
  const locked = useSettingsLocked();
  const foot = t(useSharedFoot(false));
  const appName = useSettingsStore((s) => s.appName);
  const appIcon = useSettingsStore((s) => s.appIcon);
  const hidden = useSettingsStore((s) => s.appIconHidden);
  const setAppName = useSettingsStore((s) => s.setAppName);
  const setAppIcon = useSettingsStore((s) => s.setAppIcon);
  const setHidden = useSettingsStore((s) => s.setAppIconHidden);

  const active: AppIconId = (APP_ICON_IDS as readonly string[]).includes(appIcon ?? '') ? (appIcon as AppIconId) : 'pulse';
  const tiles: (AppIconId | 'none')[] = [...APP_ICON_IDS, 'none'];
  const chosen = tiles.indexOf(hidden ? 'none' : active);
  const keys = useRadioKeys(tiles.length, chosen);
  const choose = (id: AppIconId | 'none') => {
    setHidden(id === 'none');
    if (id !== 'none') setAppIcon(id === 'pulse' ? undefined : id);
  };

  return (
    <fieldset className="managed-fieldset g-set-fields" disabled={locked}>
      <SettingsGroup icon={<Type size={18} strokeWidth={2} />} title={t('settings.appearance.appName.label')}>
        <div className="settings-card__row">
          <input
            type="text"
            className="settings-text-input"
            placeholder="HAPulse"
            value={appName ?? ''}
            onChange={(e) => setAppName(e.target.value)}
            maxLength={40}
            aria-label={t('settings.appearance.appName.label')}
          />
        </div>
      </SettingsGroup>
      <SettingsGroup icon={<Shapes size={18} strokeWidth={2} />} title={t('settings.appearance.appIcon.label')} foot={foot}>
        <div className="g-appicons" role="radiogroup" aria-label={t('settings.appearance.appIcon.label')} {...keys.group}>
          {tiles.map((id, i) => (
            <button
              key={id}
              type="button"
              role="radio"
              aria-checked={i === chosen}
              tabIndex={keys.tabIndex(i)}
              className="g-appicons__opt"
              data-icon={id}
              onClick={() => choose(id)}
            >
              <span className="g-appicons__tile" aria-hidden="true">
                {id === 'none' ? <span className="g-appicons__none"><EyeOff size={24} strokeWidth={1.75} /></span> : <PulseLogo size={60} icon={id} />}
              </span>
              <span className="g-appicons__name">{t((id !== 'none' && ICON_LABELS[id]) || 'settings.appearance.appIcon.none')}</span>
            </button>
          ))}
        </div>
      </SettingsGroup>
    </fieldset>
  );
}
