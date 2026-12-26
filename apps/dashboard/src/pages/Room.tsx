import React, { useCallback, useRef } from 'react'; // [fork] useRef
import { useParams, useNavigate } from 'react-router';
import { ChevronLeft, GripVertical, Scaling } from 'lucide-react';
import { useSortable } from '@dnd-kit/sortable';
import { CSS } from '@dnd-kit/utilities';
import { SectionLabel } from '../components/ui/SectionLabel';
import { EditToggle } from '../components/ui/EditToggle';
import { PageHeaderActions } from '../components/ui/PageHeaderActions';
import { EditBadge } from '../components/ui/EditBadge';
import { SortableGrid } from '../components/ui/SortableGrid';
import { SortableItem } from '../components/ui/SortableItem';
import { EntityCard } from '../components/cards/EntityCard';
import { useRoom, useEntityMap, useCustomization } from '../ha/hooks';
import { callService } from '../ha/service'; // [fork]
import { useGlasMasonry } from '../app/glas/useGlasMasonry'; // [fork]
import { HeroGlance } from '../components/glas/home/HeroGlance'; // [fork]
import { RoomTile } from '../components/glas/room/RoomTile'; // [fork] the native app's tiles
import { RoomClimateTile } from '../components/glas/room/RoomClimateTile'; // [fork]
import { roomSectionSpan } from '../components/glas/room/roomTileLook'; // [fork]
import { useUIStore } from '../stores/uiStore';
import { useSettingsStore } from '../stores/settingsStore';
import { useT, type TKey } from '../i18n/useT';
import './Page.css';
import './Room.css';
import { useAreaCameraIds, useCameraSource } from '../nvr/cameraSource'; // [fork]
import { NvrRoomCameras } from '../nvr/NvrRoomCameras'; // [fork]
import { activeSceneIds, roomSections, combinedEntityOrder, stripRoomName, type HassEntityMap, type RoomSectionKey } from '@hapulse/core'; // [fork] room page rules
import { SceneTile } from '../components/scenes/SceneTile'; // [fork]
import { HeatingPlanCard } from '../components/heating/HeatingPlanCard'; // [fork] heating plan per room (docs/HEIZPLAN.md)
import { useAreaHasHeatingPlan } from '../components/heating/useHeatingPlan'; // [fork]
import { HeatingSetupCard } from '../components/heating/HeatingSetupCard'; // [fork] set up a plan with one button (docs/HEIZPLAN.md)
import { RoomTemperatureSource } from '../components/room/RoomTemperatureSource'; // [fork] where the room's temperature comes from

// ── Section width (2-column grid) ─────────────────────────────────────────────

const ROOM_MAX_COLS = 2;

/** Stored room-section spans are keyed `${areaId}:${sectionKey}`. Default 2 (full). */
function roomSpanKey(areaId: string, sectionKey: string): string {
  return `${areaId}:${sectionKey}`;
}

function getRoomSpan(areaId: string, sectionKey: string, stored: Record<string, number>): number {
  const v = stored[roomSpanKey(areaId, sectionKey)] ?? ROOM_MAX_COLS;
  return Math.max(1, Math.min(ROOM_MAX_COLS, v));
}

function roomSpanClass(span: number): string {
  return span >= ROOM_MAX_COLS ? 'room-page__section--span-2' : 'room-page__section--span-1';
}

/** [fork] The width outside edit mode, in the page's four columns: the one set there, else as wide as the tiles need. */
function viewSpanClass(areaId: string, section: { key: string; ids: string[] }, stored: Record<string, number>): string {
  const own = stored[roomSpanKey(areaId, section.key)];
  const span = own === undefined ? roomSectionSpan(section.key, section.ids.length) : own >= ROOM_MAX_COLS ? 4 : 2;
  return span > 1 ? ` overview-grid__cell--span-${span}` : '';
}

/** Two-block indicator of the section's current width (edit mode). */
function RoomSpanDots({ span }: { span: number }) {
  return (
    <div className="room-section__span-dots" aria-hidden="true">
      {Array.from({ length: ROOM_MAX_COLS }, (_, i) => (
        <span
          key={i}
          className={`room-section__span-dot${i < span ? ' room-section__span-dot--filled' : ''}`}
        />
      ))}
    </div>
  );
}

