import React, { useCallback, useMemo, useRef } from 'react';
import { Camera, Shield, DoorOpen, Grid2x2, Activity, Scaling } from 'lucide-react';
import { useShallow } from 'zustand/react/shallow';
import { sortAlarmPanels, isGarageDoor } from '@hapulse/core'; // [fork] isGarageDoor
import { useEntityStore } from '../stores/entityStore';
import { useSettingsStore } from '../stores/settingsStore';
import { useUIStore } from '../stores/uiStore';
import { EmptyState } from '../components/ui/EmptyState';
import { EditToggle } from '../components/ui/EditToggle';
import { PageHeaderActions } from '../components/ui/PageHeaderActions';
import { EditBadge } from '../components/ui/EditBadge';
import { useT, type TKey } from '../i18n/useT';
import { SortableGrid } from '../components/ui/SortableGrid';
import { SortableItem } from '../components/ui/SortableItem';
import { HeightHandle, HeightDots, heightClass, getHeightLevel } from '../components/ui/SectionResize';
import { SecurityTafel } from '../components/glas/tafel/SecurityTafel'; // [fork] Glas tafel (docs/glas/PLAN-TAFELN.md)
import { AlarmPanelCard } from '../components/security/AlarmPanelCard';
import { PeopleList } from '../components/security/PeopleList';
import { LocksSectionCard } from '../components/security/LocksSectionCard';
import { SensorSectionCard } from '../components/security/SensorSectionCard';
import { CameraGrid } from '../components/security/CameraGrid';
import { applyStoredOrder } from '../lib/order';
import { NvrSecuritySection } from '../nvr/NvrSecuritySection'; // [fork]
import { useNvrConfigured } from '../nvr/config'; // [fork]
import { useCameraSource } from '../nvr/cameraSource'; // [fork]
import { GarageSectionCard } from '../components/garage/GarageSectionCard'; // [fork]
import { DoorRow } from '../door/DoorRow'; // [fork]
import { useDoorController } from '../door/useDoor'; // [fork]
import { withDefaultSlot } from '../lib/defaultSlot'; // [fork]
import { useGlasSectionEdit } from '../components/glas/edit/useGlasSectionEdit'; // [fork] Glas edit bar (K96)
import { useGlasMasonry } from '../app/glas/useGlasMasonry'; // [fork]
import type { HassEntity } from '@hapulse/core';
import './Page.css';
import './Security.css';

// ---------------------------------------------------------------------------
// Entity filters
// ---------------------------------------------------------------------------

const DOOR_CLASSES    = new Set(['door', 'garage_door']);
const WINDOW_CLASSES  = new Set(['window', 'opening']);
const MOTION_CLASSES  = new Set(['motion', 'occupancy', 'presence']);

function isDoor(e: HassEntity)    { const dc = e.attributes['device_class'] as string | undefined; return dc != null && DOOR_CLASSES.has(dc); }
function isWindow(e: HassEntity)  { const dc = e.attributes['device_class'] as string | undefined; return dc != null && WINDOW_CLASSES.has(dc); }
function isMotion(e: HassEntity)  { const dc = e.attributes['device_class'] as string | undefined; return dc != null && MOTION_CLASSES.has(dc); }

// ---------------------------------------------------------------------------
// Section config
// ---------------------------------------------------------------------------

const SECTION_IDS = ['security_hero', 'door', 'alarm_panel', 'cameras', 'nvr', 'people', 'locks', 'garage', 'doors', 'windows', 'motion'] as const; // [fork] door, nvr, garage
type SectionId = typeof SECTION_IDS[number];

type ToggleKeys = { hide: TKey; show: TKey; hideMobile: TKey; showMobile: TKey };

