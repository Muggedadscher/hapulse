/** [fork] A group on the pages behind "System": its title with a count beside it, then its list(s). */

import type { ReactNode } from 'react';
import { Card } from '../ui/Card';
import { SettingsTitle } from '../settings/parts';

export function SystemGroup({ title, note, children, card = true }: { title: string; note?: string | undefined; children: ReactNode; card?: boolean }) {
  return (
    <section className="settings-page__section g-sys-group">
      <div className="g-sys-group__head">
        <SettingsTitle>{title}</SettingsTitle>
        {note && <span className="g-sys-group__note">{note}</span>}
      </div>
      {card ? <Card className="settings-card">{children}</Card> : children}
    </section>
  );
}
