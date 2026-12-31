/**
 * [fork] "Letzte Aktivität": the scenes used last, each with its room and when, as in the native app
 * (`ScenesActivityCard`). A tap opens the scene's details, a long press or a right click its menu. How many ran today
 * stands in the tafel only.
 */

import React from 'react';
import { ChevronRight, Clock } from 'lucide-react';
import { sceneActivatedAt, sceneTone } from '@hapulse/core';
import { useLocale, useT } from '../../i18n/useT';
import { useUIStore } from '../../stores/uiStore';
import { GlasMenuTarget } from '../glas/GlasMenuTarget';
import { Card } from '../ui/Card';
import { SceneIcon } from './SceneIcon';
import type { SceneItem } from './SceneRoomCard';
import { sceneHaName, sceneTimeText } from './sceneText';
import './SceneActivityFeed.css';

interface SceneActivityFeedProps {
  /** the scenes used last, the last one first */
  items: SceneItem[];
  now: number;
}

export function SceneActivityFeed({ items, now }: SceneActivityFeedProps) {
  const t = useT();
  const locale = useLocale();
  const openEntityDetail = useUIStore((s) => s.openEntityDetail);
  return (
    <Card className="scene-feed-card">
      <div className="scene-feed-card__header">
        <div className="scene-feed-card__title-row">
          <span className="scene-feed-card__icon-chip" aria-hidden="true">
            <Clock size={15} strokeWidth={1.75} />
          </span>
          <span className="scene-feed-card__title">{t('scenes.activity.title')}</span>
        </div>
      </div>

      <ul className="scene-feed-card__list" data-level="rows" data-level-least={3} aria-label={t('scenes.activity.listAria')}>
        {items.map(({ scene, name, room, index }) => {
          const haName = sceneHaName(scene);
          const time = sceneTimeText(t, locale, sceneActivatedAt(scene), now);
          return (
            <li key={scene.entity_id}>
              <GlasMenuTarget entityId={scene.entity_id} name={name}>
                <button type="button" className="scene-feed-row" onClick={() => openEntityDetail(scene.entity_id)}>
                  <span className="scene-feed-row__icon g-scene-tone" data-tone={sceneTone(haName, index)} aria-hidden="true">
                    <SceneIcon name={haName} size={18} />
                  </span>
                  <span className="scene-feed-row__info">
                    <span className="scene-feed-row__name">{name}</span>
                    {room && <span className="scene-feed-row__room">{room}</span>}
                  </span>
                  <span className="scene-feed-row__time" aria-label={t('scenes.activity.activatedAria', { time })}>
                    {time}
                  </span>
                  <ChevronRight className="scene-feed-row__chevron" size={16} strokeWidth={2.5} aria-hidden="true" />
                </button>
              </GlasMenuTarget>
            </li>
          );
        })}
      </ul>
    </Card>
  );
}
