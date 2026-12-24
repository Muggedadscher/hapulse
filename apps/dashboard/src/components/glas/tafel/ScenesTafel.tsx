/**
 * [fork] The scenes page's head (plan docs/glas/PLAN-TAFELN.md; the native app's `ScenesTafelCard`): the scene used last
 * with its symbol in its colour, its room and how long ago, "Aktiv" while it still holds, then the counts in one row —
 * scenes, used today, rooms. Without any use the head says so ("Zuletzt genutzt · Nie").
 */

import React from 'react';
import { Sparkles } from 'lucide-react';
import { formatNumber, sceneActivatedAt, sceneTone } from '@hapulse/core';
import { Card } from '../../ui/Card';
import { SceneIcon } from '../../scenes/SceneIcon';
import type { SceneItem } from '../../scenes/SceneRoomCard';
import { sceneHaName, sceneTimeText } from '../../scenes/sceneText';
import { useLocale, useT } from '../../../i18n/useT';
import { SceneRing } from '../home/SceneRing';
import { TafelGrid, TafelHead } from './Tafel';

interface ScenesTafelProps {
  last: SceneItem | undefined;
  isActive: boolean;
  total: number;
  today: number;
  roomCount: number;
  now: number;
}

export function ScenesTafel({ last, isActive, total, today, roomCount, now }: ScenesTafelProps) {
  const t = useT();
  const locale = useLocale();
  const n = (v: number) => formatNumber(v, locale, { maxDecimals: 0 });
  const haName = last && sceneHaName(last.scene);

  return (
    <Card className="scene-hero-card g-tafel">
      {last && haName ? (
        <TafelHead
          badge={
            <span
              className="g-tafel__badge g-scene-tone"
              data-tone={sceneTone(haName, last.index)}
              data-active={isActive || undefined}
              aria-hidden="true"
            >
              <SceneIcon name={haName} size={28} />
              {isActive && <SceneRing />}
            </span>
          }
          tone="none"
          kicker={t('scenes.hero.lastUsed')}
          title={last.name}
          sub={[last.room, sceneTimeText(t, locale, sceneActivatedAt(last.scene), now)].filter(Boolean).join(' · ')}
          pill={isActive ? t('home.scenes.active') : undefined}
        />
      ) : (
        <TafelHead
          icon={<Sparkles size={28} strokeWidth={1.75} />}
          tone="none"
          kicker={t('scenes.hero.lastUsed')}
          title={t('scenes.time.never')}
        />
      )}
      <TafelGrid
        min={88}
        max={3}
        items={[
          { key: 'total', label: t('scenes.title'), value: n(total) },
          { key: 'today', label: t('scenes.hero.statUsedToday'), value: n(today) },
          { key: 'rooms', label: t('scenes.hero.roomLabel', { count: roomCount }), value: n(roomCount) },
        ]}
      />
    </Card>
  );
}
