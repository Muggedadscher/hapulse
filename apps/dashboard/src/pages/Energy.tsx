import { useCallback, useRef, useState } from 'react';
import { useShallow } from 'zustand/react/shallow';
import {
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
import { EditToggle } from '../components/ui/EditToggle';
import { PageHeaderActions } from '../components/ui/PageHeaderActions';
import { useT, type TKey } from '../i18n/useT';
import { useEnergy } from '../ha/useEnergy';
import { useConnectionStore } from '../stores/connectionStore';
import { useSettingsStore } from '../stores/settingsStore';
import { useUIStore } from '../stores/uiStore';
import { applyStoredOrder } from '../lib/order';
import { useGlasSectionEdit } from '../components/glas/edit/useGlasSectionEdit'; // [fork] Glas edit bar (K96)
import { useLevelGrid } from '../app/glas/useLevelGrid'; // [fork]
import type { EnergyDashboard, EnergyPeriod } from '@hapulse/core';
import './Page.css';
import './Energy.css';

// ── Column-span system (mirrors Home.tsx / Scenes.tsx) ───────────────────────

const DEFAULT_SPANS: Record<string, number> = {
  hero:  2,
  usage: 2,
  now: 2, // [fork] draft v5: the flow needs the width
};

function getSpan(id: string): number {
  return DEFAULT_SPANS[id] ?? 1;
}

// [fork] short cards that stand side by side in one of the two columns (app `EnergyPage.isHalf`)
const isHalf = (id: string) => ['battery', 'devices', 'water', 'gas'].includes(id);

function spanClass(span: number): string {
  if (span >= 4) return 'overview-grid__cell--span-4';
  if (span === 2) return 'overview-grid__cell--span-2';
  return '';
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

// [fork] Glas edit bar (K96): the card's name for the bar's group — the cards' titles, the same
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
  const { state, dashboard, prefs, currency, loadedPeriod, blank } = useEnergy(period); // [fork] prefs, loadedPeriod, blank
  const live = useEnergyLiveSections(prefs); // [fork] draft v5: cards "Now" and "Battery"
  const editMode = useUIStore((s) => s.editMode);
  const haUrl = useConnectionStore((s) => s.url);

  const storedEnergyOrder = useSettingsStore(useShallow((s) => s.customization.energySectionOrder)); // [fork] renamed
  const energySectionOrder = energyDefaultSlots(storedEnergyOrder); // [fork] new cards after the tafel
  const hiddenEnergySections = useSettingsStore(useShallow((s) => s.customization.hiddenEnergySections));
  const mobileHiddenEnergySections = useSettingsStore(useShallow((s) => s.customization.mobileHiddenEnergySections));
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

  const handleReorder = useCallback(
    (newOrder: string[]) => {
      updateCustomization({ energySectionOrder: newOrder });
    },
    [updateCustomization]
  );

  // [fork] Glas edit bar (plan docs/glas/PLAN-ETAPPE-5.md K96): ‹ ›, the eye and the phone as on the overview. The hook
  // runs before the gates below, so it gets the cards of edit mode here: every available card in the stored order, as
  // the grid further down shows them while editing.
  const glasEditIds = dashboard ? applyStoredOrder(availableSections(dashboard, live), energySectionOrder) : [];
  const glasEdit = useGlasSectionEdit({
    visibleIds: glasEditIds,
    onReorder: handleReorder,
    nameOf: (id) => t(SECTION_NAME_KEYS[id as SectionId]),
  });
  // [fork] both columns end on one line (as in the app)
  const pageRef = useRef<HTMLDivElement>(null);
  const shown = glasEditIds.filter((id) => !hiddenEnergySections.includes(id));
  useLevelGrid(pageRef, !editMode, [shown.join(','), state, blank], { most: 2, half: isHalf });
  // [fork] Glas: while another period loads, the cards stay and dim instead of the loading line (as the overview's
  // energy card, plan K75, K92): the period segment keeps its focus, the arrows can go on
  const glasStale = state === 'loading' && dashboard !== null && !blank;

  function renderWidget(id: string, d: EnergyDashboard) {
    switch (id) {
      case 'hero':
        return <EnergyTafel dashboard={d} period={period} onPeriodChange={setPeriod} currency={currency} dataPeriod={loadedPeriod} blank={blank} />; // [fork] dataPeriod, blank
      case 'usage':
        return <EnergyUsageCard dashboard={d} period={loadedPeriod} blank={blank} />; // [fork] draft v5: consumption by origin (the data's period)
      case 'now': // [fork] draft v5
        return <EnergyNowCard prefs={prefs} />;
      case 'battery': // [fork] draft v5
        return <EnergyBatteryCard prefs={prefs} />;
      case 'solar':
        return <EnergySolarShareCard dashboard={d} period={loadedPeriod} blank={blank} />; // [fork] draft v5: solar by destination
      case 'devices':
        return <EnergyDevicesCard dashboard={d} blank={blank} />; // [fork] blank
      case 'water':
        return <EnergyWaterCard dashboard={d} blank={blank} />; // [fork] blank
      case 'gas':
        return <EnergyGasCard dashboard={d} blank={blank} />; // [fork] blank
      default:
        return null;
    }
  }

  // ---- Loading / not-configured / error gates ----
  if (state === 'loading' && !glasStale && !blank) { // [fork] glasStale; blank: the cards stand there without their figures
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
      {blank && <p className="g-waits-said" role="status">{t('energy.loading')}</p>}{/* [fork] */}

      <SortableGrid
        items={visibleIds}
        onReorder={handleReorder}
        editMode={editMode}
        className="overview-grid"
      >
        {visibleIds.map((id) => {
          const isHidden       = hiddenEnergySections.includes(id);
          const isMobileHidden = mobileHiddenEnergySections.includes(id);
          const sc          = spanClass(getSpan(id));
          const widget      = renderWidget(id, dashboard);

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
                  toggleLabel={isHidden ? t(SECTION_TOGGLE_KEYS[id].show) : t(SECTION_TOGGLE_KEYS[id].hide)}
                  onToggleHidden={() => handleToggleHidden(id)}
                  mobileHidden={isMobileHidden}
                  onToggleMobileHidden={() => handleToggleMobileHidden(id)}
                  mobileToggleLabel={
                    isMobileHidden ? t(SECTION_TOGGLE_KEYS[id].showMobile) : t(SECTION_TOGGLE_KEYS[id].hideMobile)
                  }
                />
                {glasEdit.renderBar(id, { // [fork] Glas: one bar instead of the badge above (K96)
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
    </div>
  );
}
