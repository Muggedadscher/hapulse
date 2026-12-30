import { useCallback, useMemo, useRef } from 'react';
import { Sparkles } from 'lucide-react';
import { useShallow } from 'zustand/react/shallow';
import { ScenesTafel } from '../components/glas/tafel/ScenesTafel'; // [fork] Glas tafel (docs/glas/PLAN-TAFELN.md)
import { SceneActivityFeed } from '../components/scenes/SceneActivityFeed';
import { SceneRoomCard, type SceneItem } from '../components/scenes/SceneRoomCard';
import { sceneNameInRoom } from '../components/scenes/sceneText'; // [fork]
import { useActiveScenes } from '../components/scenes/useActiveScenes'; // [fork]
import { EmptyState } from '../components/ui/EmptyState'; // [fork]
import { SortableGrid } from '../components/ui/SortableGrid';
import { SortableItem } from '../components/ui/SortableItem';
import { EditBadge } from '../components/ui/EditBadge';
import { EditToggle } from '../components/ui/EditToggle';
import { PageHeaderActions } from '../components/ui/PageHeaderActions';
import { useT } from '../i18n/useT';
import { useEntitiesByDomain, useRooms } from '../ha/hooks';
import { useEntityStore } from '../stores/entityStore';
import { useSettingsStore } from '../stores/settingsStore';
import { useUIStore } from '../stores/uiStore';
import { applyStoredOrder } from '../lib/order';
import { useMinute } from '../lib/useMinute'; // [fork]
import { useLevelGrid } from '../app/glas/useLevelGrid'; // [fork] the columns end on one line
import { levelColumns } from '../lib/levelGrid'; // [fork]
import { SCENE_COLUMN, SCENE_COLUMNS, SCENE_RECENT_BESIDE, sceneWideLast, sceneWideRooms, sceneWideTiles } from '../lib/sceneLayout'; // [fork]
import { useWidth } from '../lib/useWidth'; // [fork]
import { useGlasSectionEdit } from '../components/glas/edit/useGlasSectionEdit'; // [fork] Glas edit bar (K96)
import { roomIconName, resolveEntityAreaId, buildDeviceAreaMap, sceneAreaIds, sceneUsage, SCENE_ACTIVITY_MAX, SCENE_GENERAL } from '@hapulse/core';
import './Page.css';
import './Scenes.css';

// ── Room area helpers ─────────────────────────────────────────────────────────

function areaIdToSectionId(areaId: string): string {
  return `room_${areaId}`;
}

function sectionIdToAreaId(sectionId: string): string {
  return sectionId.slice('room_'.length);
}

// ── Column-span system (mirrors Home.tsx / Automations.tsx) ──────────────────

// [fork] as in the app: the tafel takes the whole row, the activity one column (both of two: Scenes.css)
const DEFAULT_SPANS: Record<string, number> = {
  hero: 4,
};

function getSpan(id: string): number {
  return DEFAULT_SPANS[id] ?? 1;
}

function spanClass(span: number): string {
  if (span >= 4) return 'overview-grid__cell--span-4';
  if (span === 2) return 'overview-grid__cell--span-2';
  return '';
}

// ── Page ──────────────────────────────────────────────────────────────────────

