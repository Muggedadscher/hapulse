/**
 * @hapulse/core — Public API
 *
 * Pure TypeScript, zero React/DOM dependencies.
 * All Home Assistant interaction goes through this module.
 */

// Connection
export { connectToHA, startHASignIn, resumeHASession, HAConnection } from './connection.js';
export type { ConnectToHAOptions, HASignInOptions, HAResumeOptions } from './connection.js';

// Re-export AuthData so callers can type the saveTokens/loadTokens callbacks
export type { AuthData } from 'home-assistant-js-websocket';

// Errors
export { HAAuthError, HAConnectionError } from './errors.js';

// OAuth (mobile-friendly authorization-code flow helpers)
export { buildHAAuthorizeUrl, exchangeHAAuthCode, connectWithAuthData } from './oauth.js';

// Themes
export {
  THEMES,
  THEME_NAMES,
  THEME_LABELS,
  resolveThemeMode,
  accentOverride,
} from './themes.js';
export type { ThemeName, ThemeMode, ResolvedMode, ThemeTokens } from './themes.js';

// i18n
export { LOCALES, LOCALE_LABELS, translate, resolveLanguage } from './i18n.js';
export type { Dict, Locale } from './i18n.js';
export { lookupEntityState, humanizeState } from './entityStates.js';
export type { StateTranslations, StateLookupOptions, EntityStateLabel } from './entityStates.js';

export { RELEASES, CURRENT_VERSION, CHANGE_KINDS, releasesSince, compareVersions } from './changelog.js';
export type { Release, ReleaseSection, ChangeKind } from './changelog.js';

// Rooms
export { buildRooms, roomSummary, resolveEntityAreaId, buildDeviceAreaMap } from './rooms.js';
export type { DeviceAreaMap } from './rooms.js';

// System Monitor metric identification
// Music Assistant (library browsing — issue #2)
export {
  MA_MEDIA_TYPES,
  findMusicAssistant,
  parseMALibraryPage,
  parseMASearchResults,
  parseMAQueue,
  demoQueueSnapshot,
  DEMO_MA_LIBRARY,
  demoLibraryPage,
} from './musicAssistant.js';
export * from './music.js'; // [fork]
export { MARefusedError, MusicAssistantClient, parseMAFirstEditable, parseMAFullQueueItems, parseMAQueuesArtwork } from './maClient.js'; // [fork] + refused, first editable
export type { MAFullQueueItem, MAQueueArtwork } from './maClient.js';

export type {
  MAQueueItem,
  MAQueueSnapshot,
  MAMediaType,
  MAEnqueueMode,
  MAMediaItem,
  MALibraryPage,
  MusicAssistantInfo,
} from './musicAssistant.js';

// Alarm panel selection
export { pickAlarmPanel, sortAlarmPanels } from './alarm.js';

// Entity history + logbook (detail modal)
export {
  parseHistoryStates,
  parseLogbookEntries,
  isNumericHistory,
  generateDemoHistory,
  demoLogbookFromHistory,
} from './history.js';
export type { HistoryPoint, LogbookEntry } from './history.js';