const SECTION_TOGGLE_KEYS: Record<SectionId, ToggleKeys> = {
  security_hero: {
    hide: 'security.section.hide.securityHero',
    show: 'security.section.show.securityHero',
    hideMobile: 'security.section.hideMobile.securityHero',
    showMobile: 'security.section.showMobile.securityHero',
  },
  door: { // [fork] the front-door controller
    hide: 'security.section.hide.door',
    show: 'security.section.show.door',
    hideMobile: 'security.section.hideMobile.door',
    showMobile: 'security.section.showMobile.door',
  },
  alarm_panel: {
    hide: 'security.section.hide.alarmPanel',
    show: 'security.section.show.alarmPanel',
    hideMobile: 'security.section.hideMobile.alarmPanel',
    showMobile: 'security.section.showMobile.alarmPanel',
  },
  cameras: {
    hide: 'security.section.hide.cameras',
    show: 'security.section.show.cameras',
    hideMobile: 'security.section.hideMobile.cameras',
    showMobile: 'security.section.showMobile.cameras',
  },
  // [fork] Sentinel NVR cameras + events.
  nvr: {
    hide: 'security.section.hide.nvr',
    show: 'security.section.show.nvr',
    hideMobile: 'security.section.hideMobile.nvr',
    showMobile: 'security.section.showMobile.nvr',
  },
  people: {
    hide: 'security.section.hide.people',
    show: 'security.section.show.people',
    hideMobile: 'security.section.hideMobile.people',
    showMobile: 'security.section.showMobile.people',
  },
  locks: {
    hide: 'security.section.hide.locks',
    show: 'security.section.show.locks',
    hideMobile: 'security.section.hideMobile.locks',
    showMobile: 'security.section.showMobile.locks',
  },
  garage: { // [fork]
    hide: 'security.section.hide.garage',
    show: 'security.section.show.garage',
    hideMobile: 'security.section.hideMobile.garage',
    showMobile: 'security.section.showMobile.garage',
  },
  doors: {
    hide: 'security.section.hide.doors',
    show: 'security.section.show.doors',
    hideMobile: 'security.section.hideMobile.doors',
    showMobile: 'security.section.showMobile.doors',
  },
  windows: {
    hide: 'security.section.hide.windows',
    show: 'security.section.show.windows',
    hideMobile: 'security.section.hideMobile.windows',
    showMobile: 'security.section.showMobile.windows',
  },
  motion: {
    hide: 'security.section.hide.motion',
    show: 'security.section.show.motion',
    hideMobile: 'security.section.hideMobile.motion',
    showMobile: 'security.section.showMobile.motion',
  },
};

// [fork] Glas edit bar (K96): the card's name for the bar's group and the size window — the cards' titles, the same
// words as the hide labels above (the hero is their "Overview")
const SECTION_NAME_KEYS: Record<SectionId, TKey> = {
  security_hero: 'nav.overview',
  door: 'door.title',
  alarm_panel: 'security.alarmPanel.fallbackName',
  cameras: 'home.security.camerasLabel',
  nvr: 'glas.edit.card.nvr',
  people: 'security.people.title',
  locks: 'security.locks.title',
  garage: 'garage.title',
  doors: 'security.section.label.doors',
  windows: 'security.section.label.windows',
  motion: 'security.section.label.motion',
};

const MAX_COLS = 4;

const DEFAULT_SPANS: Record<string, number> = {
  security_hero: 2,
  door:          2, // [fork]
  alarm_panel:   2,
  cameras:       4,
  nvr:           4, // [fork]
  people:        1,
  locks:         2,
  garage:        2, // [fork]
  doors:         1,
  windows:       1,
  motion:        1,
};

function getSpan(id: string, stored: Record<string, number>): number {
  return stored[id] ?? DEFAULT_SPANS[id] ?? 1;
}

function spanClass(span: number): string {
  if (span >= 4) return 'overview-grid__cell--span-4';
  if (span === 3) return 'overview-grid__cell--span-3';
  if (span === 2) return 'overview-grid__cell--span-2';
  return '';
}

// ---------------------------------------------------------------------------
// SpanDots + ResizeHandle (same pattern as Scenes / Automations)
// ---------------------------------------------------------------------------

function SpanDots({ span }: { span: number }) {
  return (
    <div className="overview-span-dots" aria-hidden="true">
      {Array.from({ length: MAX_COLS }, (_, i) => (
        <span
          key={i}
          className={`overview-span-dot${i < span ? ' overview-span-dot--filled' : ''}`}
        />
      ))}
    </div>
  );
}

