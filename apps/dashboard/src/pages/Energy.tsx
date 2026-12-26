import React, { useCallback, useRef, useState } from 'react';
import { Scaling } from 'lucide-react';
import { useShallow } from 'zustand/react/shallow';
import {
  // [fork] EnergySourcesCard and EnergySolarCard: replaced by the draft-v5 cards below (components/energy/fork)
  EnergyDevicesCard,
  EnergyWaterCard,
  EnergyGasCard,
} from '../components/energy/EnergyCards';
import { EnergyNotConfigured } from '../components/energy/EnergyNotConfigured'; // [fork]
import { EnergyTafel } from '../components/glas/tafel/EnergyTafel'; // [fork] Glas tafel (docs/glas/PLAN-TAFELN.md)
import { EnergySolarShareCard, EnergyUsageCard } from '../components/energy/fork/EnergyOrigin'; // [fork] draft v5
import { EnergyNowCard } from '../components/energy/fork/EnergyNow'; // [fork] draft v5
import { EnergyBatteryCard } from '../components/energy/fork/EnergyBattery'; // [fork] draft v5
import { energyDefaultSlots, useEnergyLiveSections } from '../components/energy/fork/sections'; // [fork]
import { SortableGrid } from '../components/ui/SortableGrid';
import { SortableItem } from '../components/ui/SortableItem';
import { EditBadge } from '../components/ui/EditBadge';
import { HeightHandle, HeightDots, heightClass, getHeightLevel } from '../components/ui/SectionResize';
import { EditToggle } from '../components/ui/EditToggle';
import { PageHeaderActions } from '../components/ui/PageHeaderActions';
import { useT, type TKey } from '../i18n/useT';
import { useEnergy } from '../ha/useEnergy';
import { useConnectionStore } from '../stores/connectionStore';
import { useSettingsStore } from '../stores/settingsStore';
import { useUIStore } from '../stores/uiStore';
import { applyStoredOrder } from '../lib/order';
import { useGlasSectionEdit } from '../components/glas/edit/useGlasSectionEdit'; // [fork] Glas edit bar (K96)
import { useGlasMasonry } from '../app/glas/useGlasMasonry'; // [fork]
import type { EnergyDashboard, EnergyPeriod } from '@hapulse/core';
import './Page.css';
import './Energy.css';

// ── Column-span system (mirrors Home.tsx / Scenes.tsx) ───────────────────────

const MAX_COLS = 4;

