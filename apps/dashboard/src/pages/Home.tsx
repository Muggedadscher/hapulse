import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { useShallow } from 'zustand/react/shallow';
import { HomeTitle } from '../components/home/HomeTitle';
import { HomeStart, useStartLeaving } from '../components/home/HomeStart'; // [fork]
import { ScenesCard } from '../components/home/ScenesCard';
import { HeroRoomCard, mostActive } from '../components/home/HeroRoomCard';
import { DevicesCard } from '../components/home/DevicesCard';
import { ClimateCard } from '../components/home/ClimateCard';
import { BlindsCard } from '../components/home/BlindsCard';
import { SecurityCard } from '../components/home/SecurityCard';
import { ActivityCard } from '../components/home/ActivityCard';
import { RoomsQuickAccess } from '../components/home/RoomsQuickAccess';
import { WasteCard } from '../components/waste/WasteCard'; // [fork]
import { NvrHomeCard } from '../nvr/NvrHomeCard'; // [fork]
import { useNvrConfigured } from '../nvr/config'; // [fork]
import { useCameraSource, withoutHaCameras } from '../nvr/cameraSource'; // [fork]
import { HintsCard, HintWindows } from '../components/home/HintsCard'; // [fork] Glas Etappe 4, K76
import type { HintWindow } from '../components/home/HintsCard'; // [fork]
import { useHints } from '../components/home/useHints'; // [fork]
import { EnergyGlas } from '../components/glas/home/EnergyGlas'; // [fork] Glas Etappe 4, K75
import { RowsMotion } from '../components/glas/RowsMotion'; // [fork]
import { useGlasMasonry } from '../app/glas/useGlasMasonry'; // [fork] Glas: cards keep their own height
import { useGlasSectionEdit } from '../components/glas/edit/useGlasSectionEdit'; // [fork] Glas edit bar (K78, K96)
import { SummaryChipsBar } from '../components/home/SummaryChipsBar';
import { ClimateAllModal, BlindsAllModal } from '../components/home/chipmodals';
import { SortableGrid } from '../components/ui/SortableGrid';
import { SortableItem } from '../components/ui/SortableItem';
import { EditBadge } from '../components/ui/EditBadge';
import { EditToggle } from '../components/ui/EditToggle';
import { PageHeaderActions } from '../components/ui/PageHeaderActions';
import { useT, type TKey } from '../i18n/useT';
import {
  useRooms,
  useOverviewEntities, useOverviewExtra,
} from '../ha/hooks';
import { useNow } from '../lib/useNow';
import { detectWasteBins, greetingName, overviewDevices } from '@hapulse/core'; // [fork]
import { useEntityStore } from '../stores/entityStore'; // [fork]
import { useConnectionStore } from '../stores/connectionStore'; // [fork]
import { useSettingsStore } from '../stores/settingsStore';
import { useUIStore } from '../stores/uiStore';
import { applyStoredOrder } from '../lib/order';
import { keepOverview } from '../lib/lastOverview'; // [fork]
import './Page.css';
import './Home.css';

// ── Card column-span system ───────────────────────────────────────────────────

/** [fork] Sections of more than one column. Fixed: nobody sets a card's size (F148). */
const DEFAULT_SPANS: Partial<Record<string, number>> = {
  hints: 4, // [fork] a full row, like the scenes and the favourites
  scenes: 4,
  devices: 4,
  hero: 2,
  rooms: 4,
  nvr: 4, // [fork] the cameras too, as in the app
};

function getSpan(id: string): number {
  return DEFAULT_SPANS[id] ?? 1;
}

function spanClass(span: number): string {
  if (span >= 4) return 'overview-grid__cell--span-4';
  if (span === 2) return 'overview-grid__cell--span-2';
  return '';
}

/** Canonical Home section ids in default display order. */
const SECTION_IDS = [
  'hints', // [fork] first: only what deviates from normal
  'scenes',
  'hero',
  'energy',
  'devices',
  'climate',
  'blinds',
  'security',
  'waste', // [fork]
  'nvr', // [fork]
  'activity',
  'rooms',
] as const;