/** Drag left/right to change a room section between half and full width. */
function RoomResizeHandle({
  span,
  onCommit,
}: {
  span: number;
  onCommit: (newSpan: number) => void;
}) {
  const t = useT();

  function handlePointerDown(e: React.PointerEvent<HTMLButtonElement>) {
    e.preventDefault();
    e.stopPropagation(); // don't start a section drag

    const btn = e.currentTarget;
    btn.setPointerCapture(e.pointerId);

    const sectionEl = btn.closest('.room-page__section') as HTMLElement | null;
    const gridEl = btn.closest('.room-page__sections') as HTMLElement | null;
    if (!sectionEl || !gridEl) return;

    const colWidth = gridEl.getBoundingClientRect().width / ROOM_MAX_COLS;
    const startX = e.clientX;
    const startSpan = span;
    let previewSpan = startSpan;

    function onMove(me: PointerEvent) {
      const delta = Math.round((me.clientX - startX) / colWidth);
      const next = Math.max(1, Math.min(ROOM_MAX_COLS, startSpan + delta));
      if (next !== previewSpan) {
        previewSpan = next;
        sectionEl!.style.gridColumn = next >= ROOM_MAX_COLS ? '1 / -1' : 'span 1';
      }
    }

    function onUp() {
      document.removeEventListener('pointermove', onMove);
      document.removeEventListener('pointerup', onUp);
      sectionEl!.style.gridColumn = ''; // class takes over after re-render
      onCommit(previewSpan);
    }

    document.addEventListener('pointermove', onMove);
    document.addEventListener('pointerup', onUp);
  }

  return (
    <button
      type="button"
      className="room-section__resize-handle"
      onPointerDown={handlePointerDown}
      aria-label={t('columnResize.ariaLabel', { span, max: ROOM_MAX_COLS })}
      title={t('columnResize.title', { span, max: ROOM_MAX_COLS })}
    >
      <Scaling size={12} strokeWidth={2.5} />
    </button>
  );
}

// ── Sortable section wrapper ──────────────────────────────────────────────────

const DRAG_REORDER_KEYS: Record<SectionKey, TKey> = {
  scene: 'room.section.dragReorder.scene',
  light: 'room.section.dragReorder.light',
  climate: 'room.section.dragReorder.climate',
  media_player: 'room.section.dragReorder.mediaPlayer',
  cover: 'room.section.dragReorder.cover',
  garage: 'room.section.dragReorder.garage', // [fork]
  switches: 'room.section.dragReorder.switches',
  button: 'room.section.dragReorder.button',
  vacuum: 'room.section.dragReorder.vacuum',
  sensor: 'room.section.dragReorder.sensor',
  binary_sensor: 'room.section.dragReorder.sensor',
  other: 'room.section.dragReorder.misc',
  nvrCameras: 'cameraSource.room.dragReorder', // [fork]
};

function SortableSectionInner({
  id,
  label,
  span,
  onCommitSpan,
  children,
}: {
  id: SectionKey;
  label: string;
  span: number;
  onCommitSpan: (newSpan: number) => void;
  children: React.ReactNode;
}) {
  const t = useT();
  const {
    attributes,
    listeners,
    setNodeRef,
    setActivatorNodeRef,
    transform,
    transition,
    isDragging,
  } = useSortable({ id });

  return (
    <section
      ref={setNodeRef}
      className={[
        'room-page__section',
        roomSpanClass(span),
        isDragging ? 'room-page__section--dragging' : '',
      ].filter(Boolean).join(' ')}
      style={{
        transform: CSS.Transform.toString(transform),
        transition: transition ?? undefined,
        zIndex: isDragging ? 10 : undefined,
        position: 'relative',
      }}
      {...attributes}
    >
      <div className="room-section__label-row">
        <button
          ref={setActivatorNodeRef}
          className="room-section__grip"
          type="button"
          aria-label={t(DRAG_REORDER_KEYS[id])}
          {...listeners}
        >
          <GripVertical size={14} strokeWidth={1.75} />
        </button>
        <SectionLabel>{label}</SectionLabel>
      </div>
      {children}
      <RoomSpanDots span={span} />
      <RoomResizeHandle span={span} onCommit={onCommitSpan} />
    </section>
  );
}

// ── Section config ────────────────────────────────────────────────────────────

type SectionKey = RoomSectionKey; // [fork] from @hapulse/core (roomSections.ts)