export { indexSystemMonitor, pickSystemMetrics } from './systemMonitor.js';
export type { SystemMonitorIndex, SystemMetricFamily, SystemMetrics } from './systemMonitor.js';
export { systemMetricNamer, dataSizeBytes, formatDataSize } from './systemMetricDisplay.js'; // [fork]
// [fork] the automations page
export {
  AUTOMATION_GENERAL, automationCategory, automationGroups, automationHours, automationItems, automationRooms, automationsByHour,
  automationShortName, automationSummary, automationTrigger, automationTriggers, busiestAutomation, demoAutomationLog,
  followAutomationRuns, matchAutomations, mergeAutomationRuns, parseAutomationRuns, recentAutomations, sortAutomations, triggerSymbol,
} from './automationsPage.js';
export type {
  AutomationFilter, AutomationGroup, AutomationHour, AutomationHourRow, AutomationItem, AutomationRun, AutomationSummary, AutomationTrigger,
} from './automationsPage.js';
// [fork] the devices page and a device's window
export {
  deviceGroups, deviceHidden, deviceLook, deviceModel, deviceRowControl, deviceRowName, deviceSearch, deviceSections,
  deviceUnavailable, hideEntities, numberStep, stepNumber,
} from './devicesPage.js';
export type { DeviceFilter, DeviceLook, DeviceOption, DeviceRowControl, DeviceSection, DeviceTone, NumberStep } from './devicesPage.js';
// [fork] the system page
export {
  BATTERY_WEEKS, batteryTrendLines, batteryTrendStart, changeDays, changeSymbol, demoBatteryWeeks, deviceBatteries, deviceSymbol,
  fastBatteryDrop, metricLoad, monitorRows, parseBatteryWeeks, recentChanges, systemCardOrder, systemMetrics, systemTafel, unavailableReport,
} from './systemPage.js';
export type {
  BatteryDrop, BatteryLevel, BatteryTrendPoint, BatteryWeek, DeviceBattery, SystemGauge, SystemLevel, SystemLoad, SystemMetric,
  SystemMetricValue, SystemTafelFacts, UnavailableDevice, UnavailableReport,
} from './systemPage.js';

// [fork] The overview's title and device tiles
export { homeName, nameWithRoom, overviewDevices, overviewFavorites, overviewLook } from './overviewPage.js';
export type { OverviewDevices, OverviewLook, OverviewTone } from './overviewPage.js';
export { DAY_SKY, climateSpan, dayPart, firstName, greetingName } from './daylight.js';
export type { ClimateSpan, DayPart, SkyColors } from './daylight.js';

// Domain helpers
export { domainOf, isToggleable, formatEntityState, domainIcon, isFavoriteRelevant } from './domain.js';

// Room icon utilities
export { roomIconName, roomStatusIconName, roomKind, CANONICAL_ROOM_ICONS, ROOM_KINDS, ROOM_KEYWORDS, MDI_TO_LUCIDE, ICON_BY_KIND } from './roomIcons.js'; // [fork] tables exported for the iOS app
export type { RoomIconName, RoomKind } from './roomIcons.js';

// HA icon string → @mdi/js export name converter
export { mdiIconExportName } from './mdiIcon.js';

// Types
export type {
  HassEntity,
  HassEntityAttributes,
  HassEntityMap,
  WeatherForecast,
  AreaRegistryEntry,
  DeviceRegistryEntry,
  EntityRegistryEntry,
  Registries,
  Room,
  RoomSummary,
  ConnectionStatus,
  UnsubscribeFunc,
  HAUser,
  PersistentNotification,
} from './types.js';

// Demo data
export {
  DEMO_ENTITIES,
  DEMO_REGISTRIES,
  DEMO_NOTIFICATIONS,
  createDemoTicker,
  applyDemoService,
} from './demo.js';

// Devices
export {
  buildDeviceModels,
  summarizeDevices,
  deviceEntityCategory,
} from './devices.js';
export type {
  DeviceModel,
  DeviceEntityRef,
  DeviceEntityCategory,
  DevicesSummary,
} from './devices.js';

// Energy
export {
  computeEnergyDashboard,
  energyStatisticIds,
  energyPeriodRange,
  isEnergyConfigured,
  gasDisplayUnit, // [fork]
  DEMO_ENERGY_PREFS,
  demoEnergyStatistics,
  DEMO_BATTERY_KWH, // [fork]
} from './energy.js';
export type {
  EnergyPreferences,
  EnergySource,
  GridSource,
  SolarSource,
  BatterySource,
  GasSource,
  WaterSource,
  DeviceConsumption,
  StatisticValue,
  StatisticsMap,
  StatisticsPeriod,
  EnergyPeriod,
  EnergyRange,
  EnergyDashboard,
  EnergyDeviceUsage,
  EnergyWaterUsage,
  EnergySeriesPoint,
  PowerConfig, // [fork]
} from './energy.js';

