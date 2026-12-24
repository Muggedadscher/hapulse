/**
 * ScenesCard — favorited scenes as quick-activate tiles.
 * Shows up to 4 in a 2×2 grid; scrolls horizontally when more than 4 are favorited.
 */
import React from 'react';
import { useNavigate } from 'react-router';
import { ChevronRight, Sparkles, Star } from 'lucide-react';
import { useShallow } from 'zustand/react/shallow';
import { Card } from '../ui/Card';
import type { HassEntityMap } from '@hapulse/core';
import { activeSceneIds } from '@hapulse/core'; // [fork] active scene (Glas Etappe 4, K77)
import { SceneTile } from '../scenes/SceneTile'; // [fork]
import { sceneHaName } from '../scenes/sceneText'; // [fork]
import { useSettingsStore } from '../../stores/settingsStore';
import { useT } from '../../i18n/useT';
import { useEntityName } from '../../lib/entityName'; // [fork]
import './ScenesCard.css';

interface ScenesCardProps {
  entities: HassEntityMap;
}

export function ScenesCard({ entities }: ScenesCardProps) {
  const nameOf = useEntityName(); // [fork]
  const navigate = useNavigate();
  const t = useT();
  const favorites = useSettingsStore(useShallow((s) => s.customization.favorites));

  const scenes = Object.values(entities)
    .filter((e) => e.entity_id.startsWith('scene.') && favorites.includes(e.entity_id));
  const active = activeSceneIds(Object.values(entities), entities, Date.now()); // [fork]

  const scrollable = scenes.length > 4;

  return (
    <Card className={`scenes-card${scenes.length > 0 ? ' card--scroll-body' : ''}`}>{/* [fork] */}
      <div className="scenes-card__header">
        <div className="scenes-card__title-row">
          <span className="scenes-card__icon-chip" aria-hidden="true">
            <Sparkles size={16} strokeWidth={1.75} />
          </span>
          <span className="scenes-card__title">{t('home.scenes.title')}</span>
        </div>
        <button
          className="scenes-card__link"
          onClick={() => void navigate('/scenes')}
          type="button"
          aria-label={t('home.scenes.viewAllAria')}
        >
          {t('home.scenes.allScenes')}
          <ChevronRight size={14} strokeWidth={2} />
        </button>
      </div>

      {scenes.length > 0 ? (
        <div className={`card-scroll-body ${scrollable ? 'scenes-card__scroll-track' : 'scenes-card__grid'}`}>
          {scenes.map((scene, i) => {
            const name = nameOf(scene, sceneHaName(scene)); // [fork]
            return ( // [fork] the tile is shared with the room and the scenes page
              <SceneTile
                key={scene.entity_id}
                scene={scene}
                name={name}
                index={i}
                isActive={active.has(scene.entity_id)}
                label={t('home.scenes.activateAria', { name })}
              />
            );
          })}
        </div>
      ) : (
        <div className="scenes-card__empty">
          <Star size={28} strokeWidth={1.5} className="scenes-card__empty-icon" />
          <p className="scenes-card__empty-text">{t('home.scenes.emptyTitle')}</p>
          <p className="scenes-card__empty-sub">
            {t('home.scenes.emptyDescription')}
          </p>
        </div>
      )}
    </Card>
  );
}