type SectionId = (typeof SECTION_IDS)[number];

type ToggleKeys = { hide: TKey; show: TKey; hideMobile: TKey; showMobile: TKey };

const SECTION_TOGGLE_KEYS: Record<SectionId, ToggleKeys> = {
  // [fork] Home hints.
  hints: {
    hide: 'home.section.hide.hints',
    show: 'home.section.show.hints',
    hideMobile: 'home.section.hideMobile.hints',
    showMobile: 'home.section.showMobile.hints',
  },
  scenes: {
    hide: 'home.section.hide.scenes',
    show: 'home.section.show.scenes',
    hideMobile: 'home.section.hideMobile.scenes',
    showMobile: 'home.section.showMobile.scenes',
  },
  hero: {
    hide: 'home.section.hide.hero',
    show: 'home.section.show.hero',
    hideMobile: 'home.section.hideMobile.hero',
    showMobile: 'home.section.showMobile.hero',
  },
  energy: {
    hide: 'home.section.hide.energy',
    show: 'home.section.show.energy',
    hideMobile: 'home.section.hideMobile.energy',
    showMobile: 'home.section.showMobile.energy',
  },
  devices: {
    hide: 'home.section.hide.devices',
    show: 'home.section.show.devices',
    hideMobile: 'home.section.hideMobile.devices',
    showMobile: 'home.section.showMobile.devices',
  },
  climate: {
    hide: 'home.section.hide.climate',
    show: 'home.section.show.climate',
    hideMobile: 'home.section.hideMobile.climate',
    showMobile: 'home.section.showMobile.climate',
  },
  blinds: {
    hide: 'home.section.hide.blinds',
    show: 'home.section.show.blinds',
    hideMobile: 'home.section.hideMobile.blinds',
    showMobile: 'home.section.showMobile.blinds',
  },
  security: {
    hide: 'home.section.hide.security',
    show: 'home.section.show.security',
    hideMobile: 'home.section.hideMobile.security',
    showMobile: 'home.section.showMobile.security',
  },
  // [fork] Waste collection card.
  waste: {
    hide: 'home.section.hide.waste',
    show: 'home.section.show.waste',
    hideMobile: 'home.section.hideMobile.waste',
    showMobile: 'home.section.showMobile.waste',
  },
  // [fork] Sentinel NVR card.
  nvr: {
    hide: 'home.section.hide.nvr',
    show: 'home.section.show.nvr',
    hideMobile: 'home.section.hideMobile.nvr',
    showMobile: 'home.section.showMobile.nvr',
  },
  activity: {
    hide: 'home.section.hide.activity',
    show: 'home.section.show.activity',
    hideMobile: 'home.section.hideMobile.activity',
    showMobile: 'home.section.showMobile.activity',
  },
  rooms: {
    hide: 'home.section.hide.rooms',
    show: 'home.section.show.rooms',
    hideMobile: 'home.section.hideMobile.rooms',
    showMobile: 'home.section.showMobile.rooms',
  },
};

// [fork] Glas edit bar (K78): the card's name for the bar's group
const SECTION_NAME_KEYS: Record<SectionId, TKey> = {
  hints: 'glas.edit.card.hints',
  scenes: 'glas.edit.card.scenes',
  hero: 'glas.edit.card.hero',
  energy: 'glas.edit.card.energy',
  devices: 'glas.edit.card.devices',
  climate: 'glas.edit.card.climate',
  blinds: 'glas.edit.card.blinds',
  security: 'glas.edit.card.security',
  waste: 'glas.edit.card.waste',
  nvr: 'glas.edit.card.nvr',
  activity: 'glas.edit.card.activity',
  rooms: 'glas.edit.card.rooms',
};


