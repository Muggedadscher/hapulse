import React, { useCallback, useMemo, useRef, useState } from 'react';
import { ChevronLeft, DoorOpen, ListFilter, Scaling, Tag } from 'lucide-react'; // [fork]
import { useLocation, useNavigate } from 'react-router'; // [fork]
import { useShallow } from 'zustand/react/shallow';
import { AutomationsTafel } from '../components/glas/tafel/AutomationsTafel'; // [fork] Glas tafel (docs/glas/PLAN-TAFELN.md)
// [fork] the page follows the native app (docs/GLEICHSTAND.md "Automationen")
import { AutomationActivityCard, AutomationActivityPage } from '../components/automation/AutomationActivity';
import { AutomationGroupCard } from '../components/automation/AutomationGroupCard';
import { AutomationWindow } from '../components/automation/AutomationWindow';
import { groupText } from '../components/automation/automationText';
import { HeaderMenu, menuChoice, type HeaderMenuItem } from '../components/glas/HeaderMenu';
import { NoResults } from '../components/glas/NoResults';
import { SearchField } from '../components/glas/SearchField';
import { leaveSubPage, openSubPage } from '../app/glas/subPage';
import { useGlasMasonry } from '../app/glas/useGlasMasonry';
import { useAutomationRuns } from '../ha/automationRuns';
import { useMinute } from '../lib/useMinute';
import { SortableGrid } from '../components/ui/SortableGrid';
import { SortableItem } from '../components/ui/SortableItem';
import { EditBadge } from '../components/ui/EditBadge';
import { HeightHandle, HeightDots, heightClass, getHeightLevel } from '../components/ui/SectionResize';
import { EditToggle } from '../components/ui/EditToggle';
import { PageHeaderActions } from '../components/ui/PageHeaderActions';
import { useT, useLocale, type TKey } from '../i18n/useT';
import { useEntitiesByDomain } from '../ha/hooks';
import { useSettingsStore } from '../stores/settingsStore';
import { useUIStore } from '../stores/uiStore';
import { useEntityStore } from '../stores/entityStore';
import { applyStoredOrder } from '../lib/order';
import { useGlasSectionEdit } from '../components/glas/edit/useGlasSectionEdit'; // [fork] Glas edit bar (K96)
import { automationGroups, automationItems, automationRooms, automationSummary, matchAutomations, recentAutomations } from '@hapulse/core'; // [fork]
import type { AutomationRun } from '@hapulse/core'; // [fork]
import { useAutomationCategoryNames } from '../ha/automationCategories'; // [fork] HA categories
import './Page.css';
import './Automations.css';

// [fork] The categories, their section ids and what the cards show: @hapulse/core automationsPage.ts, shared with the app.

/** [fork] All runs of the day, behind the activity's "Alle". */
const ACTIVITY = '/automations/activity';
/** [fork] Rows on the activity card. */
const RECENT = 5;
const NO_FILTER = { text: '', room: '', category: '' }; // [fork]

// ── Column-span system (mirrors Home.tsx) ─────────────────────────────────────

const MAX_COLS = 4;

