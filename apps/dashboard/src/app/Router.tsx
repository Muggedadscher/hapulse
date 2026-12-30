/**
 * Application router — react-router v7 library mode (BrowserRouter).
 */

import React, { lazy, Suspense, useEffect } from 'react';
import { BrowserRouter, Routes, Route, useLocation, useNavigationType } from 'react-router'; // [fork] useNavigationType
import { Guard } from './Guard';
import { AppLayout } from './AppLayout';
import { useT } from '../i18n/useT';
import { useConnectionStore } from '../stores/connectionStore'; // [fork]
import { useEntityStore } from '../stores/entityStore'; // [fork]
import { PageErrorBoundary } from './PageErrorBoundary'; // [fork]
import { keptScrollY } from './glas/glasNavigate'; // [fork]

// Eager import for onboarding — always shown first
import { Onboarding } from '../pages/Onboarding';

// Lazy-load page stubs (each is a trivial component)
const Home        = lazy(() => import('../pages/Home').then((m) => ({ default: m.Home })));
const Room        = lazy(() => import('../pages/Room').then((m) => ({ default: m.Room })));
const Music       = lazy(() => import('../pages/Music').then((m) => ({ default: m.Music })));
const Security    = lazy(() => import('../pages/Security').then((m) => ({ default: m.Security })));
const Settings    = lazy(() => import('../pages/Settings').then((m) => ({ default: m.Settings })));
const Automations = lazy(() => import('../pages/Automations').then((m) => ({ default: m.Automations })));
const Scenes      = lazy(() => import('../pages/Scenes').then((m) => ({ default: m.Scenes })));
const System      = lazy(() => import('../pages/System').then((m) => ({ default: m.System })));
const Energy      = lazy(() => import('../pages/Energy').then((m) => ({ default: m.Energy })));
const Devices     = lazy(() => import('../pages/Devices').then((m) => ({ default: m.Devices })));
const Nvr         = lazy(() => import('../pages/Nvr').then((m) => ({ default: m.Nvr }))); // [fork]
const Door        = lazy(() => import('../pages/Door').then((m) => ({ default: m.Door }))); // [fork]
const Pool        = lazy(() => import('../pages/Pool').then((m) => ({ default: m.Pool }))); // [fork]
const Assistant   = lazy(() => import('../pages/Assistant').then((m) => ({ default: m.Assistant }))); // [fork]

/**
 * Resets scroll to the top on every route change. The app scrolls on the
 * window (the shell is min-height:100vh with no inner overflow container), so a
 * plain window.scrollTo is the correct reset.
 */
function ScrollToTop() {
  const { pathname, state } = useLocation(); // [fork] state
  // [fork] Glas: back from a camera page returns to where the page was (app/glas/glasNavigate.ts, `glasScrollY`); the
  // [fork] browser's back/forward and a reload (POP) do not take that place again, they go on as before
  const kept = keptScrollY(state, useNavigationType()); // [fork]
  useEffect(() => {
    // Set scrollTop directly rather than window.scrollTo(): the app sets
    // `scroll-behavior: smooth` globally, which would otherwise animate the
    // reset on every navigation instead of jumping instantly to the top.
    const el = document.scrollingElement ?? document.documentElement;
    // [fork] a kept position at once: setting scrollTop follows the smooth scroll-behavior (Chromium)
    if (kept != null) window.scrollTo({ top: kept, left: 0, behavior: 'instant' }); // [fork]
    else el.scrollTop = 0; // [fork] else
    // eslint-disable-next-line react-hooks/exhaustive-deps -- [fork] only on a route change, with that route's state
  }, [pathname]);
  return null;
}

/** [fork] The app starts on the overview with the real frame around it; whoever goes to another page before the home has
 *  answered, or opens one before its devices are here, waits there instead of reading that there are none. */
function StartGate({ children }: { children: React.ReactNode }) {
  const { pathname } = useLocation();
  const link = useConnectionStore((s) => (s.demo ? 'demo' : s.status === 'connected' ? 'on' : s.booted ? 'off' : 'starting'));
  const empty = useEntityStore((s) => s.registries === null || Object.keys(s.entities).length === 0);
  const waiting = link === 'starting' || (link === 'on' && empty);
  return waiting && pathname !== '/' ? <PageFallback /> : children;
}

function PageFallback() {
  const t = useT();
  return (
    <div
      style={{
        display: 'flex',
        alignItems: 'center',
        justifyContent: 'center',
        height: '40vh',
        color: 'var(--text-faint)',
        fontSize: '0.875rem',
      }}
    >
      {t('app.loading')}
    </div>
  );
}

export function AppRouter({ basename }: { basename?: string | undefined }) {
  return (
    <BrowserRouter {...(basename !== undefined ? { basename } : {})}>
      <ScrollToTop />
      <Routes>
        <Route path="/onboarding" element={<Onboarding />} />

        {/* All other routes are guarded and use AppLayout */}
        <Route
          path="/*"
          element={
            <Guard>
              <AppLayout>
                <PageErrorBoundary>
                <StartGate>{/* [fork] */}
                <Suspense fallback={<PageFallback />}>
                  <Routes>
                    <Route path="/" element={<Home />} />
                    <Route path="/room/:areaId" element={<Room />} />
                    <Route path="/music/*" element={<Music />} /> {/* [fork] /*: all of one kind */}
                    <Route path="/security" element={<Security />} />
                    <Route path="/security/door" element={<Door />} /> {/* [fork] the front door, a page below Security */}
                    <Route path="/nvr/*" element={<Nvr />} /> {/* [fork] overview + /nvr/:cameraId */}
                    <Route path="/pool" element={<Pool />} /> {/* [fork] */}
                    <Route path="/assistant" element={<Assistant />} /> {/* [fork] Haus-Assistent */}
                    <Route path="/settings/*" element={<Settings />} /> {/* [fork] a page of its own per row */}
                    <Route path="/devices/*" element={<Devices />} />
                    <Route path="/automations/*" element={<Automations />} /> {/* [fork] /*: the day's runs */}
                    <Route path="/energy" element={<Energy />} />
                    <Route path="/scenes" element={<Scenes />} />
                    <Route path="/system/*" element={<System />} /> {/* [fork] /*: its pages (components/system/systemNav.ts) */}
                  </Routes>
                </Suspense>
                </StartGate>
                </PageErrorBoundary>
              </AppLayout>
            </Guard>
          }
        />
      </Routes>
    </BrowserRouter>
  );
}