function ResizeHandle({
  id, span, onCommit,
}: {
  id: string;
  span: number;
  onCommit: (id: string, newSpan: number) => void;
}) {
  const t = useT();

  function handlePointerDown(e: React.PointerEvent<HTMLButtonElement>) {
    e.preventDefault();
    e.stopPropagation();
    const btn = e.currentTarget;
    btn.setPointerCapture(e.pointerId);
    const sectionEl = btn.closest('[data-section]') as HTMLElement | null;
    const gridEl    = btn.closest('.overview-grid') as HTMLElement | null;
    if (!sectionEl || !gridEl) return;
    const gridItem  = sectionEl.parentElement as HTMLElement;
    const colWidth  = gridEl.getBoundingClientRect().width / MAX_COLS;
    const startX    = e.clientX;
    const startSpan = span;
    let previewSpan = startSpan;
    function onMove(me: PointerEvent) {
      const delta = Math.round((me.clientX - startX) / colWidth);
      const next  = Math.max(1, Math.min(MAX_COLS, startSpan + delta));
      if (next !== previewSpan) {
        previewSpan = next;
        gridItem.style.gridColumn = next >= MAX_COLS ? '1 / -1' : next > 1 ? `span ${next}` : '';
      }
    }
    function onUp() {
      document.removeEventListener('pointermove', onMove);
      document.removeEventListener('pointerup', onUp);
      gridItem.style.gridColumn = '';
      onCommit(id, previewSpan);
    }
    document.addEventListener('pointermove', onMove);
    document.addEventListener('pointerup', onUp);
  }
  return (
    <button
      type="button"
      className="overview-resize-handle"
      onPointerDown={handlePointerDown}
      aria-label={t('columnResize.ariaLabel', { span, max: MAX_COLS })}
      title={t('columnResize.title', { span, max: MAX_COLS })}
    >
      <Scaling size={12} strokeWidth={2.5} />
    </button>
  );
}

// ---------------------------------------------------------------------------
// Page
// ---------------------------------------------------------------------------