const DEFAULT_SPANS: Record<string, number> = {
  hero:  2,
  usage: 2,
  now: 2, // [fork] draft v5: the flow needs the width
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

function SpanDots({ span }: { span: number }) {
  return (
    <div className="overview-span-dots" aria-hidden="true">
      {Array.from({ length: MAX_COLS }, (_, i) => (
        <span key={i} className={`overview-span-dot${i < span ? ' overview-span-dot--filled' : ''}`} />
      ))}
    </div>
  );
}

function ResizeHandle({
  id,
  span,
  onCommit,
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
        gridItem.style.gridColumn =
          next >= MAX_COLS ? '1 / -1' : next > 1 ? `span ${next}` : '';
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

// ── Section model ────────────────────────────────────────────────────────────

type ToggleKeys = { hide: TKey; show: TKey; hideMobile: TKey; showMobile: TKey };

const SECTION_TOGGLE_KEYS = {
  hero: {
    hide: 'energy.section.hide.hero',
    show: 'energy.section.show.hero',
    hideMobile: 'energy.section.hideMobile.hero',
    showMobile: 'energy.section.showMobile.hero',
  },
  usage: { // [fork] the card is "Consumption" now (draft v5); the id stays, so order and hiding are kept
    hide: 'energy.section.hide.consumption',
    show: 'energy.section.show.consumption',
    hideMobile: 'energy.section.hideMobile.consumption',
    showMobile: 'energy.section.showMobile.consumption',
  },
  now: { // [fork] draft v5
    hide: 'energy.section.hide.now',
    show: 'energy.section.show.now',
    hideMobile: 'energy.section.hideMobile.now',
    showMobile: 'energy.section.showMobile.now',
  },
  battery: { // [fork] draft v5
    hide: 'energy.section.hide.battery',
    show: 'energy.section.show.battery',
    hideMobile: 'energy.section.hideMobile.battery',
    showMobile: 'energy.section.showMobile.battery',
  },
  solar: {
    hide: 'energy.section.hide.solar',
    show: 'energy.section.show.solar',
    hideMobile: 'energy.section.hideMobile.solar',
    showMobile: 'energy.section.showMobile.solar',
  },
  devices: {
    hide: 'energy.section.hide.devices',
    show: 'energy.section.show.devices',
    hideMobile: 'energy.section.hideMobile.devices',
    showMobile: 'energy.section.showMobile.devices',
  },
  water: {
    hide: 'energy.section.hide.water',
    show: 'energy.section.show.water',
    hideMobile: 'energy.section.hideMobile.water',
    showMobile: 'energy.section.showMobile.water',
  },
  gas: {
    hide: 'energy.section.hide.gas',
    show: 'energy.section.show.gas',
    hideMobile: 'energy.section.hideMobile.gas',
    showMobile: 'energy.section.showMobile.gas',
  },
} satisfies Record<string, ToggleKeys>;

/** Section id: derived from the fixed key set above rather than `string`, so
 *  `SECTION_TOGGLE_KEYS[id]` is known to exist and no `!` assertion is needed. */
type SectionId = keyof typeof SECTION_TOGGLE_KEYS;

// [fork] Glas edit bar (K96): the card's name for the bar's group and the size window — the cards' titles, the same
// words as the hide labels above (the hero is their "Overview")
const SECTION_NAME_KEYS: Record<SectionId, TKey> = {
  hero: 'nav.overview',
  usage: 'energy.usage.title', // [fork] draft v5
  now: 'energy.now.title', // [fork] draft v5
  battery: 'energy.battery.title', // [fork] draft v5
  solar: 'energy.solar.title',
  devices: 'energy.devices.title',
  water: 'energy.water.title',
  gas: 'energy.gas.title',
};

/** Which sections exist depends on what the user configured in HA. */
function availableSections(d: EnergyDashboard, live: { now: boolean; battery: boolean }): SectionId[] { // [fork] live
  const ids: SectionId[] = ['hero'];
  if (live.now) ids.push('now'); // [fork] draft v5
  if (live.battery) ids.push('battery'); // [fork] draft v5
  if (d.hasGrid || d.hasSolar) ids.push('usage');
  if (d.hasSolar) ids.push('solar');
  if (d.devices.length > 0) ids.push('devices');
  if (d.hasWater) ids.push('water');
  if (d.hasGas) ids.push('gas');
  return ids;
}

// ── Page ──────────────────────────────────────────────────────────────────────

export function Energy() {
  const t = useT();
  const [period, setPeriod] = useState<EnergyPeriod>('today');
  const { state, dashboard, prefs, currency, loadedPeriod } = useEnergy(period); // [fork] prefs, loadedPeriod
  const live = useEnergyLiveSections(prefs); // [fork] draft v5: cards "Now" and "Battery"
  const editMode = useUIStore((s) => s.editMode);
  const haUrl = useConnectionStore((s) => s.url);

  const storedEnergyOrder = useSettingsStore(useShallow((s) => s.customization.energySectionOrder)); // [fork] renamed
  const energySectionOrder = energyDefaultSlots(storedEnergyOrder); // [fork] new cards after the tafel
  const hiddenEnergySections = useSettingsStore(useShallow((s) => s.customization.hiddenEnergySections));
  const mobileHiddenEnergySections = useSettingsStore(useShallow((s) => s.customization.mobileHiddenEnergySections));
  const energySectionSpans = useSettingsStore(useShallow((s) => s.customization.energySectionSpans));
  const energySectionHeights = useSettingsStore(useShallow((s) => s.customization.energySectionHeights));
  const updateCustomization = useSettingsStore((s) => s.updateCustomization);

  const handleToggleHidden = useCallback(
    (id: string) => {
      const next = hiddenEnergySections.includes(id)
        ? hiddenEnergySections.filter((s) => s !== id)
        : [...hiddenEnergySections, id];
      updateCustomization({ hiddenEnergySections: next });
    },
    [hiddenEnergySections, updateCustomization]
  );

  const handleToggleMobileHidden = useCallback(
    (id: string) => {
      const next = mobileHiddenEnergySections.includes(id)
        ? mobileHiddenEnergySections.filter((s) => s !== id)
        : [...mobileHiddenEnergySections, id];
      updateCustomization({ mobileHiddenEnergySections: next });
    },
    [mobileHiddenEnergySections, updateCustomization]
  );

  const handleSpanChange = useCallback(
    (id: string, newSpan: number) => {
      updateCustomization({ energySectionSpans: { ...energySectionSpans, [id]: newSpan } });
    },
    [energySectionSpans, updateCustomization]
  );

  const handleHeightChange = useCallback(
    (id: string, newLevel: number) => {
      updateCustomization({ energySectionHeights: { ...energySectionHeights, [id]: newLevel } });
    },
    [energySectionHeights, updateCustomization]
  );

  const handleReorder = useCallback(
    (newOrder: string[]) => {
      updateCustomization({ energySectionOrder: newOrder });
    },
    [updateCustomization]
  );

  // [fork] Glas edit bar (plan docs/glas/PLAN-ETAPPE-5.md K96): S / M / L, ‹ › and "⋯" as on the overview. The hook
  // runs before the gates below, so it gets the cards of edit mode here: every available card in the stored order, as
  // the grid further down shows them while editing.
  const glasEditIds = dashboard ? applyStoredOrder(availableSections(dashboard, live), energySectionOrder) : [];
  const glasEdit = useGlasSectionEdit({
    page: 'energy',
    spansField: 'energySectionSpans',
    heightsField: 'energySectionHeights',
    visibleIds: glasEditIds,
    onReorder: handleReorder,
    spanOf: (id) => getSpan(id, energySectionSpans),
    heightOf: (id) => getHeightLevel(id, energySectionHeights),
    onSpan: handleSpanChange,
    nameOf: (id) => t(SECTION_NAME_KEYS[id as SectionId]),
  });
  // [fork] cards keep their own height, the next one closes up (as in the app)
  const pageRef = useRef<HTMLDivElement>(null);
  const shown = glasEditIds.filter((id) => !hiddenEnergySections.includes(id));
  useGlasMasonry(pageRef, !editMode, [shown.join(','), state], 632);
  // [fork] Glas: while another period loads, the cards stay and dim instead of the loading line (as the overview's
  // energy card, plan K75, K92): the period segment keeps its focus, the arrows can go on
  const glasStale = state === 'loading' && dashboard !== null;

  function renderWidget(id: string, d: EnergyDashboard) {
    switch (id) {
      case 'hero':
        return <EnergyTafel dashboard={d} period={period} onPeriodChange={setPeriod} currency={currency} dataPeriod={loadedPeriod} />; // [fork] dataPeriod
      case 'usage':
        return <EnergyUsageCard dashboard={d} period={loadedPeriod} />; // [fork] draft v5: consumption by origin (the data's period)
      case 'now': // [fork] draft v5
        return <EnergyNowCard prefs={prefs} />;
      case 'battery': // [fork] draft v5
        return <EnergyBatteryCard prefs={prefs} />;
      case 'solar':
        return <EnergySolarShareCard dashboard={d} period={loadedPeriod} />; // [fork] draft v5: solar by destination
      case 'devices':
        return <EnergyDevicesCard dashboard={d} />;
      case 'water':
        return <EnergyWaterCard dashboard={d} />;
      case 'gas':
        return <EnergyGasCard dashboard={d} />;
      default:
        return null;
    }
  }

  // ---- Loading / not-configured / error gates ----
  if (state === 'loading' && !glasStale) { // [fork] glasStale
    return (
      <div className="page energy-page stagger-rise">
        <div className="page__header-row energy-page__header">
          <h1 className="page__title">{t('energy.title')}</h1>
          <PageHeaderActions />
        </div>
        <p className="energy-page__loading">{t('energy.loading')}</p>
      </div>
    );
  }

  if (state === 'not-configured') {
    return (
      <div className="page energy-page stagger-rise">
        <div className="page__header-row energy-page__header">
          <h1 className="page__title">{t('energy.title')}</h1>
          <PageHeaderActions />
        </div>
        <EnergyNotConfigured haUrl={haUrl} />
      </div>
    );
  }

  if (state === 'error' || !dashboard) {
    return (
      <div className="page energy-page stagger-rise">
        <div className="page__header-row energy-page__header">
          <h1 className="page__title">{t('energy.title')}</h1>
          <PageHeaderActions />
        </div>
        <p className="energy-page__loading">{t('energy.error')}</p>
      </div>
    );
  }

  // ---- Ready ----
  const allSectionIds = availableSections(dashboard, live); // [fork] live
  // applyStoredOrder (lib/order.ts) is a generic string[] reorder utility shared
  // with other pages, so it widens to string[] — but it only ever returns a
  // permutation of its `ids` input, so every element is still a SectionId.
  const orderedIds = (applyStoredOrder(allSectionIds, energySectionOrder) as SectionId[])
    .filter((id) => allSectionIds.includes(id)); // drop stale ids for sources no longer configured
  const visibleIds = editMode
    ? orderedIds
    : orderedIds.filter((id) => !hiddenEnergySections.includes(id));

  return (
    <div className="page energy-page stagger-rise" ref={pageRef} data-g-stale={glasStale || undefined}>{/* [fork] ref, data-g-stale */}
      <div className="page__header-row energy-page__header">
        <h1 className="page__title">{t('energy.title')}</h1>
        <PageHeaderActions><EditToggle /></PageHeaderActions>
      </div>

      <SortableGrid
        items={visibleIds}
        onReorder={handleReorder}
        editMode={editMode}
        className="overview-grid"
      >
        {visibleIds.map((id) => {
          const isHidden       = hiddenEnergySections.includes(id);
          const isMobileHidden = mobileHiddenEnergySections.includes(id);
          const currentSpan = getSpan(id, energySectionSpans);
          const sc          = spanClass(currentSpan);
          const currentHeight = getHeightLevel(id, energySectionHeights);
          const hc            = heightClass(currentHeight);
          const tall          = glasEdit.isTall(id); // [fork] Glas L: taller from 900 px (K96); a height cap wins
          const widget      = renderWidget(id, dashboard);

          if (!editMode) {
            const cellClass = [
              'overview-grid__cell',
              sc,
              hc,
              isHidden ? 'overview-grid__cell--hidden' : '',
              isMobileHidden ? 'section-mobile-hidden' : '',
              tall ? 'g-tall' : '', // [fork]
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
            hc,
            isHidden ? 'overview-grid__cell--hidden' : '',
          ].filter(Boolean).join(' ');

          return (
            <SortableItem key={id} id={id} editMode={editMode} className={tall ? `${sc} g-tall` : sc}>{/* [fork] g-tall */}
              <div className={cellClass} data-section={id}>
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
