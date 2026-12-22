/**
 * [fork] Settings → Geräte: rename, hide and favour entities, by room, with a search. Upstream's window "Entitäten
 * bearbeiten" as a page of its own (draft 2); the list is built a moment after the page, it can be long.
 */

import { useCallback, useEffect, useState } from 'react';
import { useShallow } from 'zustand/react/shallow';
import { ChevronDown } from 'lucide-react';
import type { HassEntity } from '@hapulse/core';
import { useRooms } from '../../ha/hooks';
import { useEntityStore } from '../../stores/entityStore';
import { useSettingsStore } from '../../stores/settingsStore';
import { useT } from '../../i18n/useT';
import { EntityRow } from './EntityRow';

export function EntitiesPage() {
  const t = useT();
  const [loaded, setLoaded] = useState(false);
  useEffect(() => {
    const id = setTimeout(() => setLoaded(true), 20);
    return () => clearTimeout(id);
  }, []);
  if (loaded) return <EntitiesContent />;
  return (
    <div className="entities-modal-loading">
      <div className="entities-modal-progress" />
      <span className="entities-modal-loading-label">{t('settings.entities.loading')}</span>
    </div>
  );
}

function EntitiesContent() {
  const t = useT();
  const rooms = useRooms();
  const entities = useEntityStore((s) => s.entities);
  const { customization, updateCustomization } = useSettingsStore(
    useShallow((s) => ({ customization: s.customization, updateCustomization: s.updateCustomization }))
  );
  const [search, setSearch] = useState('');

  const handleRename = useCallback((entityId: string, name: string) => {
    const overrides = { ...customization.entityOverrides };
    if (name === '') {
      const existing = overrides[entityId];
      if (existing) {
        const { name: _n, ...rest } = existing;
        if (Object.keys(rest).length === 0) {
          delete overrides[entityId];
        } else {
          overrides[entityId] = rest;
        }
      }
    } else {
      overrides[entityId] = { ...overrides[entityId], name };
    }
    updateCustomization({ entityOverrides: overrides });
  }, [customization.entityOverrides, updateCustomization]);

  const handleToggleHide = useCallback((entityId: string) => {
    const hidden = customization.hiddenEntities.includes(entityId)
      ? customization.hiddenEntities.filter((id) => id !== entityId)
      : [...customization.hiddenEntities, entityId];
    updateCustomization({ hiddenEntities: hidden });
  }, [customization.hiddenEntities, updateCustomization]);

  const handleToggleFavorite = useCallback((entityId: string) => {
    const favorites = customization.favorites.includes(entityId)
      ? customization.favorites.filter((id) => id !== entityId)
      : [...customization.favorites, entityId];
    updateCustomization({ favorites });
  }, [customization.favorites, updateCustomization]);

  const q = search.toLowerCase();

  const groupsWithEntities: Array<{ label: string; entities: HassEntity[] }> = [];

  for (const room of rooms) {
    const roomEntities = room.entityIds
      .map((id) => entities[id])
      .filter((e): e is HassEntity => e != null)
      .filter((e) => {
        if (!q) return true;
        const name = (customization.entityOverrides[e.entity_id]?.name ?? e.attributes.friendly_name ?? e.entity_id).toLowerCase();
        return name.includes(q) || e.entity_id.toLowerCase().includes(q);
      });
    if (roomEntities.length > 0) {
      groupsWithEntities.push({ label: room.name, entities: roomEntities });
    }
  }

  const categorisedIds = new Set(rooms.flatMap((r) => r.entityIds));
  const uncategorised = Object.values(entities).filter((e) => {
    if (categorisedIds.has(e.entity_id)) return false;
    if (!q) return true;
    const name = (customization.entityOverrides[e.entity_id]?.name ?? e.attributes.friendly_name ?? e.entity_id).toLowerCase();
    return name.includes(q) || e.entity_id.toLowerCase().includes(q);
  });
  if (uncategorised.length > 0) {
    groupsWithEntities.push({ label: t('settings.entities.uncategorised'), entities: uncategorised });
  }

  return (
    <div className="entities-modal-content">
      <div className="entities-search">
        <input
          type="search"
          className="settings-text-input"
          placeholder={t('settings.entities.searchPlaceholder')}
          value={search}
          onChange={(e) => setSearch(e.target.value)}
          aria-label={t('settings.entities.searchAria')}
        />
      </div>

      {groupsWithEntities.length === 0 && (
        <p className="g-set-foot">{search ? t('settings.entities.emptySearch') : t('settings.entities.empty')}</p>
      )}

      {groupsWithEntities.map((group) => (
        <details key={group.label} className="entity-group">
          <summary className="entity-group__summary">
            <span>{group.label}</span>
            <span className="entity-group__count">{group.entities.length}</span>
            <ChevronDown size={16} strokeWidth={1.75} className="entity-group__chevron" aria-hidden="true" />
          </summary>
          <div className="entity-rows">
            {group.entities.map((entity) => {
              const overrideName = customization.entityOverrides[entity.entity_id]?.name;
              const displayName = overrideName ?? (entity.attributes.friendly_name as string | undefined) ?? entity.entity_id;
              return (
                <EntityRow
                  key={entity.entity_id}
                  entity={entity}
                  displayName={displayName}
                  isHidden={customization.hiddenEntities.includes(entity.entity_id)}
                  isFavorite={customization.favorites.includes(entity.entity_id)}
                  onRename={(name) => handleRename(entity.entity_id, name)}
                  onToggleHide={() => handleToggleHide(entity.entity_id)}
                  onToggleFavorite={() => handleToggleFavorite(entity.entity_id)}
                />
              );
            })}
          </div>
        </details>
      ))}
    </div>
  );
}