// [fork] Sensor history — numeric sample parsing + demo data for the Pool
// runtime chart. Distinct from upstream's history.ts (entity detail modal).
export { parseNumericHistory, demoHistory } from './sensorHistory.js';
export type { RawHistoryState, SensorHistoryPoint } from './sensorHistory.js';

// [fork] Doorbell — ring detection, missed rings, setup suggestions (DOM-free, shared with the iOS app)
export {
  DOORBELL_AUTO_CLOSE_DEFAULT,
  DOORBELL_FRESH_MS,
  DOORBELL_MERGE_MS,
  DOORBELL_HISTORY_DAYS,
  doorbellDomain,
  sanitizeDoorbellSettings,
  setDoorbellSetting,
  findDoorbells,
  resolveDoorbells,
  doorbellRingAt,
  doorbellRingsFromHistory,
  mergeRings,
  missedRings,
  lockCandidates,
  doorbellOpenService,
  chimeTone,
  chimeVolume,
  doorbellGongGain,
  DOORBELL_SETTING_DEFAULTS,
  DOORBELL_CHIME_DEFAULT_TONE,
  quickReplyOptions,
  suggestDoorbellCamera,
} from './doorbell.js';
export type { DoorbellChime, DoorbellConfig, DoorbellDomain, DoorbellSetting, FoundDoorbell } from './doorbell.js';
// [fork] Front-door controller: the "Haustür" page (doorController.ts)
export {
  DOOR_ENTITY_NAMES,
  findDoorControllers,
  nodeNameGuess,
  doorServiceStem,
  DOOR_SOURCE_MAX_BYTES,
  doorOpenSource,
  doorLockState,
  DOOR_BUZZ_S,
  DOOR_BUZZ_CONTACT_S,
  doorBuzzTime,
  doorBuzzLeft,
  doorContactState,
  doorContactOf,
  isDoorContact,
  doorView,
  DOOR_LEFT_OPEN_MS,
  doorLeftOpen,
  doorHealth,
  doorNewestOpening,
  doorLockout,
  doorLastOpened,
  doorPersonName,
  DOOR_EVENT_KINDS,
  DOOR_LOG_TEXT,
  parseDoorLogMessage,
  doorActivityMatches,
  splitDoorSource,
  groupDoorActivity,
  DOOR_WRONG_MERGE_MS,
  DOOR_RING_ANSWER_MS,
  buildDoorActivity,
  DOOR_ACTIVITY_DAYS,
  doorFingerLog,
  doorFingerUse,
  DOOR_LOG_AUTOMATION_PREFIX,
  doorLogAutomationId,
  doorLogAutomation,
  doorRights,
} from './doorController.js';
export type {
  DoorController,
  DoorEntityRole,
  DoorLockState,
  DoorContactState,
  DoorView,
  DoorHealth,
  DoorLockout,
  DoorFingerLog,
  DoorFingerUse,
  DoorEventKind,
  DoorLogEvent,
  DoorActivityItem,
  DoorActivityFilter,
  DoorActivityRow,
  RawLogbookRow,
  DoorRights,
} from './doorController.js';
export {
  DOOR_FINGERS,
  DOOR_HANDS,
  doorFingerStored,
  doorFingerKey,
  sameDoorName,
  DOOR_NAME_MAX_BYTES,
  tidyDoorName,
  doorNameProblem,
  parseDoorFingerPart,
  mergeDoorFingerParts,
  isDoorResident,
  doorResidents,
  doorGuests,
  DOOR_GUEST_TERMS,
  doorEndOfDay,
  doorGuestUntil,
  DOOR_ENROLL_S,
  doorEnrollNext,
  doorEnrollLeft,
  doorRefused,
  doorNothingToCancel,
} from './doorFingers.js'; // [fork] fingerprints and guests of the front-door controller
export type {
  DoorFingerName,
  DoorHand,
  DoorFingerKey,
  DoorNameProblem,
  DoorFinger,
  DoorFingerPerson,
  DoorFingerList,
  DoorFingerPart,
  DoorResident,
  DoorGuest,
  DoorGuestTerm,
  DoorEnrollStep,
  DoorEnrollReason,
  DoorEnroll,
} from './doorFingers.js';
export {
  DOORBELL_GONG_FILE,
  DOORBELL_GONG_MEDIA_ID,
  doorbellSpeakerAutomation,
  doorbellSpeakerAutomationId,
  findDoorbellSpeakers,
  readDoorbellSpeakerAutomation,
} from './doorbellSpeakers.js'; // [fork] doorbell gong on speakers
export type { DoorbellSpeaker, DoorbellSpeakerAutomationInput } from './doorbellSpeakers.js';