export function Home() {
  const t = useT();
  const rooms = useRooms();
  const entities = useOverviewEntities(useOverviewExtra());
  const registries = useEntityStore((s) => s.registries); // [fork]

  // Select customization fields individually to avoid object-literal selector
  const homeSectionOrder = useSettingsStore(
    useShallow((s) => s.customization.homeSectionOrder)
  );
  const hiddenSections = useSettingsStore(
    useShallow((s) => s.customization.hiddenSections)
  );
  const mobileHiddenSections = useSettingsStore(
    useShallow((s) => s.customization.mobileHiddenSections)
  );
  const favoritesRaw = useSettingsStore(
    useShallow((s) => s.customization.favorites)
  );
  const cameraSource = useCameraSource(); // [fork] no HA camera favorites while Sentinel is the source
  const favorites = useMemo(() => withoutHaCameras(favoritesRaw, cameraSource), [favoritesRaw, cameraSource]); // [fork]
  const roomOrder = useSettingsStore(
    useShallow((s) => s.customization.roomOrder)
  );
  // [fork] the bins' countdown turns at midnight, also when nothing on the overview changes
  const now = useNow(60_000, true);
  // [fork] Waste card respects the user's hidden-entities list (its escape hatch
  // for suppressing a single detected bin sensor).
  const hiddenEntities = useSettingsStore(
    useShallow((s) => s.customization.hiddenEntities)
  );
  const updateCustomization = useSettingsStore((s) => s.updateCustomization);

  const editMode = useUIStore((s) => s.editMode);

  const [climateModalOpen, setClimateModalOpen] = useState(false);
  const [blindsModalOpen, setBlindsModalOpen] = useState(false);
  const [hintWindow, setHintWindow] = useState<HintWindow | null>(null); // [fork] outlives the hints card (K76)

  // Rooms that have domains (real devices), in the user's stored order
  const roomsWithDevices = applyStoredOrder(
    rooms.filter((r) => Object.keys(r.domains).length > 0).map((r) => r.id),
    roomOrder
  )
    .map((id) => rooms.find((r) => r.id === id))
    .filter((r): r is NonNullable<typeof r> => r != null);

  // [fork] Auto-detected waste bins — also gates whether the waste section shows.
  const wasteBins = useMemo(
    () => detectWasteBins(entities, { hidden: hiddenEntities, nowMs: Math.max(now, Date.now()) }),
    [entities, hiddenEntities, now]
  );
  const hasWaste = wasteBins.length > 0;
  const hasNvr = useNvrConfigured(); // [fork] NVR card only when a Sentinel connection is configured
  const { hints, cameraNames } = useHints(); // [fork] the hints card renders only while there is one

  // [fork] The rooms' devices as tiles
  const devices = useMemo(
    () => overviewDevices(entities, rooms, registries, hiddenEntities),
    [entities, rooms, registries, hiddenEntities]
  );

  // Compute display order from stored order
  const orderedIds = applyStoredOrder([...SECTION_IDS], homeSectionOrder);

  // In non-edit mode, filter hidden + non-rendering sections.
  // Energy always renders: the widget self-manages its states (ready / prompt /
  // loading) — when energy isn't configured in HA it prompts the user to set it up.
  const visibleIds = (editMode
    ? orderedIds
    : orderedIds.filter((id) => {
        if (hiddenSections.includes(id)) return false;
        if (id === 'rooms' && roomsWithDevices.length === 0 && devices.rest.length === 0) return false; // [fork] rest
        return true;
      })
  ).filter((id) => id !== 'waste' || hasWaste) // [fork] hide the waste card when no bins exist
   .filter((id) => id !== 'nvr' || hasNvr) // [fork] hide the NVR card without a connection
   .filter((id) => id !== 'hints' || editMode || hints.length > 0); // [fork] no hints card while nothing deviates (edit mode: empty card)

  /** Toggle a section's hidden state. */
  function handleToggleHidden(id: string) {
    const next = hiddenSections.includes(id)
      ? hiddenSections.filter((s) => s !== id)
      : [...hiddenSections, id];
    updateCustomization({ hiddenSections: next });
  }

  /** Toggle a section's mobile-only hidden state. */
  function handleToggleMobileHidden(id: string) {
    const next = mobileHiddenSections.includes(id)
      ? mobileHiddenSections.filter((s) => s !== id)
      : [...mobileHiddenSections, id];
    updateCustomization({ mobileHiddenSections: next });
  }

  /**
   * After a DnD reorder of visibleIds, merge back into the full SECTION_IDS list
   * preserving positions of hidden sections as best as possible — mirrors the
   * Room.tsx sectionsSnap merge pattern but for a single flat list.
   *
   * Strategy: walk the original full ordered list; for each hidden id, insert it
   * at the nearest relative position to its surrounding visible neighbours.
   */
  const handleReorder = useCallback(
    (newVisibleIds: string[]) => {
      // Build a new full order: start with newVisibleIds and re-insert hidden ids
      // at their previous relative positions (between the same visible neighbours).
      const hiddenIds = SECTION_IDS.filter(
        (id) => !newVisibleIds.includes(id)
      );

      // Build the new full list: hidden items slot back at their orderedIds positions
      const result: string[] = [...newVisibleIds];
      for (const hid of hiddenIds) {
        const prevIdx = orderedIds.indexOf(hid);
        // Find the first visible id that came after hid in the OLD order
        const nextVisible = orderedIds
          .slice(prevIdx + 1)
          .find((id) => newVisibleIds.includes(id));
        if (nextVisible) {
          const insertAt = result.indexOf(nextVisible);
          result.splice(insertAt, 0, hid);
        } else {
          result.push(hid);
        }
      }

      updateCustomization({ homeSectionOrder: result });
    },
    [orderedIds, updateCustomization]
  );

  // [fork] Glas edit bar (plans docs/glas/PLAN-ETAPPE-4.md K78, PLAN-ETAPPE-5.md K96): ‹ ›, the eye and the phone
  const glasEdit = useGlasSectionEdit({
    visibleIds,
    onReorder: handleReorder,
    nameOf: (id) => t(SECTION_NAME_KEYS[id as SectionId]),
  });

  /** Render the widget for a section id. */
  function renderWidget(id: SectionId) {
    switch (id) {
      case 'scenes':
        return <ScenesCard entities={entities} />;
      case 'hero':
        return (
          <HeroRoomCard rooms={roomsWithDevices} entities={entities} />
        );
      case 'energy':
        return <EnergyGlas />; // [fork] Glas: own card, variant V4 (K75)
      case 'devices':
        return (
          <DevicesCard
            entities={entities}
            rooms={rooms}
            favorites={favorites}
          />
        );
      case 'climate':
        return (
          <ClimateCard
            entities={entities}
            rooms={roomsWithDevices}
            onSeeAll={() => setClimateModalOpen(true)}
          />
        );
      case 'blinds':
        return (
          <BlindsCard
            entities={entities}
            rooms={rooms}
            onSeeAll={() => setBlindsModalOpen(true)}
          />
        );
      case 'security':
        return <SecurityCard entities={entities} onOpen={setHintWindow} />; // [fork] onOpen
      case 'waste': // [fork]
        return <WasteCard bins={wasteBins} />;
      case 'nvr': // [fork]
        return <NvrHomeCard />;
      case 'hints': // [fork]
        return <HintsCard hints={hints} cameraNames={cameraNames} onOpen={setHintWindow} />;
      case 'activity':
        return <ActivityCard entities={entities} />;
      case 'rooms':
        return (
          <RoomsQuickAccess rooms={roomsWithDevices} devices={devices} entities={entities} />
        );
    }
  }

  // [fork] While the home is on its way: grey shapes instead of empty cards; what is greeted is kept for the next start
  const started = Object.keys(entities).length > 0;
  const user = useConnectionStore((s) => s.currentUser);
  const demo = useConnectionStore((s) => s.demo);
  const greeted = started ? greetingName(user, entities) : undefined;
  const mainRoom = started ? mostActive(roomsWithDevices, entities)?.name : undefined;
  useEffect(() => {
    if (started && !demo) keepOverview({ name: greeted ?? undefined, room: mainRoom });
  }, [started, demo, greeted, mainRoom]);

  // [fork] Glas renders the chips after the title, so the tab order follows the page (K86).
  const chipsBar = (
    <SummaryChipsBar
      className={`home-chips${editMode ? ' home-chips--edit' : ''}`}
      editMode={editMode}
    />
  );

  // [fork] Glas: masonry outside edit mode (from the page's two columns on: cards keep their own height, the next one closes up)
  const pageRef = useRef<HTMLDivElement>(null);
  useGlasMasonry(pageRef, !editMode, [visibleIds.join(','), started], 480);
  const leaving = useStartLeaving(pageRef, started);

  return (
    <div ref={pageRef} className={`page home-page stagger-rise${leaving === null ? '' : ' home-page--arriving'}`}>
      {/* Title row: the home's name + (mobile) bell/avatar + edit toggle.
          Uses the shared PageHeaderActions so the placement matches every other page. */}
      <div className="home-page__header">
        <HomeTitle entities={entities} />
        <PageHeaderActions>
          {started && <EditToggle className="home-page__edit-toggle" />}{/* [fork] started */}
        </PageHeaderActions>
      </div>
      {started ? chipsBar : <HomeStart heroClass={spanClass(getSpan('hero'))} />}{/* [fork] Glas: the summary chips below the title */}

      {/* Sortable overview grid */}
      {started && <SortableGrid
        items={visibleIds}
        onReorder={handleReorder}
        editMode={editMode}
        className="overview-grid"
      >
        {visibleIds.map((id) => {
          const isHidden = hiddenSections.includes(id);
          const isMobileHidden = mobileHiddenSections.includes(id);
          const sc = spanClass(getSpan(id));

          const widget = renderWidget(id as SectionId);

          if (!editMode) {
            // In non-edit mode the cell IS the direct grid child — the span class goes here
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

          // Edit mode: SortableItem wrapper IS the direct grid child — span class goes there.
          // The inner cell div holds the content + edit overlays.
          const cellClass = [
            'overview-grid__cell',
            'overview-grid__cell--editing',
            isHidden ? 'overview-grid__cell--hidden' : '',
          ].filter(Boolean).join(' ');

          return (
            <SortableItem key={id} id={id} editMode={editMode} className={sc}>
              <div className={cellClass} data-section={id}>
                <div className="edit-section-outline">
                  {widget}
                </div>
                <EditBadge
                  hidden={isHidden}
                  toggleLabel={
                    isHidden
                      ? t(SECTION_TOGGLE_KEYS[id as SectionId].show)
                      : t(SECTION_TOGGLE_KEYS[id as SectionId].hide)
                  }
                  onToggleHidden={() => handleToggleHidden(id)}
                  mobileHidden={isMobileHidden}
                  onToggleMobileHidden={() => handleToggleMobileHidden(id)}
                  mobileToggleLabel={
                    isMobileHidden
                      ? t(SECTION_TOGGLE_KEYS[id as SectionId].showMobile)
                      : t(SECTION_TOGGLE_KEYS[id as SectionId].hideMobile)
                  }
                />
                {glasEdit.renderBar(id, { // [fork] Glas: one bar instead of the badge above (K78)
                  hidden: isHidden,
                  hideLabel: t(SECTION_TOGGLE_KEYS[id as SectionId].hide),
                  onToggleHidden: () => handleToggleHidden(id),
                  mobileHidden: isMobileHidden,
                  mobileLabel: t(SECTION_TOGGLE_KEYS[id as SectionId].hideMobile),
                  onToggleMobileHidden: () => handleToggleMobileHidden(id),
                })}
              </div>
            </SortableItem>
          );
        })}
      </SortableGrid>}
      <RowsMotion of={pageRef} within=".overview-grid" order={visibleIds.join()} height={false} fade={false} off={editMode || !started} />{/* [fork] the hints come or go */}

      <ClimateAllModal open={climateModalOpen} onClose={() => setClimateModalOpen(false)} />
      <BlindsAllModal open={blindsModalOpen} onClose={() => setBlindsModalOpen(false)} />
      <HintWindows target={hintWindow} onClose={() => setHintWindow(null)} />{/* [fork] */}
      {leaving !== null && <HomeStart heroClass={spanClass(getSpan('hero'))} leaving={leaving} />}{/* [fork] last: the page's own grid comes first */}
    </div>
  );
}
