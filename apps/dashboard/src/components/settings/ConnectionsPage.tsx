/**
 * [fork] Settings → Verbindungen (admins), as the app's: what HAPulse is connected to, drawn as lines that find their
 * way from HAPulse to the home, the cameras, the music, the assistant and the notifications, and as a
 * list. Only what does not connect by
 * itself has something to set up. Whether everybody in the house uses it stands below. Rules in `connections.ts`.
 */

import { useState } from 'react';
import { Bell, Cctv, ChevronRight, House, Music, Pencil, Server, Sparkles, Users } from 'lucide-react';
import type { LucideIcon } from 'lucide-react';
import { setShareSecrets } from '../../ha/globalSettings';
import { useLocale, useT } from '../../i18n/useT';
import type { TKey } from '../../i18n/useT';
import { resolveNvrConfig } from '../../nvr/config';
import { NvrSetupModal } from '../../nvr/components/NvrSetup';
import { useConnectionStore } from '../../stores/connectionStore';
import { useGlobalSettingsStore } from '../../stores/globalSettingsStore';
import { PushConnection } from '../../push/PushConnection';
import { useSettingsStore } from '../../stores/settingsStore';
import { SettingsSwitch } from '../../doorbell/DoorbellSettings';
import { Card } from '../ui/Card';
import { CONNECTION_TITLES, connectionNote, connectionWay, connectionsHead, missingToken, shownConnections } from './connections';
import type { ConnectionPart, ConnectionStates } from './connections';
import { useConnections } from './connectionsStore';
import { LinksDrawing, useDrawnLines } from './LinksDrawing';
import { MusicServerModal } from './MusicServerModal';
import { SettingsLink } from './SettingsLink';
import { SettingsGroup } from './parts';

const ICONS: Record<ConnectionPart, LucideIcon> = { home: House, cameras: Cctv, music: Music, assistant: Sparkles, push: Bell };

export function ConnectionsPage() {
  const t = useT();
  const states = useConnections();
  const shared = useGlobalSettingsStore((s) => s.meta.shareSecrets);
  const [cameras, setCameras] = useState(false);
  return (
    <>
      <ConnectionsHead states={states} shared={shared} />
      <SettingsGroup>
        {shownConnections(states).map((part) => {
          const state = states[part];
          const Icon = ICONS[part];
          const text = (
            <>
              <span className="g-set-row__icon" aria-hidden="true"><Icon size={22} strokeWidth={1.75} /></span>
              <span className="g-set-row__label">
                {t(CONNECTION_TITLES[part])}
                <span className="g-set-row__sub" data-warn={state.is === 'failed' ? '' : undefined}>{connectionNote(part, state, t)}</span>
              </span>
            </>
          );
          return state.is === 'missing' && part === 'cameras' ? (
            <div key={part} className="g-set-row g-set-row--two" data-connection={part}>
              {text}
              <button
                type="button"
                className="g-set-setup"
                aria-haspopup="dialog"
                aria-label={`${t(CONNECTION_TITLES[part])}, ${t('glas.nvr.setup.start')}`}
                onClick={() => setCameras(true)}
              >
                <span className="g-set-setup__pill">{t('glas.nvr.setup.start')}</span>
              </button>
            </div>
          ) : (
            <SettingsLink key={part} page="connections" sub={part} className="g-set-row g-set-row--two" data-connection={part}>
              {text}
              <ChevronRight className="g-set-row__chevron" size={17} strokeWidth={2} aria-hidden="true" />
            </SettingsLink>
          );
        })}
      </SettingsGroup>
      <ShareGroup />
      <NvrSetupModal open={cameras} onClose={() => setCameras(false)} />
    </>
  );
}

function ConnectionsHead({ states, shared }: { states: ConnectionStates; shared: boolean }) {
  const t = useT();
  const locale = useLocale();
  const shown = shownConnections(states);
  const on = shown.filter((p) => states[p].is === 'on');
  const drawn = useDrawnLines(on);
  // while the lines still find their way, "Verbinde …"
  const connecting = on.find((p) => !drawn.has(p));
  const head = connectionsHead(connecting ? { ...states, [connecting]: { is: 'checking' } } : states, shared, locale, t);
  return (
    <Card className="g-set-head">
      <LinksDrawing
        drawn={drawn}
        nodes={shown.map((p) => ({
          id: p,
          name: t(CONNECTION_TITLES[p]),
          icon: ICONS[p],
          off: states[p].is === 'missing' || states[p].is === 'failed',
          link: states[p].is === 'on' ? 'line' : states[p].is === 'checking' ? 'none' : 'dotted',
        }))}
      />
      <div role="status">
        <p key={head.title} className="g-set-head__title">{head.title}</p>
        <p key={head.note} className="g-set-head__note">{head.note || '\u00a0'}</p>
      </div>
    </Card>
  );
}