// [fork] Pool pump — schedule model + timeslot conversion (DOM-free)
export {
  POOL_DAY_MINUTES,
  POOL_WEEKDAYS,
  hhmmToMinutes,
  minutesToHHMM,
  normalizeWindows,
  sortWeekdays,
  parseWeekdays,
  weekdaysToScheduler,
  parseScheduleAttributes,
  buildScheduleTimeslots,
  scheduleOnMinutes,
  tidyDaySlots,
  normalizeDaySlots,
  windowsToDaySlots,
  daySlotsToWindows,
  dailyRuntimeBars,
  poolDayStarts, // [fork]
  poolWindowsToPeriods, // [fork]
  poolPeriodsToWindows, // [fork]
  POOL_MAX_PERIODS, // [fork]
  POOL_FIRST_PERIOD, // [fork]
  POOL_MANUAL_MIN_MINUTES,
  POOL_MANUAL_MAX_MINUTES,
  POOL_MANUAL_PRESETS_MIN,
  clampManualMinutes,
  minutesToDurationString,
  formatManualDuration,
} from './pool.js';
export type {
  PoolWeekday,
  PoolWindow,
  PoolScheduleModel,
  PoolScheduleAction,
  PoolTimeslot,
  RawScheduleAttributes,
  BuildTimeslotsOptions,
  PoolDaySlot,
  PoolDayRuntime,
} from './pool.js';

// [fork] Waste collection — auto-detect + de-duplicate bin sensors (DOM-free)
export { detectWasteBins, parseWasteSensor, parseWasteDate, wasteTypeName } from './waste.js';
export type { WasteBin, WasteCollection, DetectWasteOptions } from './waste.js';

// [fork] Sentinel NVR — the data model now lives in the shared package @sentinel-nvr/web/api
export { oauthCallbackMatches } from './oauthGuard.js'; // [fork]
// [fork] Two-factor sign-in of Home Assistant
export {
  TOTP_DIGITS,
  TOTP_MODULE,
  applePasswordsLink,
  localDay,
  readTwoFactorAnswer,
  signInHost,
  totpCode,
  twoFactorAskDue,
  twoFactorDigits,
  twoFactorLateCodes,
  twoFactorState,
} from './twoFactor.js';
export type { RawTwoFactorUser, TwoFactorAnswer, TwoFactorSetup, TwoFactorState } from './twoFactor.js';
// [fork] The homes the sign-in page offers
export { SIGN_IN_HOMES_FILE, SIGN_IN_HOMES_MAX, readSignInHomes } from './signInHomes.js';
export type { SignInHome } from './signInHomes.js';
export { formatNumber } from './numberFormat.js'; // [fork]
export type { NumberFormatOptions } from './numberFormat.js'; // [fork]