const SECTION_LABEL_KEYS: Record<string, TKey> = {
  scene:        'room.section.label.scene',
  light:        'room.section.label.light',
  climate:      'room.section.label.climate',
  media_player: 'room.section.label.mediaPlayer',
  cover:        'room.section.label.cover',
  garage:       'room.section.label.garage', // [fork]
  switches:     'room.section.label.switches',
  button:       'room.section.label.button',
  vacuum:       'room.section.label.vacuum',
  sensor:       'room.section.label.sensor',
  binary_sensor:'room.section.label.sensor',
  other:        'room.section.label.misc',
};

/** [fork] A section's title; "Licht" switches all its lights beside it: off while one is on, else on. */
function SectionHead({ section, label, entities }: { section: { key: string; ids: string[] }; label: string; entities: HassEntityMap }) {
  const t = useT();
  const lights = section.key === 'light' ? section.ids.filter((id) => entities[id]?.state === 'on' || entities[id]?.state === 'off') : [];
  const on = lights.filter((id) => entities[id]?.state === 'on');
  return (
    <div className="g-card-head room-page__head">
      <h2 className="g-card-head__title"><span className="g-card-head__text">{label}</span></h2>
      {lights.length > 0 && (
        <button
          type="button"
          className="g-card-head__link"
          onClick={() => void callService('light', on.length > 0 ? 'turn_off' : 'turn_on', {}, { entity_id: on.length > 0 ? on : lights })}
        >
          {t(on.length > 0 ? 'home.hero.lightsOffAria' : 'home.hero.lightsOnAria')}
        </button>
      )}
    </div>
  );
}

// ── Component ─────────────────────────────────────────────────────────────────

