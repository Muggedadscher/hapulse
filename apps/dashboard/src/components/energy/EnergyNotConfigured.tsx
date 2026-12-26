/**
 * [fork] EnergyNotConfigured — Home Assistant has no energy dashboard yet: what is missing and the way to Home
 * Assistant's energy settings. One card for both places (GLAS-DESIGN §7.31): the energy page shows it on its own, the
 * overview (`overview`, EnergyGlas) under its card title "Energie", with the short text and button. Own file so the
 * overview doesn't load the energy page's cards.
 */

import { ExternalLink, Zap } from 'lucide-react';
import { useT } from '../../i18n/useT';
import { Card } from '../ui/Card';
import './EnergyNotConfigured.css';

export function EnergyNotConfigured({ haUrl, overview = false }: { haUrl: string; overview?: boolean }) {
  const t = useT();
  const setupUrl = haUrl ? `${haUrl.replace(/\/+$/, '')}/config/energy` : null;
  const Title = overview ? 'h3' : 'h2';
  return (
    <Card className={`energy-empty-state${overview ? ' energy-empty-state--overview' : ''}`}>
      <span className="energy-empty-state__icon" aria-hidden="true">
        <Zap size={32} strokeWidth={1.5} />
      </span>
      <Title className="energy-empty-state__title">{t('energy.notConfigured.title')}</Title>
      <p className="energy-empty-state__desc">
        {t(overview ? 'home.energy.promptText' : 'energy.notConfigured.description')}
      </p>
      {setupUrl && (
        <a className="energy-empty-state__btn" href={setupUrl} target="_blank" rel="noreferrer noopener">
          {t(overview ? 'home.energy.promptButton' : 'energy.notConfigured.openSettings')}
          <ExternalLink size={15} strokeWidth={2} />
        </a>
      )}
    </Card>
  );
}