// [fork] Garage doors / gates — cover.* with device_class garage|gate, handled like locks
export {
  GARAGE_DEVICE_CLASSES,
  isGarageDoor,
  isGate,
  garageStatus,
  garageIsOpen,
  garageSupports,
  garageCanStop,
  garageCanAct,
  garageTargets,
  garageNeedsDialog,
  garageSummary,
  garageMdiIcon,
} from './garage.js';
export type { GarageStatus, GarageService, GarageSummary } from './garage.js';

// [fork] Release notes of the fork's own extensions (F1, F2, …) — shown next to upstream's
export { FORK_RELEASES, CURRENT_FORK_VERSION, forkLabel, forkReleasesSince, pickText, renderForkChangelogMarkdown } from './forkChangelog.js';
export type { ForkRelease, ForkReleaseSection, ForkText } from './forkChangelog.js';

// [fork] Second style "Glas" — design tokens, accent/contrast math (DOM-free; applied by the dashboard's glasAppearance)
export {
  UI_STYLES,
  GLAS_STRENGTHS,
  GLAS_COLORS,
  GLAS_TINT,
  GLAS_SURFACE_TINT,
  GLAS_SHADOWS,
  GLAS_SPRINGS,
  parseColor,
  toHex,
  compositeOver,
  relativeLuminance,
  contrastRatio,
  hslToHex,
  glassOver,
  sheetOver,
  windowGround,
  resolveMix,
  glasAccent,
  focusPair,
  glasThemeTokens,
  classicTokenVar,
  glasColorVar,
  glasCssVars,
  glasContrastPairs,
} from './glasTokens.js';
export type { GlasMode, GlasStrength, UiStyle, GlasColorKey, Rgba, GlasAccent, GlasInput, ContrastPair } from './glasTokens.js';

// [fork] Lock summary shared by the chip, the security cards and the home hints
export { lockSummary, lockTone, lockIsOpen, lockHasProblem, lockUnreachable } from './locks.js';
export type { LockSummary, LockTone } from './locks.js';
// [fork] Door and window contacts: open, closed or without a connection
export { contactStatus, contactSummary, contactTone, sortContacts } from './contacts.js';
export type { ContactStatus, ContactSummary } from './contacts.js';

