/**
 * connectionStore — HA connection lifecycle, demo mode, persistence.
 *
 * The live HAConnection instance is kept in module scope (not in store state)
 * so Zustand doesn't proxy/clone the class instance.
 *
 * Supported modes:
 *  - 'oauth'  — signed in via HA's own login page (recommended, per-user)
 *  - 'token'  — long-lived access token (advanced / self-hosted)
 *  - 'demo'   — local demo data, no HA connection
 */

import { create } from 'zustand';
import {
  connectToHA,
  startHASignIn,
  resumeHASession,
  DEMO_ENERGY_PREFS, // [fork]
  DEMO_ENTITIES,
  DEMO_REGISTRIES,
  createDemoTicker,
  HAAuthError,
  HAConnectionError,
  oauthCallbackMatches, // [fork]
} from '@hapulse/core';
import type { HAConnection, AuthData, UnsubscribeFunc, HAUser, HassEntity, HassEntityMap } from '@hapulse/core';
import { useEntityStore } from './entityStore';
import { forgetOverview } from '../lib/lastOverview'; // [fork]
import { forgetPages } from '../lib/pageMemory'; // [fork]
import { onboardingRedirectUrl } from '../app/basename';
import { startHASettingsSync, stopHASettingsSync } from '../ha/settingsSync';
import { startGlobalSettings, stopGlobalSettings } from '../ha/globalSettings'; // [fork]
import { askEnergyStart, resetEnergyStart, setEnergyStart } from '../ha/energyStart'; // [fork]
import { demoEnergyPrefs } from '../ha/demoEnergy'; // [fork]
import { withDemoWeather } from '../ha/demoWeather'; // [fork]
import { withDoorDemoEntities, withDoorDemoRegistries } from '../door/doorDemo'; // [fork] Türcontroller
import { startDemoControl, stopDemoControl } from '../ha/demoControl'; // [fork] lab checks, demo only
import { isDefaultPersistenceAdapter } from '../persistence'; // [fork]
import { startTemperatureUnit, startDemoTemperatureUnit, stopTemperatureUnit } from '../ha/temperatureUnit'; // [fork] climate unit
import { startAutomationCategories, stopAutomationCategories } from '../ha/automationCategories'; // [fork] HA categories

// ---------------------------------------------------------------------------
// Module-scope connection state (not in Zustand state — mutable references)
// ---------------------------------------------------------------------------

// [fork] core's demo home has no name of its own
const DEMO_ZONE: HassEntity = {
  entity_id: 'zone.home', state: '1', attributes: { friendly_name: 'Demo Home', icon: 'mdi:home' },
  last_changed: new Date().toISOString(), last_updated: new Date().toISOString(), context: { id: 'demo', parent_id: null, user_id: null },
};

let _conn: HAConnection | null = null;
let _unsubEntities: UnsubscribeFunc | null = null;
let _unsubStatus: UnsubscribeFunc | null = null;
let _stopDemoTicker: (() => void) | null = null;

// ---------------------------------------------------------------------------
// Entity-update coalescing
//
// HA delivers one `state_changed` message per entity. Applying each one
// synchronously triggers a full re-render of every component that reads the
// entity map (Home, Room, SummaryChipsBar, …). After the tab is backgrounded
// (or the machine sleeps) the WebSocket reconnects and HA replays a burst of
// buffered updates; processing them one-by-one pins the main thread and makes
// the UI unresponsive (clicks/navigation never get a turn) while feeds appear
// to "go crazy".
//
// subscribeEntities always hands us the full, up-to-date entity map, so we keep
// only the latest snapshot and flush it to the store at most once per animation
// frame. requestAnimationFrame is paused while the tab is hidden, so a backlog
// collapses into a single flush when the user returns instead of replaying.
// ---------------------------------------------------------------------------

let _pendingEntities: HassEntityMap | null = null;
let _flushHandle: number | null = null;
const _hasRaf = typeof requestAnimationFrame === 'function';

function flushEntities(): void {
  _flushHandle = null;
  const next = _pendingEntities;
  _pendingEntities = null;
  if (next) useEntityStore.getState().setEntities(next);
}

function scheduleEntitiesUpdate(entities: HassEntityMap): void {
  _pendingEntities = entities;
  if (_flushHandle != null) return;
  _flushHandle = _hasRaf
    ? requestAnimationFrame(flushEntities)
    : (setTimeout(flushEntities, 16) as unknown as number);
}