export function Scenes() {
  const t = useT();
  const scenes      = useEntitiesByDomain('scene');
  const editMode    = useUIStore((s) => s.editMode);
  const registries  = useEntityStore((s) => s.registries);

  const sceneSectionOrder = useSettingsStore(
    useShallow((s) => s.customization.sceneSectionOrder)
  );
  const hiddenSceneSections = useSettingsStore(
    useShallow((s) => s.customization.hiddenSceneSections)
  );
  const mobileHiddenSceneSections = useSettingsStore(
    useShallow((s) => s.customization.mobileHiddenSceneSections)
  );
  const updateCustomization = useSettingsStore((s) => s.updateCustomization);

  // Build area map and entity→area map from registries. An entity's room
  // comes from its own area_id first, falling back to its device's area_id
  // — the same precedence Home Assistant's own frontend uses. Most scenes
  // have no area_id of their own and hang off a device (e.g. a Hue "Room"
  // device) that carries the real area assignment.
  const { areaMap, entityAreaMap } = useMemo(() => {
    const am: Record<string, { name: string; icon: string; haIcon: string | null }> = {};
    for (const area of registries?.areas ?? []) {
      am[area.area_id] = {
        name: area.name,
        // Resolved lucide name (fallback) + the raw HA icon (for MDI rendering)
        icon: roomIconName({ name: area.name, ...(area.icon != null && { icon: area.icon }) }),
        haIcon: area.icon ?? null,
      };
    }
    const deviceAreaMap = buildDeviceAreaMap(registries?.devices ?? []);
    const em: Record<string, string | null> = {};
    for (const entry of registries?.entities ?? []) {
      em[entry.entity_id] = resolveEntityAreaId(entry, deviceAreaMap);
    }
    return { areaMap: am, entityAreaMap: em };
  }, [registries]);

  // [fork] each scene with its room, the name next to it and its position there, in Home Assistant's order
  const entityOverrides = useSettingsStore((s) => s.customization.entityOverrides);
  const { items, areaIds } = useMemo(() => {
    const areaOf = (id: string) => entityAreaMap[id] ?? SCENE_GENERAL;
    const counts: Record<string, number> = {};
    const list = scenes.map((scene) => {
      const area = areaOf(scene.entity_id);
      const index = counts[area] ?? 0;
      counts[area] = index + 1;
      const room = areaMap[area]?.name ?? null;
      return { scene, area, room, index, name: sceneNameInRoom(scene, entityOverrides[scene.entity_id]?.name, room) };
    });
    // Unique area IDs with scenes — named rooms first (alphabetical), general last
    return { items: list, areaIds: sceneAreaIds(list.map((i) => i.area), (id) => areaMap[id]?.name) };
  }, [scenes, areaMap, entityAreaMap, entityOverrides]);
  const rooms = useRooms();
  const active = useActiveScenes();
  useMinute(); // the times grow old on their own
  const now = Date.now();
  const usage = sceneUsage(scenes, now);
  const itemOf = (id: string): SceneItem | undefined => items.find((i) => i.scene.entity_id === id);

  const roomSectionIds = areaIds.map(areaIdToSectionId);
  // [fork] the scenes first, the activity last (Jannick 22.12.2026, web and app); a stored order wins. The activity would
  // only say the tafel once more while there is one scene; in edit mode it stays, so it can be moved and hidden
  const hasActivity = usage.activated.length > 0 && (editMode || scenes.length > 1);
  const allSectionIds  = ['hero', ...roomSectionIds, ...(hasActivity ? ['activity'] : [])];
  const orderedIds     = applyStoredOrder(allSectionIds, sceneSectionOrder);
  const shownIds       = editMode
    ? orderedIds
    : orderedIds.filter((id) => !hiddenSceneSections.includes(id));
  // [fork] two columns of rooms that end on one line, a third for the activity
  const pageRef = useRef<HTMLDivElement>(null);
  const width = useWidth(pageRef, scenes.length > 0);
  const level = !editMode && levelColumns(width, SCENE_COLUMN) > 1; // narrower, the names would break: one column (pages.css)
  const beside = levelColumns(width, SCENE_COLUMN, SCENE_COLUMNS) > 2;
  const isRoom = (id: string) => id.startsWith('room_');
  const scenesIn = (id: string) => items.filter((i) => i.area === sectionIdToAreaId(id));
  const roomIds = level ? shownIds.filter(isRoom) : [];
  const counts = roomIds.map((id) => scenesIn(id).length);
  const wide = new Set(sceneWideRooms(counts.map((n) => Math.ceil(n / 2)), counts).map((i) => roomIds[i]!));
  const visibleIds = wide.size ? sceneWideLast(shownIds, wide, isRoom) : shownIds;
  useLevelGrid(pageRef, level, [scenes.length > 0, visibleIds.join(','), [...wide].join(',')], {
    from: 600,
    most: SCENE_COLUMNS,
    narrowest: SCENE_COLUMN,
    wideBelow: true,
    span: (id, columns) => (id === 'hero' ? 4 : wide.has(id) || (id === 'activity' && columns === 2) ? 2 : 1),
  });

  function handleToggleHidden(id: string) {
    const next = hiddenSceneSections.includes(id)
      ? hiddenSceneSections.filter((s) => s !== id)
      : [...hiddenSceneSections, id];
    updateCustomization({ hiddenSceneSections: next });
  }

  function handleToggleMobileHidden(id: string) {
    const next = mobileHiddenSceneSections.includes(id)
      ? mobileHiddenSceneSections.filter((s) => s !== id)
      : [...mobileHiddenSceneSections, id];
    updateCustomization({ mobileHiddenSceneSections: next });
  }

  const handleReorder = useCallback(
    (newOrder: string[]) => {
      updateCustomization({ sceneSectionOrder: newOrder });
    },
    [updateCustomization]
  );

  function getToggleLabels(id: string) {
    if (id === 'hero') {
      return {
        hide: t('scenes.section.hide.hero'),
        show: t('scenes.section.show.hero'),
        hideMobile: t('scenes.section.hideMobile.hero'),
        showMobile: t('scenes.section.showMobile.hero'),
      };
    }
    if (id === 'activity') {
      return {
        hide: t('scenes.section.hide.activity'),
        show: t('scenes.section.show.activity'),
        hideMobile: t('scenes.section.hideMobile.activity'),
        showMobile: t('scenes.section.showMobile.activity'),
      };
    }
    const areaId = sectionIdToAreaId(id);
    const label = areaId === 'general' ? t('scenes.section.generalLabel') : (areaMap[areaId]?.name ?? areaId);
    return {
      hide: t('scenes.section.hideRoom', { label }),
      show: t('scenes.section.showRoom', { label }),
      hideMobile: t('scenes.section.hideMobileRoom', { label }),
      showMobile: t('scenes.section.showMobileRoom', { label }),
    };
  }

  // [fork] Glas edit bar (plan docs/glas/PLAN-ETAPPE-5.md K96): ‹ ›, the eye and the phone as on the overview. The names:
  // the hero is the "Overview" as on the energy page, the activity its title, a room its name.
  const glasEdit = useGlasSectionEdit({
    visibleIds: orderedIds,
    onReorder: handleReorder,
    nameOf: (id) => {
      if (id === 'hero') return t('nav.overview');
      if (id === 'activity') return t('scenes.activity.title');
      const areaId = sectionIdToAreaId(id);
      return areaId === 'general' ? t('scenes.section.generalLabel') : (areaMap[areaId]?.name ?? areaId);
    },
  });

  const namedRoomCount = areaIds.filter((a) => a !== 'general').length;

  function renderWidget(id: string) {
    if (id === 'hero') {
      const last = usage.activated[0];
      return (
        <ScenesTafel
          last={last && itemOf(last.entity_id)}
          isActive={!!last && active.has(last.entity_id)}
          total={scenes.length}
          today={usage.today}
          roomCount={namedRoomCount}
          now={now}
        />
      );
    }
    if (id === 'activity') {
      const recent = usage.activated.slice(0, level && beside ? SCENE_RECENT_BESIDE : SCENE_ACTIVITY_MAX).map((s) => itemOf(s.entity_id));
      return <SceneActivityFeed items={recent.filter((i) => i !== undefined)} now={now} />;
    }
    const areaId   = sectionIdToAreaId(id);
    const general  = areaId === SCENE_GENERAL;
    return (
      <SceneRoomCard
        roomName={general ? t('scenes.section.generalLabel') : (areaMap[areaId]?.name ?? areaId)}
        roomIcon={general ? null : (areaMap[areaId]?.icon ?? 'house')}
        roomHaIcon={general ? null : (areaMap[areaId]?.haIcon ?? null)}
        to={rooms.some((r) => r.id === areaId) ? `/room/${encodeURIComponent(areaId)}` : null}
        items={scenesIn(id)}
        active={active}
        tiles={level ? (wide.has(id) ? sceneWideTiles(scenesIn(id).length) : 2) : undefined}
      />
    );
  }

  if (scenes.length === 0) { // [fork] as in the app
    return (
      <div className="page scenes-page stagger-rise">
        <div className="page__header-row scenes-page__header">
          <h1 className="page__title">{t('scenes.title')}</h1>
          <PageHeaderActions />
        </div>
        <EmptyState icon={<Sparkles size={28} />} title={t('scenes.empty.title')} description={t('scenes.empty.description')} />
      </div>
    );
  }

  return (
    <div className="page scenes-page stagger-rise" ref={pageRef}>
      <div className="page__header-row scenes-page__header">
        <h1 className="page__title">{t('scenes.title')}</h1>
        <PageHeaderActions><EditToggle /></PageHeaderActions>
      </div>

      <SortableGrid
        items={visibleIds}
        onReorder={handleReorder}
        editMode={editMode}
        className="overview-grid"
      >
        {visibleIds.map((id) => {
          const isHidden       = hiddenSceneSections.includes(id);
          const isMobileHidden = mobileHiddenSceneSections.includes(id);
          // [fork] the activity takes both of two columns, one of more (glas/pages.css)
          const sc          = id === 'activity' ? 'g-scenes-activity' : spanClass(getSpan(id));
          const widget      = renderWidget(id);

          if (!editMode) {
            const cellClass = [
              'overview-grid__cell',
              sc,
              isHidden ? 'overview-grid__cell--hidden' : '',
              isMobileHidden ? 'section-mobile-hidden' : '',
            ].filter(Boolean).join(' ');

            return (
              <div key={id} className={cellClass} data-section={id}>
                {widget}
              </div>
            );
          }

          const cellClass = [
            'overview-grid__cell',
            'overview-grid__cell--editing',
            isHidden ? 'overview-grid__cell--hidden' : '',
          ].filter(Boolean).join(' ');

          return (
            <SortableItem key={id} id={id} editMode={editMode} className={sc}>
              <div className={cellClass} data-section={id}>
                <div className="edit-section-outline">{widget}</div>
                <EditBadge
                  hidden={isHidden}
                  toggleLabel={isHidden ? getToggleLabels(id).show : getToggleLabels(id).hide}
                  onToggleHidden={() => handleToggleHidden(id)}
                  mobileHidden={isMobileHidden}
                  onToggleMobileHidden={() => handleToggleMobileHidden(id)}
                  mobileToggleLabel={
                    isMobileHidden ? getToggleLabels(id).showMobile : getToggleLabels(id).hideMobile
                  }
                />
                {glasEdit.renderBar(id, { // [fork] Glas: one bar instead of the badge above (K96)
                  hidden: isHidden,
                  hideLabel: getToggleLabels(id).hide,
                  onToggleHidden: () => handleToggleHidden(id),
                  mobileHidden: isMobileHidden,
                  mobileLabel: getToggleLabels(id).hideMobile,
                  onToggleMobileHidden: () => handleToggleMobileHidden(id),
                })}
              </div>
            </SortableItem>
          );
        })}
      </SortableGrid>
    </div>
  );
}