// [fork] Home hints, active scenes, Glas energy chart and card sizes (docs/glas/PLAN-ETAPPE-4.md)
export { collectHints, DOOR_OPEN_MINUTES } from './hints.js';
export type { Hint, HintKind, HintSeverity, HintOptions, HintResult } from './hints.js';
export { activeSceneIds, sceneMembers, ACTIVE_SCENE_GRACE_MS, ACTIVE_SCENE_MAX_AGE_MS } from './activeScene.js';
export type { ActiveSceneOptions } from './activeScene.js';
export { SCENE_ACTIVITY_MAX, SCENE_GENERAL, sceneActivatedAt, sceneAreaIds, sceneUsage } from './scenesPage.js';
export type { SceneUsage } from './scenesPage.js';
export { sceneIconName, sceneTone } from './sceneLook.js';
export type { SceneIconName, SceneTone } from './sceneLook.js';
export {
  glasEnergyWindow,
  glasEnergyBars,
  energyAxis,
  energyAverage,
  hiddenTicks,
  barPercent,
  glasEnergyCompare,
  trimStatistics,
  energyChange,
} from './glasEnergy.js';
export type { GlasEnergyPeriod, GlasEnergyWindow, GlasEnergyBar, GlasEnergyAxis } from './glasEnergy.js';
// [fork] Energy page after draft v5: origins, destinations, power now, battery (glas/energie-neu/umsetzung/PLAN.md)
export {
  allocateEnergy,
  energyPageWindow,
  energyPageCompare,
  energyOriginBars,
  sharePercents,
  energyShares,
  energyPowerIds,
  powerWatts,
  energyPowerNow,
  energyNowSentence,
  batteryStatus,
  POWER_FLOW_MIN,
  energyBatteryIds,
  combinedSoc,
  combinedSocSeries,
  simplifyLine,
  demoBatterySoc,
} from './energyFlow.js';
// [fork] the battery's past in phases (history in the battery's window)
export { batteryEnergy, batteryJumpSpan, batteryPhases, demoBatteryDays, demoBatteryStatistics } from './batteryHistory.js';
export type { BatteryEnergy, BatteryPhase, BatteryPhaseKind, BatteryPhaseOptions } from './batteryHistory.js';
export type {
  EnergyAllocation,
  EnergyPageWindow,
  EnergyOriginBar,
  EnergyShares,
  EnergyPowerIds,
  EnergyPowerNow,
  EnergyNowSentence,
  BatteryState,
  BatteryStatus,
  BatteryLimits,
  EnergyBatteryIds,
} from './energyFlow.js';
export {
  BATTERY_PROFILES,
  findBatteryDetails,
  batteryDetails,
  batteryRange,
  batteryControls,
  batterySlider,
  batteryWrites,
} from './batteryDetails.js';
export type {
  BatteryProfile,
  BatteryDetailIds,
  BatteryDetails,
  BatteryModeKey,
  BatteryRange,
  BatteryLimitControl,
  BatteryModeOption,
  BatteryModeControl,
  BatteryControls,
  BatterySlider,
  BatteryDraft,
  BatteryWrite,
} from './batteryDetails.js';
export {
  batteryCommandOf,
  batterySetpointOf,
  sameBatteryCommand,
  BATTERY_POWER_STEP,
  BATTERY_POWER_START,
  batterySetpointControl,
  batteryPowerStops,
  batteryStartPower,
  BATTERY_PLAN_TAG,
  BATTERY_PLAN_NAME,
  batteryPlanTimeslots,
  parseBatteryPlan,
  isBatteryPlanEntity,
  addBatteryPeriod,
  batteryPlanAt,
  BATTERY_MAX_PERIODS,
  BATTERY_FIRST_PERIOD,
  batteryPlanState,
  batteryPlanRivals,
  batterySteer,
  batteryControlNow,
  batteryControlShown,
  sameBatteryControl,
  batteryPlanProblem,
  clampBatterySetpoint,
  batteryPlanOutOfRange,
  batteryPlanMismatch,
  batteryModeKey,
  batterySaveCalls,
  batterySaved,
  batteryRecheck,
  batteryPlanRunCall,
  batteryPlanOffCall,
} from './batteryControl.js';
export type {
  BatteryCommandKind,
  BatteryCommand,
  BatterySetpointControl,
  BatteryPlanPeriod,
  BatteryTimeslot,
  BatteryPlanState,
  BatterySteer,
  BatteryControlDraft,
  BatteryCallPart,
  BatteryCall,
  BatterySaveDraft,
  BatterySaved,
} from './batteryControl.js';
export { roomGlances, lightPercent, climateTone } from './roomGlance.js';
export type { RoomGlance, ClimateTone } from './roomGlance.js';
export { setpointRing, ringFraction, ringValue, blindPosition, blindsSummary, blindsStandAt, isBlind, RING_START, RING_SWEEP } from './overviewControls.js'; // [fork]
export type { RingRange, RingLimits, BlindsState, BlindsSummary } from './overviewControls.js';
export { roomTemperature, roomTemperatureSources, automaticRoomTemperature, isRoomTemperatureSource, withRoomTemperature } from './roomTemperature.js'; // [fork]
export type { RoomTemperature, RoomTemperatureSource } from './roomTemperature.js'; // [fork]

// [fork] The summary chips' counts, shared with the subtitles of their windows (docs/glas/PLAN-ETAPPE-5.md K97)
export { chipCounts } from './chipCounts.js';
export type { ChipCounts, ChipCountOptions } from './chipCounts.js';

// [fork] The fork's spelling of upstream texts, laid over the dictionaries (docs/glas/PLAN-TEXTE.md)
export { withCase } from './textCase.js';