function cancelPendingEntities(): void {
  if (_flushHandle != null) {
    if (_hasRaf) cancelAnimationFrame(_flushHandle);
    else clearTimeout(_flushHandle);
    _flushHandle = null;
  }
  _pendingEntities = null;
}

const PERSIST_KEY = 'hapulse:connection';
const HA_TOKENS_KEY = 'hapulse:ha-tokens';

// ---------------------------------------------------------------------------
// Store types
// ---------------------------------------------------------------------------

export type ConnectionMode = 'oauth' | 'token' | 'demo';

export type StoreStatus =
  | 'idle'
  | 'connecting'
  | 'connected'
  | 'reconnecting'
  | 'disconnected'
  | 'error';

interface PersistedConnection {
  url?: string;
  token?: string;
  demo?: boolean;
  mode?: ConnectionMode;
}

interface ConnectionState {
  url: string;
  token: string;
  demo: boolean;
  mode: ConnectionMode | null;
  status: StoreStatus;
  error?: string | undefined;
  /** The signed-in HA user. Null until fetchCurrentUser resolves, or in demo mode
   *  a synthetic user is set. Reset to null on disconnect. Not persisted. */
  currentUser: HAUser | null;
  /** True once the initial boot-time init() has settled (whether it resumed a
   *  session, found nothing, or failed). The boot gate waits on this to avoid
   *  flashing the login screen while an auto-reconnect is still in flight. */
  booted: boolean;
}

