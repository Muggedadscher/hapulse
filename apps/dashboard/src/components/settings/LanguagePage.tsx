/** [fork] Settings → Sprache: a list with a check mark, each language by its own name. Per user (settingsScope.ts). */

import { Check } from 'lucide-react';
import { LOCALES, LOCALE_LABELS } from '@hapulse/core';
import type { Locale } from '@hapulse/core';
import { useSettingsStore } from '../../stores/settingsStore';
import { useT } from '../../i18n/useT';
import { SettingsGroup, useRadioKeys } from './parts';

export function LanguagePage() {
  const t = useT();
  const language = useSettingsStore((s) => s.language);
  const setLanguage = useSettingsStore((s) => s.setLanguage);
  const options: { id: Locale | 'auto'; label: string }[] = [
    { id: 'auto', label: t('settings.value.auto') },
    ...LOCALES.map((l) => ({ id: l, label: LOCALE_LABELS[l] })),
  ];
  const chosen = options.findIndex((o) => o.id === language);
  const keys = useRadioKeys(options.length, chosen);
  return (
    <SettingsGroup foot={t('settings.foot.mine')}>
      <div role="radiogroup" aria-label={t('settings.language.groupAria')} {...keys.group}>
        {options.map((o, i) => (
          <button
            key={o.id}
            type="button"
            role="radio"
            aria-checked={i === chosen}
            tabIndex={keys.tabIndex(i)}
            lang={o.id === 'auto' ? undefined : o.id}
            className="g-set-row"
            data-language={o.id}
            onClick={() => setLanguage(o.id)}
          >
            <span className="g-set-row__label">{o.label}</span>
            {i === chosen && <Check className="g-set-row__check" size={20} strokeWidth={2.25} aria-hidden="true" />}
          </button>
        ))}
      </div>
    </SettingsGroup>
  );
}