/** "Für alle im Haus": only under the shared settings, else the way there. */
function ShareGroup() {
  const t = useT();
  const { managed, shareSecrets } = useGlobalSettingsStore((s) => s.meta);
  const connected = useConnectionStore((s) => s.status === 'connected' && !s.demo);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<TKey | null>(null);
  if (!managed) return <p className="g-set-foot">{t('connections.onlyYou')}</p>;

  const share = async (on: boolean) => {
    if (busy) return;
    setProblem(null);
    const c = useSettingsStore.getState().customization;
    const missing = on ? missingToken({ ...c, scryptedToken: resolveNvrConfig(c.scryptedUrl, c.scryptedToken)?.token ?? '' }) : null;
    if (missing) {
      setProblem(`connections.shareMissing.${missing}`);
      return;
    }
    setBusy(true);
    try {
      await setShareSecrets(on);
    } catch (err) {
      console.warn('[HAPulse] sharing the connections failed:', err);
      setProblem('globalSettings.admin.failed');
    } finally {
      setBusy(false);
    }
  };

  return (
    <section className="settings-page__section g-set-group">
      <Card className="settings-card">
        <div className="g-set-row">
          <span className="g-set-row__icon" aria-hidden="true"><Users size={22} strokeWidth={1.75} /></span>
          <span className="g-set-row__label">{t('connections.share')}</span>
          <SettingsSwitch checked={shareSecrets} disabled={!connected || busy} onChange={(v) => void share(v)} label={t('connections.share')} />
        </div>
      </Card>
      {problem
        ? <p className="g-set-foot" data-tone="danger" role="alert">{t(problem)}</p>
        : <p className="g-set-foot">{t('connections.shareFoot')}</p>}
    </section>
  );
}

/** One connection. The notifications have lists instead: a device that gets nothing is what one looks for there. */
export function ConnectionDetail({ part }: { part: ConnectionPart }) {
  return part === 'push' ? <PushConnection /> : <ConnectionTafel part={part} />;
}

/** Who answers and which way it goes; an address of one's own is behind a row of its own. */
function ConnectionTafel({ part }: { part: Exclude<ConnectionPart, 'push'> }) {
  const t = useT();
  const state = useConnections()[part];
  const [open, setOpen] = useState(false);
  const url = useConnectionStore((s) => s.url);
  const demo = useConnectionStore((s) => s.demo);
  const Icon = ICONS[part];

  let host = '';
  try {
    host = new URL(url).hostname;
  } catch { /* the demo has none */ }
  const way = connectionWay(part, state, demo ? t('settings.connection.demoHome') : host, t);
  const name =
    part === 'home' ? (state.is === 'on' && state.version ? `Home Assistant ${state.version}` : 'Home Assistant')
      : part === 'cameras' ? 'Sentinel'
        : part === 'music' ? (state.is === 'on' && state.version ? `Music Assistant ${state.version}` : 'Music Assistant')
          : t(CONNECTION_TITLES[part]);
  const word =
    state.is === 'on' ? 'connections.connected' : state.is === 'checking' ? 'connections.checking'
      : state.is === 'missing' ? 'connections.notSetUp' : 'connections.unreachable';
  const foot =
    state.is !== 'on' ? null : part === 'assistant' ? 'connections.assistantFoot' : part === 'music' && !state.own ? 'connections.musicFoot' : null;

  return (
    <>
      <section className="settings-page__section g-set-group">
        <Card className="g-set-state" data-part={part}>
          <span className="g-set-state__icon" aria-hidden="true"><Icon size={26} strokeWidth={1.8} /></span>
          <div className="g-set-state__text">
            <p className="g-set-state__name">{name}</p>
            <p className="g-set-state__word">{t(word)}</p>
            {way && (
              <p className="g-set-state__way">
                <span className="g-set-dot" data-tone="ok" aria-hidden="true" />
                <span>{way}</span>
              </p>
            )}
          </div>
        </Card>
        {foot && <p className="g-set-foot">{t(foot)}</p>}
      </section>
      {(part === 'cameras' || part === 'music') && (
        <SettingsGroup foot={part === 'music' ? t('connections.ownFoot') : undefined}>
          <button type="button" className="g-set-row" aria-haspopup="dialog" onClick={() => setOpen(true)}>
            <span className="g-set-row__icon" aria-hidden="true">
              {part === 'music' ? <Server size={22} strokeWidth={1.75} /> : <Pencil size={22} strokeWidth={1.75} />}
            </span>
            <span className="g-set-row__label">{t(part === 'music' ? 'connections.ownServer' : 'connections.change')}</span>
            <ChevronRight className="g-set-row__chevron" size={17} strokeWidth={2} aria-hidden="true" />
          </button>
        </SettingsGroup>
      )}
      {part === 'cameras' && <NvrSetupModal open={open} onClose={() => setOpen(false)} />}
      {part === 'music' && <MusicServerModal open={open} onClose={() => setOpen(false)} />}
    </>
  );
}