interface ConnectionActions {
  connect: (url: string, token: string) => Promise<void>;
  signInWithHomeAssistant: (url: string) => Promise<void>;
  /** Enter demo mode. `persist` (default true) writes the demo connection to
   *  localStorage; pass false for an ephemeral demo (e.g. the public /demo page)
   *  so it doesn't leak a demo connection into a real session. */
  startDemo: (persist?: boolean) => void;
  disconnect: () => void;
  init: () => Promise<void>;
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

function persistConnection(data: PersistedConnection): void {
  try {
    localStorage.setItem(PERSIST_KEY, JSON.stringify(data));
  } catch {
    // ignore quota errors
  }
}

function loadPersistedConnection(): PersistedConnection | null {
  try {
    const raw = localStorage.getItem(PERSIST_KEY);
    if (!raw) return null;
    return JSON.parse(raw) as PersistedConnection;
  } catch {
    return null;
  }
}

function clearPersistedConnection(): void {
  forgetOverview(); // [fork]
  forgetPages(); // [fork]
  try {
    localStorage.removeItem(PERSIST_KEY);
  } catch {
    // ignore
  }
}

function clearHATokens(): void {
  try {
    localStorage.removeItem(HA_TOKENS_KEY);
  } catch {
    // ignore
  }
}

/** saveTokens callback passed to getAuth — persists OAuth tokens to localStorage. */
function saveHATokens(tokens: AuthData | null): void {
  try {
    if (tokens === null) {
      localStorage.removeItem(HA_TOKENS_KEY);
    } else {
      localStorage.setItem(HA_TOKENS_KEY, JSON.stringify(tokens));
    }
  } catch {
    // ignore quota errors
  }
}

/** loadTokens callback passed to getAuth — reads OAuth tokens from localStorage. */
async function loadHATokens(): Promise<AuthData | null | undefined> {
  try {
    const raw = localStorage.getItem(HA_TOKENS_KEY);
    if (!raw) return undefined;
    return JSON.parse(raw) as AuthData;
  } catch {
    return undefined;
  }
}

// [fork] Boot-time retry: Home Assistant not reachable when the app starts (a wall tablet after a power cut boots
// faster than HA). Before, the token mode ended in `error` (no banner, no retry — an empty dashboard until someone
// reloaded) and OAuth stayed `disconnected` without ever trying again. Back-off 2 s → 60 s; any manual connect,
// sign-out or success stops it.
let _bootRetryT: ReturnType<typeof setTimeout> | null = null;
let _bootRetryN = 0;
function clearBootRetry(): void {
  if (_bootRetryT) clearTimeout(_bootRetryT);
  _bootRetryT = null;
}
function scheduleBootRetry(run: () => void): void {
  clearBootRetry();
  const delay = Math.min(60_000, 2000 * 2 ** _bootRetryN++);
  _bootRetryT = setTimeout(() => { _bootRetryT = null; run(); }, delay);
}

function teardown(): void {
  cancelPendingEntities();

  stopHASettingsSync();
  stopGlobalSettings(); // [fork]

  _unsubEntities?.();
  _unsubEntities = null;
  stopTemperatureUnit(); // [fork]
  stopAutomationCategories(); // [fork]

  _unsubStatus?.();
  _unsubStatus = null;

  _stopDemoTicker?.();
  _stopDemoTicker = null;
  stopDemoControl(); // [fork]

  _conn?.close();
  _conn = null;
}

/**
 * Wire up a live HAConnection: subscribe to entities, status, fetch registries.
 * Extracted so the oauth and token paths share the same setup.
 */
async function wireConnection(
  conn: HAConnection,
  set: (partial: Partial<ConnectionState>) => void
): Promise<void> {
  _conn = conn;

  _unsubEntities = conn.subscribeEntities((entities) => {
    scheduleEntitiesUpdate(entities);
  });
  askEnergyStart(() => conn.fetchEnergyPrefs()); // [fork] the overview's energy card has its place from the start
  startTemperatureUnit(conn); // [fork] HA's unit for the climate cards (ha/temperatureUnit.ts)

  _unsubStatus = conn.onStatus((status) => {
    if (status === 'connected') {
      set({ status: 'connected' });
    } else if (status === 'reconnecting') {
      set({ status: 'reconnecting' });
    } else {
      set({ status: 'disconnected' });
    }
  });

  const registries = await conn.fetchRegistries();
  useEntityStore.getState().setRegistries(registries);
  startAutomationCategories(conn); // [fork] automation groups = HA categories (ha/automationCategories.ts)

  // Fetch the signed-in user — non-fatal; leave null on failure
  let user: HAUser | null = null; // [fork]
  try {
    const currentUser = await conn.fetchCurrentUser();
    user = currentUser; // [fork]
    set({ currentUser });
  } catch (err) {
    console.warn('[HAPulse] fetchCurrentUser failed — user identity unavailable:', err);
  }

  // [fork] Global admin management FIRST: the user sync below must start in the right mode
  // (see ha/globalSettings.ts). Same guards as the settings sync (no demo / hosted adapter).
  if (isDefaultPersistenceAdapter() && !useConnectionStore.getState().demo) {
    await startGlobalSettings(conn, user, () => {
      stopHASettingsSync();
      startHASettingsSync();
    });
  }

  // Open-source only (no-ops under a hosted persistence adapter or in demo
  // mode): adopt/seed settings from HA and keep them in sync across devices.
  // Runs on every path that reaches a live connection — fresh connect, OAuth
  // callback, and boot-time session resume — since they all funnel through
  // this shared setup helper.
  startHASettingsSync();
}

// ---------------------------------------------------------------------------
// Store
// ---------------------------------------------------------------------------

export const useConnectionStore = create<ConnectionState & ConnectionActions>()(
  (set, _get) => ({
    url: '',
    token: '',
    demo: false,
    mode: null,
    status: 'idle',
    error: undefined,
    currentUser: null,
    booted: false,

    // ---- LLAT (token) connect ----
    async connect(url: string, token: string) {
      clearBootRetry(); // [fork] a (manual or retried) connect replaces a pending boot retry
      teardown();
      set({ status: 'connecting', error: undefined, demo: false, mode: null });

      try {
        const conn = await connectToHA({ url, token });

        await wireConnection(conn, set);

        set({ url, token, mode: 'token', status: 'connected', error: undefined });
        persistConnection({ url, token, mode: 'token' });
      } catch (err) {
        teardown();
        let errorMsg = 'Connection failed';
        if (err instanceof HAAuthError) {
          errorMsg = 'Token rejected — create a long-lived access token in your HA profile → security';
        } else if (err instanceof HAConnectionError) {
          errorMsg = err.message;
        } else if (err instanceof Error) {
          errorMsg = err.message;
        }
        set({ status: 'error', error: errorMsg, mode: null });
        throw err;
      }
    },

    // ---- OAuth: initiate redirect to HA login page ----
    async signInWithHomeAssistant(url: string) {
      clearBootRetry(); // [fork]
      const normalised = url.replace(/\/+$/, '');
      teardown();
      // Clear stale tokens first: getAuth resolves WITHOUT redirecting when
      // loadTokens returns saved tokens, which startHASignIn treats as an error.
      clearHATokens();
      // Persist mode + url BEFORE the redirect so the callback leg can read them.
      persistConnection({ url: normalised, mode: 'oauth' });

      // clientId must be `location.origin + "/"` per HA spec.
      const clientId = `${window.location.origin}/`;
      // Basename-aware: `/onboarding` (OSS) or `/app/onboarding` (hosted).
      const redirectUrl = onboardingRedirectUrl();

      set({ status: 'connecting', error: undefined });

      // [fork] Back from Home Assistant's page: the browser may bring this page back as it was left, still connecting,
      // while nothing connects any more. What was stored for the callback stays, "forward" can still finish the sign-in.
      const returned = (e: PageTransitionEvent) => {
        if (!e.persisted) return;
        window.removeEventListener('pageshow', returned);
        set({ status: 'idle' });
      };
      window.addEventListener('pageshow', returned);

      try {
        // startHASignIn triggers window.location.assign → page navigates away.
        // This call never resolves; it either throws (bad URL) or the page unloads.
        await startHASignIn({
          hassUrl: normalised,
          clientId,
          redirectUrl,
          saveTokens: saveHATokens,
          loadTokens: loadHATokens,
        });
      } catch (err) {
        // Only reaches here if getAuth throws before redirecting (bad URL etc.)
        window.removeEventListener('pageshow', returned); // [fork]
        clearPersistedConnection();
        let errorMsg = 'Could not start sign-in';
        if (err instanceof HAAuthError) {
          errorMsg = 'Sign-in failed: invalid response from Home Assistant.';
        } else if (err instanceof HAConnectionError) {
          errorMsg = err.message;
        } else if (err instanceof Error) {
          errorMsg = err.message;
        }
        set({ status: 'error', error: errorMsg });
        throw err;
      }
    },

    // ---- Demo mode ----
    startDemo(persist = true) {
      clearBootRetry(); // [fork]
      teardown();
      // [fork] + the door controller "Garden Gate" (door/doorDemo.ts; not in core's demo, the app's check cases use it)
      useEntityStore.getState().setRegistries(withDoorDemoRegistries(DEMO_REGISTRIES));
      useEntityStore.getState().setEntities(withDemoWeather(withDoorDemoEntities({ ...DEMO_ENTITIES, 'zone.home': DEMO_ZONE })));
      // [fork] lab checks: setUrl = the energy page's setup link, setAdmin = the settings as a non-admin sees them
      startDemoControl({
        setUrl: (url) => set({ url }),
        setAdmin: (on) => set((s) => (s.currentUser ? { currentUser: { ...s.currentUser, is_admin: on } } : s)),
        setTwoFactor: (twoFactor) => set((s) => (s.currentUser ? { currentUser: { ...s.currentUser, twoFactor } } : s)),
      });
      startDemoTemperatureUnit(); // [fork]
      setEnergyStart(demoEnergyPrefs(DEMO_ENERGY_PREFS)); // [fork]

      _stopDemoTicker = createDemoTicker(
        (entities) => {
          useEntityStore.getState().setEntities(entities);
        },
        () => useEntityStore.getState().entities
      );

      // Demo user maps to person.alice (user_id: 'user_alice') in DEMO_ENTITIES
      const demoUser: HAUser = {
        id: 'user_alice',
        name: 'Alice',
        is_owner: true,
        is_admin: true,
      };

      set({ demo: true, mode: 'demo', status: 'connected', error: undefined, url: '', token: '', currentUser: demoUser });
      if (persist) persistConnection({ demo: true, mode: 'demo' });
    },

    // ---- Disconnect ----
    disconnect() {
      clearBootRetry(); _bootRetryN = 0; // [fork]
      const mode = _get().mode;

      // Best-effort: revoke OAuth refresh token before disconnecting
      if (mode === 'oauth' && _conn) {
        _conn.revokeAuth().catch(() => {/* ignore */});
      }

      teardown();
      clearPersistedConnection();
      clearHATokens();
      useEntityStore.getState().reset();
      resetEnergyStart(); // [fork]
      set({ url: '', token: '', demo: false, mode: null, status: 'idle', error: undefined, currentUser: null });
    },

    // ---- Init on app start ----
    async init() {
      // `booted` is flipped true once this initial attempt settles (any path),
      // so the boot gate can release. Wrapped in try/finally so every early
      // return below still marks boot complete.
      try {
        const persisted = loadPersistedConnection();
        if (!persisted) return;

        // Backward-compat: existing `{url, token}` blobs without mode → token mode
        // `{demo: true}` blobs → demo mode
        const mode: ConnectionMode | null =
          persisted.mode ??
          (persisted.demo ? 'demo' : persisted.url && persisted.token ? 'token' : null);

        if (mode === 'demo') {
          useConnectionStore.getState().startDemo();
          return;
        }

        if (mode === 'token' && persisted.url && persisted.token) {
          const url = persisted.url, token = persisted.token;
          const attempt = async (): Promise<void> => {
            try {
              await useConnectionStore.getState().connect(url, token);
              _bootRetryN = 0; // [fork]
            } catch (err) {
              // A rejected token → the route guard sends the user to /onboarding (unchanged).
              // [fork] Unreachable HA → stay in the app with the "can't reach" banner and try again with back-off.
              if (err instanceof HAAuthError) return;
              if (useConnectionStore.getState().status === 'connected') return;
              set({ status: 'disconnected', mode: 'token', url, token, error: err instanceof Error ? err.message : 'cannot reach home assistant' });
              scheduleBootRetry(() => { void attempt(); });
            }
          };
          await attempt();
          return;
        }

        // OAuth: resume on callback leg (?auth_callback=1) OR boot leg (stored tokens)
        if (mode === 'oauth') {
          const clientId = `${window.location.origin}/`;
          const redirectUrl = onboardingRedirectUrl();

          set({ status: 'connecting', error: undefined, url: persisted.url ?? '' });

          // [fork] a callback whose state names ANOTHER Home Assistant than the one this sign-in was started for is
          // dropped (login CSRF): strip it from the URL and resume the existing session instead.
          if (!oauthCallbackMatches(window.location.search, persisted.url)) {
            console.warn('[HAPulse] ignoring an OAuth callback for a different Home Assistant instance');
            window.history.replaceState(null, '', window.location.pathname + window.location.hash);
          }

          const resume = async (): Promise<void> => { // [fork] re-run by the boot retry
          try {
            const conn = await resumeHASession({
              clientId,
              redirectUrl,
              saveTokens: saveHATokens,
              loadTokens: loadHATokens,
            });

            if (conn === null) {
              // No stored tokens and no callback — need fresh sign-in
              clearPersistedConnection();
              set({ status: 'idle', error: undefined });
              return;
            }

            await wireConnection(conn, set);
            _bootRetryN = 0; // [fork]

            set({
              url: persisted.url ?? '',
              mode: 'oauth',
              status: 'connected',
              error: undefined,
            });

            // Strip auth_callback query params from URL without triggering a navigation
            if (window.location.search.includes('auth_callback')) {
              const clean = window.location.pathname + window.location.hash;
              window.history.replaceState(null, '', clean);
            }
          } catch (err) {
            teardown();

            // Only an auth failure means the stored tokens are actually
            // unusable. Clearing them for a mere connection failure — HA
            // restarting, a network blip, a reverse-proxy hiccup during page
            // load — permanently destroys a perfectly valid session and forces
            // a full re-authentication. core draws this distinction for us:
            // resumeHASession throws HAAuthError for bad tokens and
            // HAConnectionError when it simply could not reach HA.
            if (err instanceof HAAuthError) {
              clearHATokens();
              set({ status: 'error', error: err.message, mode: null });
            } else {
              // Keep the tokens and stay in oauth mode: the session survives,
              // the layout shows its "can't reach Home Assistant" banner, and
              // a reload (or HA coming back) resumes without signing in again.
              set({
                status: 'disconnected',
                error: err instanceof Error ? err.message : 'cannot reach home assistant',
                mode: 'oauth',
                url: persisted.url ?? '',
              });
              scheduleBootRetry(() => { void resume(); }); // [fork] …and HA coming back now really resumes
            }
            // Don't rethrow — init failure is handled by the route guard
          }
          };
          await resume();
        }
      } finally {
        set({ booted: true });
      }
    },
  })
);

/**
 * Returns the current live HAConnection, or null if not connected.
 * Used by the service facade.
 */
export function getLiveConnection(): HAConnection | null {
  return _conn;
}

/**
 * True when boot-time init() will attempt to resume a session — i.e. there is a
 * persisted connection (demo, token, or oauth) or we're on the OAuth callback
 * leg. The boot gate uses this to decide whether to show the loading animation
 * (vs. going straight to onboarding for a brand-new user with no credentials).
 */
export function hasResumableConnection(): boolean {
  if (typeof window !== 'undefined' && window.location.search.includes('auth_callback')) {
    return true;
  }
  const persisted = loadPersistedConnection();
  if (!persisted) return false;
  return (
    persisted.demo === true ||
    persisted.mode === 'oauth' ||
    persisted.mode === 'token' ||
    (!!persisted.url && !!persisted.token)
  );
}
