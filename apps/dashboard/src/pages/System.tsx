import React, { useCallback, useMemo, useRef, useState } from 'react';
import { ChevronLeft } from 'lucide-react'; // [fork]
import { useLocation, useNavigate } from 'react-router'; // [fork]
import { Scaling } from 'lucide-react'; // [fork] unused Monitor removed (lint)
import { useShallow } from 'zustand/react/shallow';
import { useEntityStore } from '../stores/entityStore';
import { useSettingsStore } from '../stores/settingsStore';
import { useUIStore } from '../stores/uiStore';
import { EditToggle } from '../components/ui/EditToggle';
import { PageHeaderActions } from '../components/ui/PageHeaderActions';
import { EditBadge } from '../components/ui/EditBadge';
import { useLocale, useT, type TKey } from '../i18n/useT';
import { SortableGrid } from '../components/ui/SortableGrid';
import { SortableItem } from '../components/ui/SortableItem';
import { HeightHandle, HeightDots, heightClass, getHeightLevel } from '../components/ui/SectionResize';
// [fork] the page follows the native app (docs/GLEICHSTAND.md "System")
import { SystemTafel } from '../components/glas/tafel/SystemTafel';
import { SystemMonitorCard } from '../components/system/SystemMonitorCard';
import { SystemActivityCard, SystemActivityPage } from '../components/system/SystemActivity';
import { BatteriesCard, BatteriesPage } from '../components/system/SystemBatteries';
import { BatteryWindow } from '../components/system/BatteryWindow';
import { IntegrationPage, UnavailablePage } from '../components/system/SystemUnavailable';
import { leaveSubPage, openSubPage } from '../app/glas/subPage';
import { integrationPath, systemRoute, SYSTEM_ACTIVITY, SYSTEM_BATTERIES, SYSTEM_UNAVAILABLE } from '../components/system/systemNav';
import { integrationLabel } from '../components/devices/deviceMeta';
import { useBatteryTrends } from '../ha/batteryTrends';
import { useDeviceModels, useHiddenEverywhere } from '../ha/useDevices';
import { useGlasMasonry } from '../app/glas/useGlasMasonry';
import { useGridColumns } from '../lib/useGridColumns';
import { useMediaQuery } from '../lib/useMediaQuery';
import { useMinute } from '../lib/useMinute';
import { getLiveConnection, useConnectionStore } from '../stores/connectionStore';
import { applyStoredOrder } from '../lib/order';
import { useGlasSectionEdit } from '../components/glas/edit/useGlasSectionEdit'; // [fork] Glas edit bar (K96)
import { deviceBatteries, deviceSymbol, monitorRows, systemCardOrder, systemMetrics, systemTafel, unavailableReport } from '@hapulse/core'; // [fork]
import './Page.css';
import './System.css';

// ---------------------------------------------------------------------------
// Section config
// ---------------------------------------------------------------------------

const SECTION_IDS = ['system_hero', 'activity', 'system_monitor', 'batteries'] as const;
type SectionId = typeof SECTION_IDS[number];

type ToggleKeys = { hide: TKey; show: TKey; hideMobile: TKey; showMobile: TKey };

const SECTION_TOGGLE_KEYS: Record<SectionId, ToggleKeys> = {
  system_hero: {
    hide: 'system.section.hide.systemHero',
    show: 'system.section.show.systemHero',
    hideMobile: 'system.section.hideMobile.systemHero',
    showMobile: 'system.section.showMobile.systemHero',
  },
  activity: {
    hide: 'system.section.hide.activity',
    show: 'system.section.show.activity',
    hideMobile: 'system.section.hideMobile.activity',
    showMobile: 'system.section.showMobile.activity',
  },
  system_monitor: {
    hide: 'system.section.hide.systemMonitor',
    show: 'system.section.show.systemMonitor',
    hideMobile: 'system.section.hideMobile.systemMonitor',
    showMobile: 'system.section.showMobile.systemMonitor',
  },
  batteries: {
    hide: 'system.section.hide.batteries',
    show: 'system.section.show.batteries',
    hideMobile: 'system.section.hideMobile.batteries',
    showMobile: 'system.section.showMobile.batteries',
  },
};

