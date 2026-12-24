/**
 * [fork] What the native iOS app (`apps/ios`) does with each setting of the web.
 *
 * WHY: web and app show the same home and stay as equal as possible (Jannick, 2026-12-22). A setting added on the web
 * alone used to go unnoticed in the app (the doorbell's sound switches did). The `Record` types below make `tsc` fail
 * for a setting without an entry, and apps/dashboard/test/appParity.test.ts fails when an entry does not match what the
 * app's Swift code reads.
 *
 * ADDING A SETTING: give it an entry here in the same PR. Not in the app yet = `later` with the page or step that brings
 * it, plus a row in docs/GLEICHSTAND.md. When the app starts to read a setting, the same PR changes its entry.
 *
 * Only types and tests use this table; it is not exported from the package index and never reaches the bundle.
 */

import type { DoorbellSetting } from './doorbell.js';
import type { CustomizationSettings } from './settingsModel.js';
import type { DEVICE_TOP_KEYS, GLOBAL_TOP_KEYS, USER_TOP_KEYS } from './settingsScope.js';

export type AppUse =
  /** The app reads it and it has the same effect as on the web. */
  | 'read'
  /** One-time marker of the web's own migrations; the app only runs the same migrations. */
  | 'migration'
  /**
   * `partial` — the app reads it, but not with its full effect;
   * `later` — the app does not read it yet;
   * `web` — it stays a web setting on purpose.
   */
  | { state: 'partial' | 'later' | 'web'; why: string };

const partial = (why: string): AppUse => ({ state: 'partial', why });
const later = (why: string): AppUse => ({ state: 'later', why });
const web = (why: string): AppUse => ({ state: 'web', why });

const MUSIC_CONNECTION = later('direkte Verbindung zu Music Assistant (Warteschlange sortieren)');
const MUSIC_UNUSED = web('auch das Web liest es nicht: die Musikseite hat eine feste Reihenfolge');

export const APP_CUSTOMIZATION: Record<keyof CustomizationSettings, AppUse> = {
  roomOrder: 'read',
  hiddenRooms: 'read',
  hiddenEntities: 'read',
  entityOverrides: partial('eigener Name ja, eigenes Symbol noch nicht'),
  homeChips: 'read',
  entityOrder: 'read',
  favorites: 'read',
  libraryPlayerId: 'read',
  maServerUrl: MUSIC_CONNECTION,
  maToken: MUSIC_CONNECTION,
  weatherEntity: later('Wetter fehlt in der App noch ganz'),
  homeSectionOrder: 'read',
  hiddenSections: 'read',
  roomSectionOrder: 'read',
  roomSectionSpans: later('Bearbeiten der Raumseite'),
  navOrder: 'read',
  hiddenNav: 'read',
  homeSectionSpans: 'read',
  homeSectionHeights: web('in der App ist jede Karte so hoch wie ihr Inhalt'),
  automationSectionOrder: 'read',
  hiddenAutomationSections: 'read',
  automationSectionSpans: 'read',
  automationSectionHeights: partial('begrenzt in der App keine Karte; S, M und L beim Bearbeiten heben die Grenze auf, wie im Web'),
  sceneSectionOrder: 'read',
  hiddenSceneSections: 'read',
  sceneSectionSpans: 'read',
  sceneSectionHeights: partial('begrenzt in der App keine Karte; S, M und L beim Bearbeiten heben die Grenze auf, wie im Web'),
  musicSectionOrder: MUSIC_UNUSED,
  hiddenMusicSections: 'read',
  musicSectionSpans: MUSIC_UNUSED,
  securitySectionOrder: 'read',
  hiddenSecuritySections: 'read',
  securitySectionSpans: 'read',
  securitySectionHeights: partial('begrenzt in der App keine Karte; S, M und L beim Bearbeiten heben die Grenze auf, wie im Web'),
  // no switch and no effect on the web since F99; the app still reads it until its settings follow
  editingEnabled: 'read',
  systemSectionOrder: 'read',
  hiddenSystemSections: 'read',
  systemSectionSpans: 'read',
  systemSectionHeights: partial('begrenzt in der App keine Karte; S, M und L beim Bearbeiten heben die Grenze auf, wie im Web'),
  energySectionOrder: 'read',
  hiddenEnergySections: 'read',
  energySectionSpans: 'read',
  energySectionHeights: partial('begrenzt in der App keine Karte; S, M und L beim Bearbeiten heben die Grenze auf, wie im Web'),
  mobileHiddenSections: 'read',
  mobileHiddenAutomationSections: 'read',
  mobileHiddenSceneSections: 'read',
  mobileHiddenMusicSections: 'read',
  mobileHiddenSecuritySections: 'read',
  mobileHiddenSystemSections: 'read',
  mobileHiddenEnergySections: 'read',
  scryptedUrl: 'read',
  hapulseUrl: 'read',
  scryptedToken: 'read',
  detailHistoryRange: 'read',
  poolChipMigrated: 'migration',
  garageChipMigrated: 'migration',
  locksChipMigrated: 'migration',
  wasteSectionMigrated: 'migration',
  nvrSectionMigrated: 'migration',
  hintsSectionMigrated: 'migration',
  tallSections: partial('nur beim Bearbeiten der Seiten Energie, System, Sicherheit, Szenen und Automationen; L sieht dort aus wie M'),
  navOrderV2Migrated: 'migration',
  nvrCameraRooms: 'read',
  doorbells: 'read',
  doorContacts: 'read',
  roomTemperatureSource: 'read',
  uiStyle: web('die App kennt nur Glas'),
  glassStrength: web('regelt iOS'),
  reduceTransparency: web('regelt iOS'),
};

/** Fields of one entry of `customization.doorbells`. */
export const APP_DOORBELL: Record<keyof DoorbellSetting, AppUse> = {
  entityId: 'read',
  enabled: 'read',
  lockEntity: 'read',
  wallSound: partial('gelesen, aber ohne Wirkung, bis die App einen Wand-Display-Modus hat'),
  wallVolume: partial('gelesen, aber ohne Wirkung, bis die App einen Wand-Display-Modus hat'),
  otherSound: 'read',
  chimeTone: later('Klingel-Einstellungen; bis dahin stellt sie nur das Web ein'),
  speakers: later('Klingel-Einstellungen; bis dahin stellt sie nur das Web ein, klingeln lässt sie Home Assistant'),
  speakerVolume: later('Klingel-Einstellungen; bis dahin stellt sie nur das Web ein'),
};

/** Settings beside `customization`. */
export const APP_TOP: Record<
  (typeof GLOBAL_TOP_KEYS)[number] | (typeof USER_TOP_KEYS)[number] | (typeof DEVICE_TOP_KEYS)[number],
  AppUse
> = {
  theme: web('die App kennt nur Glas'),
  mode: web('Vorgabe für alle bis F98, seitdem ohne Wirkung; in der App regelt iOS Hell/Dunkel'),
  accentHue: 'read',
  appName: 'read',
  appIcon: 'read',
  appIconHidden: 'read',
  language: web('Sprache regelt iOS'),
  userName: web('die App begrüßt niemanden mit Namen, der Titel der Übersicht ist der Name des Zuhauses'),
  sidebarCollapsed: web('die Seitenleiste der App ist die von iPadOS'),
  lastSeenVersion: later('Fenster „Was ist neu“'),
  modeOverride: web('Hell/Dunkel regelt iOS'),
  lastSeenFork: later('Fenster „Was ist neu“'),
};