// [fork] Heating plan per room: entities, schedule periods, status line (glas/heizung-zeitplan/PLAN.md)
export {
  HEATING_PLAN_LABEL,
  HEATING_PLAN_SAVE_AUTOMATION,
  HEATING_MAX_BLOCKS,
  HEATING_WEEKDAYS,
  isHeatingPlanEntry,
  findHeatingPlans,
  normalizeHeatingTime,
  heatingMinutes,
  sortHeatingBlocks,
  emptyHeatingWeek,
  parseHeatingWeek,
  validHeatingBlocks,
  sameHeatingBlocks,
  heatingWeekMatches,
  heatingSaveDays,
  heatingDayGroups,
  heatingDayGroupKind,
  heatingWeekday,
  heatingPlanStatus,
  heatingWindowSensors,
  heatingThermostatDeviates,
  heatingThermostatAreas,
  HEATING_FOLLOW_GRACE_MS,
} from './heatingPlan.js';
export type {
  HeatingWeekday,
  HeatingBlock,
  HeatingWeek,
  HeatingPlanEntities,
  HeatingSaveDay,
  HeatingDayGroup,
  HeatingDayGroupKind,
  HeatingPhase,
  HeatingUntil,
  HeatingPlanStatus,
  HeatingStatusInput,
  HeatingFollowInput,
} from './heatingPlan.js';
export { DEMO_HEATING, demoHeatingWeek, tickDemoHeating } from './heatingPlanDemo.js';
// [fork] Editing the comfort periods (Etappe 2b)
export {
  HEATING_STEP_MINUTES,
  HEATING_NEW_DAY_BLOCK,
  heatingTimeOf,
  snapHeatingMinutes,
  heatingEdgeRange,
  moveHeatingEdge,
  heatingRingMinutes,
  heatingRingAngle,
  addHeatingBlock,
  removeHeatingBlock,
  heatingBlockMinutes,
  heatingFieldMinutes,
  heatingFieldValue,
  heatingWeekWith,
  heatingChangedDays,
} from './heatingEdit.js';
export type { HeatingEdge } from './heatingEdit.js';
// [fork] Setting up a room's plan with one button (Etappe 4)
export {
  HEATING_BLUEPRINT_PATH,
  HEATING_SKIP_LABEL,
  HEATING_SKIP_LABEL_NAME,
  HEATING_PLAN_LABEL_NAME,
  HEATING_AUTOMATION_CATEGORY,
  HEATING_HELPER_CATEGORY,
  heatingRoomSlug,
  heatingSetupAutomationId,
  heatingCanHeat,
  heatingCanCool,
  findHeatingSetupRooms,
  heatingRelatedIds,
  heatingCoveredThermostats,
  heatingSetupContacts,
  heatingSnapTemp,
  heatingSetupTemps,
  heatingSetupIds,
  heatingSuffixedEntityId,
  heatingAutomationConfig,
  heatingPriorStates,
} from './heatingSetup.js';
export type {
  HeatingSetupRoom,
  HeatingSetupInput,
  HeatingSetupContact,
  HeatingSetupTemps,
  HeatingSetupIds,
  HeatingStoredItem,
  HeatingAutomationInput,
  HeatingPriorState,
} from './heatingSetup.js';
export { demoHeatingSetup, DEMO_SETUP_ATTRIBUTE } from './heatingPlanDemo.js';
export type { DemoHeatingSetup } from './heatingPlanDemo.js';
// [fork] Periods of a day and the rules of the ring/time-field editor (heating plan + pool schedule)
export {
  PERIOD_STEP_MINUTES,
  periodMinutes,
  periodTimeOf,
  snapPeriodMinutes,
  sortPeriods,
  periodEdgeRange,
  movePeriodEdge,
  shiftPeriod,
  periodRingMinutes,
  periodRingAngle,
  addPeriod,
  removePeriod,
  periodLength,
  periodFieldMinutes,
  periodFieldValue,
  samePeriods,
} from './timePeriods.js';
export type { TimePeriod, PeriodEdge, AddPeriodOptions } from './timePeriods.js';
// [fork] Humidifier card rules (humidifier.ts) and the demo bathroom's dehumidifier (humidifierDemo.ts)
export { humidifierTone, humiditySetpoint, stepHumidity, currentHumidity } from './humidifier.js';
export type { HumidifierTone, HumiditySetpoint } from './humidifier.js';
export { DEMO_DEHUMIDIFIER } from './humidifierDemo.js';
// [fork] Settings model, scope rules and connection secrets, shared by the web store and the iOS app (moved from the dashboard, iOS W1)
export {
  DEFAULT_CUSTOMIZATION,
  migrateTheme,
  isThemeMode,
  parseLanguagePref,
  sanitizeCustomization,
  migratePoolChip,
  migrateGarageChip,
  migrateLocksChip,
  migrateWasteSection,
  migrateHintsSection,
  migrateNvrOnTop,
  migrateNvrSection,
  NAV_ORDER_V2_HEAD,
  migrateNavOrderV2,
  migrateCustomization,
  hydrateCustomization,
  importedCustomization,
} from './settingsModel.js';
export type { CustomizationSettings, ScopedState } from './settingsModel.js';
export {
  USER_CUSTOMIZATION_KEYS,
  SECRET_CUSTOMIZATION_KEYS,
  GLOBAL_TOP_KEYS,
  USER_TOP_KEYS,
  DEVICE_TOP_KEYS,
  isGlobalCustomizationKey,
  extractGlobal,
  extractUser,
  extractSecrets,
  diffGlobal,
  hasChanges,
  mergeGlobal,
  isValidGlobalDoc,
  isValidUserPayload,
  applyGlobalSettings,
  applyUserSettings,
  sharedSecretsFor,
} from './settingsScope.js';
export type {
  GlobalCustomization,
  GlobalSettingsPayload,
  UserSettingsPayload,
  SharedSecrets,
  GlobalUserRef,
  GlobalSettingsDoc,
  ScopedPatch,
} from './settingsScope.js';
export { originOf, maOriginOf, ownHapulseAddress, splitUrlToken, migrateUrlToken, keepDeviceSecrets } from './settingsSecrets.js';
export type { DeviceSecretsFields } from './settingsSecrets.js';
// [fork] room page sections (moved from apps/dashboard Room.tsx, lib/order.ts, lib/defaultSlot.ts)
export {
  applyStoredOrder,
  withDefaultSlot,
  stripRoomName,
  ROOM_SECTION_ORDER,
  roomSections,
  combinedEntityOrder,
} from './roomSections.js';
export type { RoomSectionKey, RoomSection, RoomSectionsInput, RoomSections } from './roomSections.js';
// [fork] the settings' accent colours
export { ACCENT_PRESETS, accentPresetOf, nearestAccentPreset } from './accentPresets.js';
export type { AccentPreset, AccentPresetId } from './accentPresets.js';
// [fork] weather forecasts (weather/subscribe_forecast)
export { supportsForecast, preferredForecastType, parseForecast, upcomingForecast } from './weatherForecast.js';
export { weatherWet, weatherOutlook, weatherBars, sunToday, windBearing, windFrom, uvClass } from './weather.js'; // [fork]
export type { WeatherWet, WeatherOutlook, WeatherBar, SunTimes, WindFrom, UvClass } from './weather.js'; // [fork]
export type { ForecastType } from './weatherForecast.js';

// [fork] the settings as a file (as the app's SettingsBackup.swift)
export {
  BACKUP_FILE_NAME,
  BACKUP_KINDS,
  BACKUP_MAX_BYTES,
  applyBackupChange,
  backupChange,
  backupDifferences,
  backupStillUndone,
  backupUndo,
  isEmptyChange,
  readBackup,
} from './settingsBackup.js';
export type { BackupChange, BackupDifference, BackupKind } from './settingsBackup.js';