export function Room() {
  const t = useT();
  const { areaId } = useParams<{ areaId: string }>();
  const navigate = useNavigate();
  const room = useRoom(areaId ?? '');
  const entities = useEntityMap();
  const activeScenes = activeSceneIds(Object.values(entities), entities, Date.now()); // [fork] "Aktiv" on the scene tiles
  const customization = useCustomization();
  const editMode = useUIStore((s) => s.editMode);
  const updateCustomization = useSettingsStore((s) => s.updateCustomization);
  const { hiddenEntities, entityOverrides, entityOrder, favorites, roomSectionOrder, roomSectionSpans } = customization;

  // [fork] hooks before the early return (rules-of-hooks, React #310)
  const cameraSource = useCameraSource(); // [fork] Sentinel replaces HA's camera entities
  const areaCameraIds = useAreaCameraIds(areaId ?? ''); // [fork]
  const heatingPlan = useAreaHasHeatingPlan(areaId ?? ''); // [fork] the plan card stands in "Klima" (not while arranging)
  const pageRef = useRef<HTMLDivElement>(null); // [fork]
  const sectionsKey = Object.values(room?.domains ?? {}).flat().join(',') + areaCameraIds.join(','); // [fork]
  useGlasMasonry(pageRef, !editMode, [areaId, sectionsKey, hiddenEntities, roomSectionOrder], 632); // [fork] the sections close up
  const handleReorderSections = useCallback(
    (newKeys: string[]) => {
      if (!areaId) return;
      updateCustomization({
        roomSectionOrder: { ...roomSectionOrder, [areaId]: newKeys },
      });
    },
    [areaId, roomSectionOrder, updateCustomization]
  );

  const handleSectionSpanChange = useCallback(
    (sectionKey: string, newSpan: number) => {
      if (!areaId) return;
      updateCustomization({
        roomSectionSpans: { ...roomSectionSpans, [roomSpanKey(areaId, sectionKey)]: newSpan },
      });
    },
    [areaId, roomSectionSpans, updateCustomization]
  );

  if (!areaId || !room) {
    return (
      <div className="page room-page stagger-rise">
        <div className="room-page__not-found">
          <div className="room-page__not-found-title">{t('room.notFound.title')}</div>
          <button
            type="button"
            className="room-page__not-found-link"
            onClick={() => void navigate('/')}
          >
            {t('room.backToHome')}
          </button>
        </div>
      </div>
    );
  }

  function handleToggleEntity(entityId: string) {
    const next = hiddenEntities.includes(entityId)
      ? hiddenEntities.filter((id) => id !== entityId)
      : [...hiddenEntities, entityId];
    updateCustomization({ hiddenEntities: next });
  }

  function handleToggleFavorite(entityId: string) {
    const next = favorites.includes(entityId)
      ? favorites.filter((id) => id !== entityId)
      : [...favorites, entityId];
    updateCustomization({ favorites: next });
  }

  function handleReorderSection(
    sectionKey: string,
    newSectionIds: string[],
    sectionsSnap: Record<string, string[]>
  ) {
    if (!areaId) return;
    // [fork] rule in @hapulse/core (combinedEntityOrder)
    updateCustomization({ entityOrder: { ...entityOrder, [areaId]: combinedEntityOrder(sectionKey, newSectionIds, sectionsSnap) } });
  }

  // [fork] which entity stands in which section, and the order: @hapulse/core (roomSections.ts), shared with the iOS app
  const { sections: coreSections, snapshot: sectionsSnap } = roomSections({
    domains: room.domains,
    entities,
    hiddenEntities,
    editMode,
    sentinel: cameraSource === 'sentinel',
    cameraIds: areaCameraIds,
    storedEntityOrder: entityOrder[areaId],
    storedSectionOrder: roomSectionOrder[areaId],
    heatingPlan,
  });

  function getEntityName(entityId: string): string {
    const override = entityOverrides[entityId];
    if (override?.name) return override.name;
    const friendly = entities[entityId]?.attributes?.friendly_name as string | undefined;
    if (friendly) return stripRoomName(friendly, room?.name ?? '');
    return entityId;
  }

  // ── Card renderer ───────────────────────────────────────────────────────────

  function renderCard(key: SectionKey, entityId: string, idx: number) {
    const entity = entities[entityId];
    if (!entity) return null;
    const name = getEntityName(entityId);
    const isHidden = hiddenEntities.includes(entityId);

    const cardNode: React.ReactNode = (() => {
      // [fork] Tiles like the native app's (components/glas/room/), a tap acts or opens the detail, a long press opens
      // the context menu. Blinds keep their card with the buttons, an HA camera its picture. Scene tiles stay bespoke.
      if (key === 'scene') {
        const displayName = name.replace(/_/g, ' ');
        return ( // [fork] the overview's tile (components/scenes/SceneTile.tsx)
          <SceneTile
            key={entityId}
            scene={entity}
            name={displayName}
            index={idx}
            isActive={activeScenes.has(entityId)}
            label={t('room.scene.activate', { name: displayName })}
            className={isHidden && editMode ? 'scene-tile--hidden' : undefined}
            countMembers={false}
          />
        );
      }
      if (key === 'climate') return <RoomClimateTile key={entityId} entity={entity} name={name} />; // [fork]
      if (key === 'cover' || entityId.startsWith('camera.')) return <EntityCard key={entityId} entity={entity} name={name} />; // [fork]
      return <RoomTile key={entityId} entity={entity} name={name} />; // [fork]
    })();

    const isUnavailable = entity.state === 'unavailable';
    const finalNode = isUnavailable && key === 'cover' // [fork] the tiles dim themselves
      ? <div key={entityId} className="entity-unavailable">{cardNode}</div>
      : cardNode;

    if (!editMode) return finalNode;

    return (
      <SortableItem key={entityId} id={entityId} editMode={editMode}>
        <div
          className={[
            'edit-entity-wrap',
            'edit-entity-wrap--editing',
            isHidden ? 'edit-entity-wrap--hidden' : '',
            isUnavailable ? 'edit-entity-wrap--unavailable' : '',
          ].filter(Boolean).join(' ')}
        >
          <div className="edit-item-outline" style={{ borderRadius: 'var(--radius-card)' }}>
            {cardNode}
          </div>
          <EditBadge
            hidden={isHidden}
            toggleLabel={isHidden ? t('editBadge.show', { label: name }) : t('editBadge.hide', { label: name })}
            onToggleHidden={() => handleToggleEntity(entityId)}
            favorite={favorites.includes(entityId)}
            onToggleFavorite={() => handleToggleFavorite(entityId)}
            entityName={name}
          />
        </div>
      </SortableItem>
    );
  }

  // ── Section data ────────────────────────────────────────────────────────────

  type SectionDef = {
    key: SectionKey;
    label: string;
    ids: string[];
  };

  const sectionLabel = (key: SectionKey): string =>
    key === 'nvrCameras' ? t('cameraSource.room.title') : t(SECTION_LABEL_KEYS[key]!); // [fork]
  const orderedSectionDefs: SectionDef[] = coreSections.map(({ key, ids }) => ({ key, ids, label: sectionLabel(key) })); // [fork]
  // ── Section content renderer ────────────────────────────────────────────────

  function renderSectionContent(s: SectionDef): React.ReactNode {
    const { key, ids } = s;
    if (key === 'nvrCameras') return <NvrRoomCameras cameraIds={ids} />; // [fork]
    // [fork] three grids: scenes, the wide tiles, all other tiles
    const gridClass = key === 'scene'
      ? 'room-page__scene-grid'
      : key === 'climate' || key === 'cover'
      ? 'room-page__wide-card-grid'
      : 'room-page__card-grid';

    return (
      <SortableGrid
        items={ids}
        onReorder={(newIds) => handleReorderSection(key, newIds, sectionsSnap)}
        editMode={editMode}
        className={gridClass}
      >
        {/* [fork] "Klima" outside edit mode: thermostats, the heating plan cards, then the humidifiers */}
        {(key === 'climate' && !editMode ? ids.filter((id) => !id.startsWith('humidifier.')) : ids).map((entityId, idx) => renderCard(key, entityId, idx))}
        {key === 'climate' && heatingPlan && !editMode && room && <HeatingPlanCard areaId={room.id} roomName={room.name} roomEntityIds={room.entityIds} />}{/* [fork] after the thermostats */}
        {key === 'climate' && !editMode && room && <HeatingSetupCard areaId={room.id} roomEntityIds={room.entityIds} />}{/* [fork] admins: a thermostat without plan (Etappe 4) */}
        {key === 'climate' && !editMode && ids.filter((id) => id.startsWith('humidifier.')).map((entityId, idx) => renderCard(key, entityId, idx))}{/* [fork] */}
      </SortableGrid>
    );
  }

  const isEmpty = orderedSectionDefs.length === 0;

  return (
    <div className="page room-page g-set-sub stagger-rise" data-editing={editMode || undefined} ref={pageRef}>
      {/* [fork] the frame of a page behind another one (System, settings): back and the room's name, no hero */}
      <div className="g-set-sub__bar">
        <button type="button" className="g-back g-set-sub__back" aria-label={t('common.back')} onClick={() => void navigate(-1)}>
          <ChevronLeft size={22} strokeWidth={2} aria-hidden="true" />
        </button>
        <h1 className="g-set-sub__title">{room.name}</h1>
        <PageHeaderActions>
          <EditToggle className="room-page__edit-toggle" />
        </PageHeaderActions>
      </div>
      <div className="room-page__glance"><HeroGlance room={room} entities={entities} /></div>
      {editMode && <RoomTemperatureSource room={room} entities={entities} nameOf={getEntityName} />}{/* [fork] admins choose the room's temperature source */}

      {/* Sections */}
      {isEmpty ? (
        <div className="room-page__not-found">
          <div className="room-page__not-found-title">{t('room.empty.title')}</div>
          <button
            type="button"
            className="room-page__not-found-link"
            onClick={() => void navigate('/')}
          >
            {t('room.backToHome')}
          </button>
        </div>
      ) : editMode ? (
        <SortableGrid
          items={orderedSectionDefs.map((s) => s.key)}
          onReorder={handleReorderSections}
          editMode={editMode}
          className="room-page__sections"
        >
          {orderedSectionDefs.map((s) => (
            <SortableSectionInner
              key={s.key}
              id={s.key}
              label={s.label}
              span={getRoomSpan(areaId, s.key, roomSectionSpans)}
              onCommitSpan={(newSpan) => handleSectionSpanChange(s.key, newSpan)}
            >
              {renderSectionContent(s)}
            </SortableSectionInner>
          ))}
        </SortableGrid>
      ) : (
        // [fork] the overview's columns, each section as wide as its tiles need
        <div className="overview-grid">
          {orderedSectionDefs.map((s) => (
            <div key={s.key} className={`overview-grid__cell${viewSpanClass(areaId, s, roomSectionSpans)}`}>
              <section className="room-page__section" data-section={s.key}>
                <SectionHead section={s} label={s.label} entities={entities} />
                {renderSectionContent(s)}
              </section>
            </div>
          ))}
        </div>
      )}
    </div>
  );
}
