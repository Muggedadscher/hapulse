import React, { useCallback, useMemo, useRef, useState } from 'react';
import { ChevronLeft, DoorOpen, ListFilter, Tag } from 'lucide-react'; // [fork]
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
import { useLevelGrid } from '../app/glas/useLevelGrid';
import { useAutomationRuns } from '../ha/automationRuns';
import { useMediaQuery } from '../lib/useMediaQuery'; // [fork]
import { useMinute } from '../lib/useMinute';
import { SortableGrid } from '../components/ui/SortableGrid';
import { SortableItem } from '../components/ui/SortableItem';
import { EditBadge } from '../components/ui/EditBadge';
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
const RECENT = 12; // beside other cards as many as fit, else five (styles/glas/level.css)
const NO_FILTER = { text: '', room: '', category: '' }; // [fork]

// ── Column-span system (mirrors Home.tsx) ─────────────────────────────────────

const DEFAULT_SPANS: Record<string, number> = {
  hero:     4, // [fork] as in the app: the tafel takes the row, the activity one column
};

function getSpan(id: string): number {
  return DEFAULT_SPANS[id] ?? 1;
}

function spanClass(span: number): string {
  if (span >= 4) return 'overview-grid__cell--span-4';
  if (span === 2) return 'overview-grid__cell--span-2';
  return '';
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

  // [fork] taller than wide at most two columns; the groups found are in columns as well
  const portrait = useMediaQuery('(orientation: portrait)');
  const shownIds = filtering ? found.map((g) => g.id).join() : visibleIds.join();
  useLevelGrid(pageRef, !onActivity && !editMode && shownIds !== '', [`${onActivity} ${filtering}`, shownIds, portrait], {
    most: portrait ? 2 : 4,
    span: (id) => (id === 'hero' ? 4 : 1),
  });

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

  const handleReorder = useCallback(
    (newOrder: string[]) => {
      updateCustomization({ automationSectionOrder: newOrder });
    },
    [updateCustomization]
  );

  // [fork] Glas edit bar (plan docs/glas/PLAN-ETAPPE-5.md K96): ‹ ›, the eye and the phone as on the overview. The names:
  // the hero is the "Overview" as on the energy page, the activity its title, a category its name.
  const glasEdit = useGlasSectionEdit({
    visibleIds: orderedIds,
    onReorder: handleReorder,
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
      blank={!day.runs && !day.failed}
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
              <div key={group.id} className="overview-grid__cell" data-section={group.id}>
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
            const sc          = spanClass(getSpan(id));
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
      )}
      {windowOf}{/* [fork] */}
    </div>
  );
}