export function Security() {
  const t = useT();
  const { entities, rooms } = useEntityStore(
    useShallow((s) => ({ entities: s.entities, rooms: s.rooms }))
  );

  const hiddenEntities      = useSettingsStore((s) => s.customization.hiddenEntities);
  const entityOrder         = useSettingsStore((s) => s.customization.entityOrder);
  const securitySectionOrder = useSettingsStore(useShallow((s) => s.customization.securitySectionOrder));
  const hiddenSecuritySections = useSettingsStore(useShallow((s) => s.customization.hiddenSecuritySections));
  const mobileHiddenSecuritySections = useSettingsStore(useShallow((s) => s.customization.mobileHiddenSecuritySections));
  const securitySectionSpans = useSettingsStore(useShallow((s) => s.customization.securitySectionSpans));
  const securitySectionHeights = useSettingsStore(useShallow((s) => s.customization.securitySectionHeights));
  const updateCustomization = useSettingsStore((s) => s.updateCustomization);
  const editMode = useUIStore((s) => s.editMode);
  const hasNvr = useNvrConfigured(); // [fork] Sentinel NVR section only with a configured connection
  const cameraSource = useCameraSource(); // [fork] with Sentinel, HA's camera entities are left out

  const pageRef = useRef<HTMLDivElement>(null); // [fork]

  const allEntities = useMemo(() => Object.values(entities), [entities]);

  // The alarm pick respects hiddenEntities (unlike the raw lists below, which
  // are filtered later) and severity-picks across panels — a hidden or
  // secondary disarmed panel must not drive the hero state (issue #16).
  const alarms      = sortAlarmPanels(
    allEntities.filter((e) => !hiddenEntities.includes(e.entity_id)),
  );
  const alarm       = alarms[0]; // [fork] all of them: with several the card says which one it shows
  // Raw entity lists (before visibility filter)
  const allPeople   = allEntities.filter((e) => e.entity_id.startsWith('person.'));
  const allCameras  = cameraSource === 'sentinel' ? [] : allEntities.filter((e) => e.entity_id.startsWith('camera.')); // [fork]
  const allBinary   = allEntities.filter((e) => e.entity_id.startsWith('binary_sensor.'));
  const allLocks    = allEntities.filter((e) => e.entity_id.startsWith('lock.'));
  const allGarages  = allEntities.filter(isGarageDoor); // [fork] garage doors / gates
  const allDoors    = allBinary.filter(isDoor);
  const allWindows  = allBinary.filter(isWindow);
  const allMotion   = allBinary.filter(isMotion);

  // Visibility filter
  function filterVisible<T extends HassEntity>(list: T[]): T[] {
    if (editMode) return list;
    return list.filter((e) => !hiddenEntities.includes(e.entity_id));
  }

  // Apply stored entity ordering for cameras (re-use existing __security:cameras key)
  const orderedCameraIds = applyStoredOrder(
    allCameras.map((e) => e.entity_id),
    entityOrder['__security:cameras']
  );
  const orderedCameras = orderedCameraIds
    .map((id) => entities[id])
    .filter((e): e is HassEntity => e !== undefined);

  const cameras = filterVisible(orderedCameras);
  const people  = filterVisible(allPeople);
  const locks   = filterVisible(allLocks);
  // [fork] the front-door controller has a row and a page of its own: its opener (only that one) is not listed again
  // among the locks, where "Verriegeln" makes no sense for it; the overview card goes on counting it
  const door      = useDoorController();
  const doorLock  = door ? locks.find((e) => e.entity_id === door.lock) : undefined;
  const listLocks = door ? locks.filter((e) => e.entity_id !== door.lock) : locks;
  const garages = filterVisible(allGarages); // [fork]
  const doors   = filterVisible(allDoors);
  const windows = filterVisible(allWindows);
  const motion  = filterVisible(allMotion);

  // Decide which sections exist (only show sections that have data or in edit mode)
  const hasAlarm   = !!alarm;
  const hasCameras = editMode ? allCameras.length > 0 : cameras.length > 0;
  const hasPeople  = editMode ? allPeople.length > 0  : people.length > 0;
  const hasLocks   = listLocks.length > 0; // [fork] in edit mode `locks` holds the hidden ones too
  const hasGarages = editMode ? allGarages.length > 0 : garages.length > 0; // [fork]
  const hasDoors   = editMode ? allDoors.length > 0   : doors.length > 0;
  const hasWindows = editMode ? allWindows.length > 0  : windows.length > 0;
  const hasMotion  = editMode ? allMotion.length > 0   : motion.length > 0;

  const sectionExists: Record<SectionId, boolean> = {
    security_hero: true, // always show if any data
    door:          !!doorLock, // [fork]
    alarm_panel:   hasAlarm,
    cameras:       hasCameras,
    nvr:           hasNvr, // [fork]
    people:        hasPeople,
    locks:         hasLocks,
    garage:        hasGarages, // [fork]
    doors:         hasDoors,
    windows:       hasWindows,
    motion:        hasMotion,
  };

  const totalEntities = allCameras.length + allPeople.length + allLocks.length + allGarages.length + // [fork] garages
    allDoors.length + allWindows.length + allMotion.length + (alarm ? 1 : 0);

  const allSectionIds  = SECTION_IDS.filter((id) => sectionExists[id]) as SectionId[];
  const orderedIds     = applyStoredOrder(allSectionIds, withDefaultSlot(withDefaultSlot(securitySectionOrder, 'garage', 'locks'), 'door', 'security_hero')) as SectionId[]; // [fork] garage after locks, the door after the overview
  const visibleIds     = (editMode
    ? orderedIds
    : orderedIds.filter((id) => !hiddenSecuritySections.includes(id))) as SectionId[];

  const handleToggleHidden = useCallback((id: string) => {
    const next = hiddenSecuritySections.includes(id)
      ? hiddenSecuritySections.filter((s) => s !== id)
      : [...hiddenSecuritySections, id];
    updateCustomization({ hiddenSecuritySections: next });
  }, [hiddenSecuritySections, updateCustomization]);

  const handleToggleMobileHidden = useCallback((id: string) => {
    const next = mobileHiddenSecuritySections.includes(id)
      ? mobileHiddenSecuritySections.filter((s) => s !== id)
      : [...mobileHiddenSecuritySections, id];
    updateCustomization({ mobileHiddenSecuritySections: next });
  }, [mobileHiddenSecuritySections, updateCustomization]);

  const handleSpanChange = useCallback((id: string, newSpan: number) => {
    updateCustomization({
      securitySectionSpans: { ...securitySectionSpans, [id]: newSpan },
    });
  }, [securitySectionSpans, updateCustomization]);

  const handleHeightChange = useCallback((id: string, newLevel: number) => {
    updateCustomization({
      securitySectionHeights: { ...securitySectionHeights, [id]: newLevel },
    });
  }, [securitySectionHeights, updateCustomization]);

  const handleReorder = useCallback((newOrder: string[]) => {
    updateCustomization({ securitySectionOrder: newOrder });
  }, [updateCustomization]);

  // [fork] Glas edit bar (plan docs/glas/PLAN-ETAPPE-5.md K96): S / M / L, ‹ › and "⋯" as on the overview
  const glasEdit = useGlasSectionEdit({
    page: 'security',
    spansField: 'securitySectionSpans',
    heightsField: 'securitySectionHeights',
    visibleIds,
    onReorder: handleReorder,
    spanOf: (id) => getSpan(id, securitySectionSpans),
    heightOf: (id) => getHeightLevel(id, securitySectionHeights),
    onSpan: handleSpanChange,
    nameOf: (id) => t(SECTION_NAME_KEYS[id as SectionId]),
  });

  // [fork] cards keep their own height, the next one closes up (as in the app)
  useGlasMasonry(pageRef, !editMode, [visibleIds.join(',')], 632);

  // Empty state
  if (totalEntities === 0 && !hasNvr) { // [fork] an NVR alone is enough for the page
    return (
      <div className="page security-page stagger-rise">
        <div className="page__header-row">
          <h1 className="page__title">{t('security.title')}</h1>
          <PageHeaderActions />
        </div>
        <EmptyState
          icon={<Shield size={40} strokeWidth={1.5} />}
          title={t('security.empty.title')}
          description={t('security.empty.description')}
        />
      </div>
    );
  }

  function renderWidget(id: SectionId): React.ReactNode {
    switch (id) {
      case 'security_hero':
        return (
          <SecurityTafel
            alarm={alarm}
            people={people}
            locks={locks}
            garages={garages} // [fork]
            doorSensors={doors}
            windowSensors={windows}
            motionSensors={motion}
            cameras={cameras}
          />
        );
      case 'door': // [fork]
        return door && doorLock ? <DoorRow controller={door} lock={doorLock} /> : null;
      case 'alarm_panel':
        return alarm
          ? <AlarmPanelCard entity={alarm} place="page" several={alarms.length > 1} />
          : null;
      case 'cameras':
        return (
          <div className="security-page__camera-section">
            {/* [fork] the title, as every other card has one */}
            <div className="security-page__camera-title">
              <Camera size={18} strokeWidth={2} aria-hidden="true" />
              <span>{t('home.security.camerasLabel')}</span>
            </div>
            <div className="security-page__camera-grid">
              <CameraGrid cameras={cameras} rooms={rooms} motionSensors={allMotion} />
            </div>
          </div>
        );
      case 'nvr': // [fork]
        return <NvrSecuritySection />;
      case 'people':
        return <PeopleList people={people} />;
      case 'locks':
        return <LocksSectionCard locks={listLocks} rooms={rooms} />;
      case 'garage': // [fork]
        return <GarageSectionCard garages={garages} rooms={rooms} />;
      case 'doors':
        return (
          <SensorSectionCard
            title={t('security.section.label.doors')}
            icon={<DoorOpen size={16} strokeWidth={1.75} />}
            sensors={doors}
            rooms={rooms}
            type="door"
            alertCount={doors.filter((s) => s.state === 'on').length}
          />
        );
      case 'windows':
        return (
          <SensorSectionCard
            title={t('security.section.label.windows')}
            icon={<Grid2x2 size={16} strokeWidth={1.75} />}
            sensors={windows}
            rooms={rooms}
            type="window"
            alertCount={windows.filter((s) => s.state === 'on').length}
          />
        );
      case 'motion':
        return (
          <SensorSectionCard
            title={t('security.section.label.motion')}
            icon={<Activity size={16} strokeWidth={1.75} />}
            sensors={motion}
            rooms={rooms}
            type="motion"
            alertCount={motion.filter((s) => s.state === 'on').length}
          />
        );
    }
  }

  return (
    <div className="page security-page stagger-rise" ref={pageRef}>{/* [fork] ref */}
      <div className="page__header-row">
        <h1 className="page__title">{t('security.title')}</h1>
        <PageHeaderActions><EditToggle /></PageHeaderActions>
      </div>

      <SortableGrid
        items={visibleIds}
        onReorder={handleReorder}
        editMode={editMode}
        className="overview-grid"
      >
        {visibleIds.map((id) => {
          const isHidden       = hiddenSecuritySections.includes(id);
          const isMobileHidden = mobileHiddenSecuritySections.includes(id);
          const currentSpan = getSpan(id, securitySectionSpans);
          const sc          = spanClass(currentSpan);
          const currentHeight = getHeightLevel(id, securitySectionHeights);
          const hc            = heightClass(currentHeight);
          const tall          = glasEdit.isTall(id); // [fork] Glas L: taller from 900 px (K96); a height cap wins
          const widget      = renderWidget(id);

          if (!widget) return null;

          if (!editMode) {
            return (
              <div
                key={id}
                className={['overview-grid__cell', sc, hc, isHidden ? 'overview-grid__cell--hidden' : '', isMobileHidden ? 'section-mobile-hidden' : '', tall ? 'g-tall' : '' /* [fork] */].filter(Boolean).join(' ')}
                data-section={id}
              >
                {widget}
              </div>
            );
          }

          return (
            <SortableItem key={id} id={id} editMode={editMode} className={tall ? `${sc} g-tall` : sc}>{/* [fork] g-tall */}
              <div
                className={['overview-grid__cell', 'overview-grid__cell--editing', hc, isHidden ? 'overview-grid__cell--hidden' : ''].filter(Boolean).join(' ')}
                data-section={id}
              >
                <div className="edit-section-outline">{widget}</div>
                <EditBadge
                  hidden={isHidden}
                  toggleLabel={isHidden ? t(SECTION_TOGGLE_KEYS[id].show) : t(SECTION_TOGGLE_KEYS[id].hide)}
                  onToggleHidden={() => handleToggleHidden(id)}
                  mobileHidden={isMobileHidden}
                  onToggleMobileHidden={() => handleToggleMobileHidden(id)}
                  mobileToggleLabel={
                    isMobileHidden ? t(SECTION_TOGGLE_KEYS[id].showMobile) : t(SECTION_TOGGLE_KEYS[id].hideMobile)
                  }
                />
                <SpanDots span={currentSpan} />
                <ResizeHandle id={id} span={currentSpan} onCommit={handleSpanChange} />
                <HeightDots level={currentHeight} />
                <HeightHandle id={id} level={currentHeight} onCommit={handleHeightChange} />
                {glasEdit.renderBar(id, { // [fork] Glas: one bar instead of the badges and handles above (K96)
                  hidden: isHidden,
                  hideLabel: t(SECTION_TOGGLE_KEYS[id].hide),
                  onToggleHidden: () => handleToggleHidden(id),
                  mobileHidden: isMobileHidden,
                  mobileLabel: t(SECTION_TOGGLE_KEYS[id].hideMobile),
                  onToggleMobileHidden: () => handleToggleMobileHidden(id),
                })}
              </div>
            </SortableItem>
          );
        })}
      </SortableGrid>
      {glasEdit.sheet}{/* [fork] Glas "⋯": the classic values of one card (K96) */}
    </div>
  );
}