const DEFAULT_SPANS: Record<string, number> = {
  hero:     4, // [fork] as in the app: the tafel takes the row, the activity one column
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

// ── Span dots ─────────────────────────────────────────────────────────────────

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

// ── Resize handle ─────────────────────────────────────────────────────────────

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

// ── Section labels for EditBadge ──────────────────────────────────────────────

type ToggleKeys = { hide: TKey; show: TKey; hideMobile: TKey; showMobile: TKey };

const FIXED_TOGGLE_KEYS: Record<string, ToggleKeys> = {
  hero: {
    hide: 'automations.section.hide.hero',
    show: 'automations.section.show.hero',
    hideMobile: 'automations.section.hideMobile.hero',
    showMobile: 'automations.section.showMobile.hero',
  },
  activity: {
    hide: 'automations.section.hide.activity',
    show: 'automations.section.show.activity',
    hideMobile: 'automations.section.hideMobile.activity',
    showMobile: 'automations.section.showMobile.activity',
  },
};

// ── Page ──────────────────────────────────────────────────────────────────────

export function Automations() {
  const t = useT();
  const locale = useLocale();
  const automations = useEntitiesByDomain('automation');
  const editMode    = useUIStore((s) => s.editMode);
  const registries  = useEntityStore((s) => s.registries);

  const automationSectionOrder = useSettingsStore(
    useShallow((s) => s.customization.automationSectionOrder)
  );
  const hiddenAutomationSections = useSettingsStore(
    useShallow((s) => s.customization.hiddenAutomationSections)
  );
  const mobileHiddenAutomationSections = useSettingsStore(
    useShallow((s) => s.customization.mobileHiddenAutomationSections)
  );
  const automationSectionSpans = useSettingsStore(
    useShallow((s) => s.customization.automationSectionSpans)
  );
  const automationSectionHeights = useSettingsStore(
    useShallow((s) => s.customization.automationSectionHeights)
  );
  const updateCustomization = useSettingsStore((s) => s.updateCustomization);

  // [fork] from here to the sections: what the cards show, by the app's rules
  const navigate = useNavigate();
  const { pathname, state } = useLocation();
  const onActivity = pathname === ACTIVITY;
  const pageRef = useRef<HTMLDivElement>(null);
  const closeEntityDetail = useUIStore((s) => s.closeEntityDetail);
  const now = useMinute().getTime();
  const categoryNames = useAutomationCategoryNames();
  const items = useMemo(() => automationItems(automations, registries, categoryNames), [automations, registries, categoryNames]);
  const groups = useMemo(() => automationGroups(items, locale), [items, locale]);
  const rooms = useMemo(() => automationRooms(items, registries, locale), [items, registries, locale]);
  const recent = recentAutomations(items, RECENT, locale);
  const day = useAutomationRuns(automations);
  const runsOf = useMemo(() => {
    const byId = new Map<string, AutomationRun[]>();
    for (const run of day.runs ?? []) byId.set(run.id, [...(byId.get(run.id) ?? []), run]);
    return byId;
  }, [day.runs]);
  const nameOf = (id: string) => items.find((a) => a.id === id)?.name ?? id;

  const [filter, setFilter] = useState(NO_FILTER);
  const filtering = !editMode && (filter.text.trim() !== '' || filter.room !== '' || filter.category !== '');
  const found = filtering ? automationGroups(matchAutomations(items, filter), locale) : [];

  const [shown, setShown] = useState<{ id: string; request: number } | null>(null);
  const shownItem = shown && !editMode ? items.find((a) => a.id === shown.id) : undefined;
  // the inspector has room for one window
  const openWindow = (id: string) => {
    closeEntityDetail();
    setShown((w) => ({ id, request: (w?.request ?? 0) + 1 }));
  };
  const list = { runsOf, now, openId: shownItem?.id ?? null, onOpen: openWindow };

  const allSectionIds = ['hero', ...(recent.length > 0 ? ['activity'] : []), ...groups.map((g) => g.id)]; // [fork]
  const orderedIds    = applyStoredOrder(allSectionIds, automationSectionOrder);

  const visibleIds = editMode
    ? orderedIds
    : orderedIds.filter((id) => !hiddenAutomationSections.includes(id));

  useGlasMasonry(pageRef, !onActivity && !editMode, [visibleIds.join(), filtering && found.length > 0, onActivity], 632); // [fork]

  const labelOf = (id: string) => groupText(groups.find((g) => g.id === id)?.category ?? id, t); // [fork]

  function handleToggleHidden(id: string) {
    const next = hiddenAutomationSections.includes(id)
      ? hiddenAutomationSections.filter((s) => s !== id)
      : [...hiddenAutomationSections, id];
    updateCustomization({ hiddenAutomationSections: next });
  }

  function handleToggleMobileHidden(id: string) {
    const next = mobileHiddenAutomationSections.includes(id)
      ? mobileHiddenAutomationSections.filter((s) => s !== id)
      : [...mobileHiddenAutomationSections, id];
    updateCustomization({ mobileHiddenAutomationSections: next });
  }

  const handleSpanChange = useCallback(
    (id: string, newSpan: number) => {
      updateCustomization({
        automationSectionSpans: { ...automationSectionSpans, [id]: newSpan },
      });
    },
    [automationSectionSpans, updateCustomization]
  );

  const handleHeightChange = useCallback(
    (id: string, newLevel: number) => {
      updateCustomization({
        automationSectionHeights: { ...automationSectionHeights, [id]: newLevel },
      });
    },
    [automationSectionHeights, updateCustomization]
  );

  const handleReorder = useCallback(
    (newOrder: string[]) => {
      updateCustomization({ automationSectionOrder: newOrder });
    },
    [updateCustomization]
  );

  // [fork] Glas edit bar (plan docs/glas/PLAN-ETAPPE-5.md K96): S / M / L, ‹ › and "⋯" as on the overview. The names:
  // the hero is the "Overview" as on the energy page, the activity its title, a category its name.
  const glasEdit = useGlasSectionEdit({
    page: 'automations',
    spansField: 'automationSectionSpans',
    heightsField: 'automationSectionHeights',
    visibleIds: orderedIds,
    onReorder: handleReorder,
    spanOf: (id) => getSpan(id, automationSectionSpans),
    heightOf: (id) => getHeightLevel(id, automationSectionHeights),
    onSpan: handleSpanChange,
    nameOf: (id) =>
      id === 'hero'
        ? t('nav.overview')
        : id === 'activity'
          ? t('automations.activity.title')
          : labelOf(id),
  });

  function getToggleLabels(id: string) {
    const fixed = FIXED_TOGGLE_KEYS[id];
    if (fixed) {
      return {
        hide: t(fixed.hide),
        show: t(fixed.show),
        hideMobile: t(fixed.hideMobile),
        showMobile: t(fixed.showMobile),
      };
    }
    const label = labelOf(id);
    return {
      hide: t('automations.section.hideCategory', { label }),
      show: t('automations.section.showCategory', { label }),
      hideMobile: t('automations.section.hideMobileCategory', { label }),
      showMobile: t('automations.section.showMobileCategory', { label }),
    };
  }

  function renderWidget(id: string) { // [fork]
    if (id === 'hero') return <AutomationsTafel summary={automationSummary(items, locale)} day={day} nameOf={nameOf} now={now} />;
    if (id === 'activity') {
      return <AutomationActivityCard {...list} recent={recent} onAll={() => openSubPage(navigate, ACTIVITY, pathname)} />;
    }
    const group = groups.find((g) => g.id === id);
    return group && <AutomationGroupCard {...list} group={group} />;
  }

  // [fork] an automation's window, over the cards as over the page of the day's runs
  const windowOf = shownItem && (
    <AutomationWindow
      item={shownItem}
      room={registries?.areas?.find((a) => a.area_id === shownItem.areaId)?.name}
      runs={runsOf.get(shownItem.id) ?? []}
      failed={day.failed && !day.runs}
      now={now}
      request={shown!.request}
      onClose={() => setShown(null)}
    />
  );

  if (onActivity) { // [fork] framed like the pages behind the system's cards
    return (
      <div key="activity" className="page settings-page g-set-sub g-sys-page stagger-rise">
        <div className="g-set-sub__bar">
          <button type="button" className="g-back g-set-sub__back" aria-label={t('common.back')} onClick={() => leaveSubPage(navigate, state, pathname)}>
            <ChevronLeft size={22} strokeWidth={2} aria-hidden="true" />
          </button>
          <h1 className="g-set-sub__title">{t('automations.activity.title')}</h1>
        </div>
        <AutomationActivityPage day={day} nameOf={nameOf} openId={list.openId} onOpen={openWindow} />
        {windowOf}
      </div>
    );
  }

  // [fork] one menu for both choices
  const choice = (key: 'room' | 'category', icon: React.ReactNode, title: string, all: string, options: { id: string; name: string }[]): HeaderMenuItem =>
    menuChoice(key, icon, title, [{ id: '', label: all }, ...options.map(({ id, name }) => ({ id, label: name }))], filter[key], (id) =>
      setFilter((f) => ({ ...f, [key]: id })),
    );

  return (
    <div key="cards" className="page automations-page stagger-rise" ref={pageRef}>{/* [fork] key, ref */}
      <div className="page__header-row g-search-head">
        <h1 className="page__title">{t('automations.title')}</h1>
        {!editMode && ( // [fork]
          <SearchField
            value={filter.text}
            onChange={(text) => setFilter((f) => ({ ...f, text }))}
            placeholder={t('automations.toolbar.searchPlaceholder')}
            label={t('automations.toolbar.searchAria')}
          />
        )}
        <PageHeaderActions>
          {!editMode && ( // [fork]
            <HeaderMenu
              label={t('automations.toolbar.filterAria')}
              icon={<ListFilter size={20} strokeWidth={2} />}
              active={filter.room !== '' || filter.category !== ''}
              items={[
                choice('room', <DoorOpen size={18} strokeWidth={2} />, t('devices.toolbar.room'), t('automations.toolbar.allRooms'), rooms),
                choice('category', <Tag size={18} strokeWidth={2} />, t('automations.toolbar.category'), t('automations.toolbar.allCategories'),
                  groups.map((g) => ({ id: g.category, name: groupText(g.category, t) }))),
              ]}
            />
          )}
          <EditToggle />
        </PageHeaderActions>
      </div>

      {filtering ? ( // [fork]
        found.length === 0 ? (
          <NoResults text={t('automations.emptyFilter')} onReset={() => setFilter(NO_FILTER)} />
        ) : (
          <div className="overview-grid">
            {found.map((group) => (
              <div key={group.id} className="overview-grid__cell">
                <AutomationGroupCard {...list} group={group} />
              </div>
            ))}
          </div>
        )
      ) : (
        <SortableGrid
          items={visibleIds}
          onReorder={handleReorder}
          editMode={editMode}
          className="overview-grid"
        >
          {visibleIds.map((id) => {
            const isHidden       = hiddenAutomationSections.includes(id);
            const isMobileHidden = mobileHiddenAutomationSections.includes(id);
            const currentSpan = getSpan(id, automationSectionSpans);
            const sc          = spanClass(currentSpan);
            const currentHeight = getHeightLevel(id, automationSectionHeights);
            const hc            = heightClass(currentHeight);
            const tall          = glasEdit.isTall(id); // [fork] Glas L: taller from 900 px (K96); a height cap wins
            const widget      = renderWidget(id);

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
                    toggleLabel={isHidden ? getToggleLabels(id).show : getToggleLabels(id).hide}
                    onToggleHidden={() => handleToggleHidden(id)}
                    mobileHidden={isMobileHidden}
                    onToggleMobileHidden={() => handleToggleMobileHidden(id)}
                    mobileToggleLabel={
                      isMobileHidden ? getToggleLabels(id).showMobile : getToggleLabels(id).hideMobile
                    }
                  />
                  <SpanDots span={currentSpan} />
                  <ResizeHandle id={id} span={currentSpan} onCommit={handleSpanChange} />
                  <HeightDots level={currentHeight} />
                  <HeightHandle id={id} level={currentHeight} onCommit={handleHeightChange} />
                  {glasEdit.renderBar(id, { // [fork] Glas: one bar instead of the badges and handles above (K96)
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
      )}
      {windowOf}{/* [fork] */}
      {glasEdit.sheet}{/* [fork] Glas "⋯": the classic values of one card (K96) */}
    </div>
  );
}