// [fork] Glas edit bar (plan docs/glas/PLAN-ETAPPE-5.md K96): the card's name for the bar's group and the size window —
// the cards' titles (the hero is the page's "Overview", as on the other pages)
const SECTION_NAME_KEYS: Record<SectionId, TKey> = {
  system_hero: 'nav.overview',
  activity: 'home.activity.title',
  system_monitor: 'system.monitor.title',
  batteries: 'system.batteries.title',
};

const MAX_COLS = 4;

// [fork] without an own width every card takes one column, as in the app
function getSpan(id: string, stored: Record<string, number>): number {
  return stored[id] ?? 1;
}

function spanClass(span: number): string {
  if (span >= 4) return 'overview-grid__cell--span-4';
  if (span === 3) return 'overview-grid__cell--span-3';
  if (span === 2) return 'overview-grid__cell--span-2';
  return '';
}

// ---------------------------------------------------------------------------
// Span dots + resize handle (same pattern as Security / Scenes)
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

/** [fork] The demo house has no server that says its version. */
const DEMO_VERSION = '2026.11.2';

export function System() {
  const t = useT();
  const locale = useLocale(); // [fork]
  const navigate = useNavigate(); // [fork]
  const { pathname, state } = useLocation(); // [fork]
  const { entities, registries } = useEntityStore(
    useShallow((s) => ({ entities: s.entities, registries: s.registries }))
  );

  const hiddenEntities         = useSettingsStore((s) => s.customization.hiddenEntities);
  const systemSectionOrder     = useSettingsStore(useShallow((s) => s.customization.systemSectionOrder));
  const hiddenSystemSections   = useSettingsStore(useShallow((s) => s.customization.hiddenSystemSections));
  const mobileHiddenSystemSections = useSettingsStore(useShallow((s) => s.customization.mobileHiddenSystemSections));
  const systemSectionSpans     = useSettingsStore(useShallow((s) => s.customization.systemSectionSpans));
  const systemSectionHeights   = useSettingsStore(useShallow((s) => s.customization.systemSectionHeights));
  const updateCustomization    = useSettingsStore((s) => s.updateCustomization);
  const editMode               = useUIStore((s) => s.editMode);

  // [fork] from here to the sections: what the cards and the pages behind them show, by the app's rules (core systemPage.ts)
  const entityOverrides = useSettingsStore((s) => s.customization.entityOverrides);
  const openEntityDetail = useUIStore((s) => s.openEntityDetail);
  const closeEntityDetail = useUIStore((s) => s.closeEntityDetail);
  const connected = useConnectionStore((s) => s.status === 'connected');
  const demo = useConnectionStore((s) => s.demo);
  const version = demo ? DEMO_VERSION : connected ? getLiveConnection()?.haVersion : undefined;
  const minute = useMinute().getTime();
  const wide = useMediaQuery('(min-width: 900px)');
  const pageRef = useRef<HTMLDivElement>(null);
  const route = systemRoute(pathname);
  const columns = useGridColumns(pageRef, route.page === 'cards');

  const hiddenEverywhere = useHiddenEverywhere();
  const devices = useDeviceModels(hiddenEverywhere);
  const deviceOf = useMemo(() => new Map(devices.map((d) => [d.id, d])), [devices]);
  // the symbols read the entities' kinds, which do not change with their states
  const entityCount = Object.keys(entities).length;
  const symbols = useMemo(
    () => new Map(devices.map((d) => [d.id, deviceSymbol(d, useEntityStore.getState().entities)])),
    [devices, entityCount], // eslint-disable-line react-hooks/exhaustive-deps
  );
  const batterySymbol = (id: string | null) => (id ? symbols.get(id) : undefined) ?? 'battery';

  const tafel = useMemo(() => systemTafel(entities, registries), [entities, registries]);
  const metrics = useMemo(() => systemMetrics(entities, registries, minute), [entities, registries, minute]);
  const batteries = useMemo(
    () => deviceBatteries(entities, registries, { hidden: editMode ? [] : hiddenEntities, locale, ownName: (id) => entityOverrides[id]?.name }),
    [entities, registries, hiddenEntities, editMode, locale, entityOverrides],
  );
  const { weeks, loaded: trendsLoaded } = useBatteryTrends(batteries.filter((b) => b.charge !== null).map((b) => b.id));
  const unavailable = useMemo(
    () => unavailableReport(entities, registries, hiddenEverywhere, devices),
    [entities, registries, hiddenEverywhere, devices],
  );

  const [batteryWindow, setBatteryWindow] = useState<{ id: string; request: number } | null>(null);
  const shownBattery = batteryWindow && batteries.find((b) => b.id === batteryWindow.id);
  // the inspector has room for one window
  const openDetail = (id: string) => {
    setBatteryWindow(null);
    openEntityDetail(id);
  };
  const openBattery = (id: string) => {
    closeEntityDetail();
    setBatteryWindow((w) => ({ id, request: (w?.request ?? 0) + 1 }));
  };
  const openPage = (to: string) => {
    setBatteryWindow(null);
    openSubPage(navigate, to, pathname);
  };
  const batteryList = { batteries, weeks, symbolOf: batterySymbol, selected: shownBattery?.id ?? null, onOpen: openBattery };
  const limit = wide ? 10 : 5;

  // Section visibility
  const tafelShown = editMode || (!hiddenSystemSections.includes('system_hero') && (wide || !mobileHiddenSystemSections.includes('system_hero')));
  const rows = monitorRows(metrics, tafel.gauges, tafelShown, editMode);
  const sectionExists: Record<SectionId, boolean> = {
    system_hero:    true,
    activity:       true,
    system_monitor: rows.length > 0,
    batteries:      batteries.length > 0,
  };

  // [fork] without an order of its own: filled so that the short cards pair up
  const allSectionIds  = (systemSectionOrder.length ? [...SECTION_IDS] : (systemCardOrder(columns) as SectionId[])).filter((id) => sectionExists[id]);
  const orderedIds     = applyStoredOrder(allSectionIds, systemSectionOrder) as SectionId[];
  const visibleIds     = (
    editMode ? orderedIds : orderedIds.filter((id) => !hiddenSystemSections.includes(id))
  ) as SectionId[];

  const handleToggleHidden = useCallback((id: string) => {
    const next = hiddenSystemSections.includes(id)
      ? hiddenSystemSections.filter((s) => s !== id)
      : [...hiddenSystemSections, id];
    updateCustomization({ hiddenSystemSections: next });
  }, [hiddenSystemSections, updateCustomization]);

  const handleToggleMobileHidden = useCallback((id: string) => {
    const next = mobileHiddenSystemSections.includes(id)
      ? mobileHiddenSystemSections.filter((s) => s !== id)
      : [...mobileHiddenSystemSections, id];
    updateCustomization({ mobileHiddenSystemSections: next });
  }, [mobileHiddenSystemSections, updateCustomization]);

  const handleSpanChange = useCallback((id: string, newSpan: number) => {
    updateCustomization({
      systemSectionSpans: { ...systemSectionSpans, [id]: newSpan },
    });
  }, [systemSectionSpans, updateCustomization]);

  const handleHeightChange = useCallback((id: string, newLevel: number) => {
    updateCustomization({
      systemSectionHeights: { ...systemSectionHeights, [id]: newLevel },
    });
  }, [systemSectionHeights, updateCustomization]);

  const handleReorder = useCallback((newOrder: string[]) => {
    updateCustomization({ systemSectionOrder: newOrder });
  }, [updateCustomization]);

  // [fork] Glas edit bar (plan docs/glas/PLAN-ETAPPE-5.md K96): S / M / L, ‹ › and "⋯" as on the overview; the cards of
  // edit mode are every existing card in the stored order
  const glasEdit = useGlasSectionEdit({
    page: 'system',
    spansField: 'systemSectionSpans',
    heightsField: 'systemSectionHeights',
    visibleIds: orderedIds,
    onReorder: handleReorder,
    spanOf: (id) => getSpan(id, systemSectionSpans),
    heightOf: (id) => getHeightLevel(id, systemSectionHeights),
    onSpan: handleSpanChange,
    nameOf: (id) => t(SECTION_NAME_KEYS[id as SectionId]),
  });

  // [fork]
  useGlasMasonry(pageRef, route.page === 'cards' && !editMode, [visibleIds.join(), route.page], 632);

  function renderWidget(id: SectionId): React.ReactNode { // [fork]
    switch (id) {
      case 'system_hero':
        return (
          <SystemTafel
            tafel={tafel}
            version={version}
            lowBatteries={batteries.filter((b) => b.low).length}
            unavailable={unavailable}
            onGauge={openDetail}
            onBatteries={() => openPage(SYSTEM_BATTERIES)}
            onUnavailable={() => openPage(SYSTEM_UNAVAILABLE)}
          />
        );
      case 'activity':
        return (
          <SystemActivityCard
            entities={entities}
            registries={registries}
            hidden={hiddenEverywhere}
            limit={limit}
            onOpen={openDetail}
            onAll={() => openPage(SYSTEM_ACTIVITY)}
          />
        );
      case 'system_monitor':
        return <SystemMonitorCard rows={rows} onOpen={openDetail} />;
      case 'batteries':
        return <BatteriesCard {...batteryList} limit={limit} onAll={() => openPage(SYSTEM_BATTERIES)} />;
    }
  }

  // [fork] a battery's window, over the cards as over the page with all of them
  const windowOf = shownBattery && (
    <BatteryWindow
      battery={shownBattery}
      device={(shownBattery.deviceId && deviceOf.get(shownBattery.deviceId)) || null}
      symbol={batterySymbol(shownBattery.deviceId)}
      weeks={weeks[shownBattery.id]}
      loaded={trendsLoaded}
      request={batteryWindow!.request}
      onClose={() => setBatteryWindow(null)}
    />
  );

  if (route.page !== 'cards') { // [fork] the pages behind the cards, framed like the settings'
    const title =
      route.page === 'activity' ? t('home.activity.title')
      : route.page === 'batteries' ? t('system.batteries.title')
      : route.page === 'integration' ? integrationLabel(t, route.platform)
      : t('entityState.unavailable');
    return (
      <div key={pathname} className="page settings-page g-set-sub g-sys-page stagger-rise">
        <div className="g-set-sub__bar">
          <button type="button" className="g-back g-set-sub__back" aria-label={t('common.back')} onClick={() => leaveSubPage(navigate, state, pathname)}>
            <ChevronLeft size={22} strokeWidth={2} aria-hidden="true" />
          </button>
          <h1 className="g-set-sub__title">{title}</h1>
        </div>
        {route.page === 'activity' && <SystemActivityPage entities={entities} registries={registries} hidden={hiddenEverywhere} onOpen={openDetail} />}
        {route.page === 'batteries' && <BatteriesPage {...batteryList} />}
        {route.page === 'unavailable' && (
          <UnavailablePage report={unavailable} symbolOf={(id) => (id ? symbols.get(id) : undefined) ?? 'cpu'} onIntegration={(platform) => openPage(integrationPath(platform))} />
        )}
        {route.page === 'integration' && (
          <IntegrationPage ids={unavailable.elsewhere.find((i) => i.platform === route.platform)?.entityIds ?? []} entities={entities} onOpen={openDetail} />
        )}
        {windowOf}
      </div>
    );
  }

  return (
    <div key="cards" className="page system-page stagger-rise" ref={pageRef}>{/* [fork] key, ref */}
      <div className="page__header-row">
        <h1 className="page__title">{t('system.title')}</h1>
        <PageHeaderActions><EditToggle /></PageHeaderActions>
      </div>

      <SortableGrid
        items={visibleIds}
        onReorder={handleReorder}
        editMode={editMode}
        className="overview-grid"
      >
        {visibleIds.map((id) => {
          const isHidden       = hiddenSystemSections.includes(id);
          const isMobileHidden = mobileHiddenSystemSections.includes(id);
          const currentSpan = getSpan(id, systemSectionSpans);
          const sc          = spanClass(currentSpan);
          const currentHeight = getHeightLevel(id, systemSectionHeights);
          const hc            = heightClass(currentHeight);
          const tall          = glasEdit.isTall(id); // [fork] Glas L: taller from 900 px (K96); a height cap wins
          const widget      = renderWidget(id);

          if (!widget) return null;

          if (!editMode) {
            return (
              <div
                key={id}
                className={['overview-grid__cell', sc, hc, isMobileHidden ? 'section-mobile-hidden' : '', tall ? 'g-tall' : '' /* [fork] */].filter(Boolean).join(' ')}
                data-section={id}
              >
                {widget}
              </div>
            );
          }

          return (
            <SortableItem key={id} id={id} editMode={editMode} className={tall ? `${sc} g-tall` : sc}>{/* [fork] g-tall */}
              <div
                className={[
                  'overview-grid__cell',
                  'overview-grid__cell--editing',
                  hc,
                  isHidden ? 'overview-grid__cell--hidden' : '',
                ].filter(Boolean).join(' ')}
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
      {windowOf}{/* [fork] */}
    </div>
  );
}
