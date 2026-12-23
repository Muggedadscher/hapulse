/**
 * ScenesCard — favorited scenes as quick-activate tiles.
 * Shows up to 4 in a 2×2 grid; scrolls horizontally when more than 4 are favorited.
 */
import React, { useCallback, useId, useState } from 'react'; // [fork] useId, useState
import { useNavigate } from 'react-router';
import {
  Sparkles, Sun, Moon, Coffee, Tv, Music2, Sunset, PartyPopper, BookOpen, ChevronRight, Star,
} from 'lucide-react';
import { useShallow } from 'zustand/react/shallow';
import { Card } from '../ui/Card';
import type { HassEntityMap } from '@hapulse/core';
import { activeSceneIds, sceneMembers } from '@hapulse/core'; // [fork] active scene (Glas Etappe 4, K77)
import { GlasMenuTarget } from '../glas/GlasMenuTarget'; // [fork] Glas context menu (K81)
import { glasSceneTone } from '../glas/home/sceneTone'; // [fork]
import { SceneRing } from '../glas/home/SceneRing'; // [fork]
import { callService } from '../../ha/service';
import { useSettingsStore } from '../../stores/settingsStore';
import { useT } from '../../i18n/useT';
import { useEntityName } from '../../lib/entityName'; // [fork]
import './ScenesCard.css';

interface ScenesCardProps {
  entities: HassEntityMap;
}

/** Pick an icon by scene name keywords */
function sceneIcon(name: string): React.ReactNode {
  const n = name.toLowerCase();
  if (n.includes('morning') || n.includes('sunrise') || n.includes('wake')) return <Sun size={18} strokeWidth={1.75} />;
  if (n.includes('night') || n.includes('sleep') || n.includes('bed')) return <Moon size={18} strokeWidth={1.75} />;
  if (n.includes('relax') || n.includes('chill') || n.includes('calm')) return <Sunset size={18} strokeWidth={1.75} />;
  if (n.includes('movie') || n.includes('cinema') || n.includes('tv')) return <Tv size={18} strokeWidth={1.75} />;
  if (n.includes('music') || n.includes('party')) return <PartyPopper size={18} strokeWidth={1.75} />;
  if (n.includes('read') || n.includes('study') || n.includes('focus')) return <BookOpen size={18} strokeWidth={1.75} />;
  if (n.includes('coffee') || n.includes('breakfast')) return <Coffee size={18} strokeWidth={1.75} />;
  if (n.includes('concert') || n.includes('audio') || n.includes('sound')) return <Music2 size={18} strokeWidth={1.75} />;
  return <Sparkles size={18} strokeWidth={1.75} />;
}

export function ScenesCard({ entities }: ScenesCardProps) {
  const nameOf = useEntityName(); // [fork]
  const navigate = useNavigate();
  const t = useT();
  const favorites = useSettingsStore(useShallow((s) => s.customization.favorites));

  const scenes = Object.values(entities)
    .filter((e) => e.entity_id.startsWith('scene.') && favorites.includes(e.entity_id));
  const active = activeSceneIds(scenes, entities, Date.now()); // [fork]
  const uid = useId(); // [fork] subtitle ids
  // [fork] Glas: the scene tapped last pulses and sweeps its ring; a/b restarts the animation on every tap
  const [tap, setTap] = useState<{ id: string; n: number } | null>(null);

  const handleActivate = useCallback((entityId: string) => {
    setTap((t) => ({ id: entityId, n: (t?.n ?? 0) + 1 })); // [fork]
    void callService('scene', 'turn_on', {}, { entity_id: entityId });
  }, []);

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
            const haName = (scene.attributes.friendly_name ?? scene.entity_id.split('.')[1]!).replace(/_/g, ' '); // [fork] picks the icon
            const name = nameOf(scene, haName); // [fork]
            const isActive = active.has(scene.entity_id); // [fork]
            const members = sceneMembers(scene).length; // [fork]
            const subId = `${uid}-${i}`; // [fork]
            return (
              <GlasMenuTarget key={scene.entity_id} entityId={scene.entity_id} name={name /* [fork] */}>
              <button
                key={scene.entity_id}
                className="scene-tile"
                onClick={() => handleActivate(scene.entity_id)}
                aria-label={t('home.scenes.activateAria', { name })}
                aria-describedby={isActive || members > 0 ? subId : undefined /* [fork] */}
                data-active={isActive || undefined /* [fork] */}
                data-tone={glasSceneTone(sceneIcon(haName), i) /* [fork] */}
                data-swept={tap?.id === scene.entity_id ? (tap.n % 2 ? 'a' : 'b') : undefined /* [fork] */}
                type="button"
              >
                <span className="scene-tile__icon" aria-hidden="true">{/* [fork] Glas: colours by CSS */}
                  {sceneIcon(haName) /* [fork] */}
                  {isActive && <SceneRing />}{/* [fork] */}
                </span>
                <span className="scene-tile__name">{name}</span>
                {(isActive || members > 0) && ( // [fork] subtitle: "Aktiv" or "5 Geräte"
                  <span className="scene-tile__sub" id={subId}>
                    {isActive ? t('home.scenes.active') : t('home.scenes.members', { count: members })}
                  </span>
                )}
              </button>
              {/* [fork] */}</GlasMenuTarget>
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
