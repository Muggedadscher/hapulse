import type { Connection, UnsubscribeFunc } from 'home-assistant-js-websocket';

/** Home Assistant lets clients in before all its parts are loaded; the slow ones are there after a few minutes. */
const RETRY_MS = [5_000, 10_000, 20_000, 40_000, 60_000, 60_000, 60_000];

/**
 * [fork] A subscription that survives a restart of Home Assistant.
 *
 * The library subscribes again by itself after a reconnect, but does not expect a refusal: a Home Assistant that is
 * still starting (`unknown_command`, no such weather entity yet) then left an unhandled rejection, which ends a Node
 * process, and the subscription was gone for good. So the library's own way is switched off (`resubscribe: false`) and
 * every connection starts anew here, with a few more tries when it is refused.
 */
export function keepSubscription<T>(
  conn: Connection,
  message: { type: string; [key: string]: unknown },
  cb: (msg: T) => void
): UnsubscribeFunc {
  let stopped = false;
  /** Counts the attempts: whatever an older one still reports is ignored. */
  let run = 0;
  let unsub: (() => Promise<void>) | null = null;
  let timer: ReturnType<typeof setTimeout> | undefined;

  const drop = (u: (() => Promise<void>) | null) => {
    // refused or cut off: Home Assistant does not have the subscription any more, which is all we want
    u?.().catch(() => {});
  };

  const attempt = (tries: number) => {
    const mine = ++run;
    conn
      .subscribeMessage<T>(
        (msg) => {
          if (mine === run && !stopped) cb(msg);
        },
        { ...message },
        { resubscribe: false }
      )
      .then(
        (u) => {
          if (mine === run && !stopped) unsub = u;
          else drop(u);
        },
        (err: unknown) => {
          if (mine !== run || stopped) return;
          if (tries === 0) console.warn(`[HAPulse] ${message.type} failed:`, err);
          const wait = RETRY_MS[tries];
          if (wait !== undefined) timer = setTimeout(() => attempt(tries + 1), wait);
        }
      );
  };

  const onDisconnected = () => {
    clearTimeout(timer);
    run++;
    // its number belongs to the old connection; on the new one it could be somebody else's
    unsub = null;
  };
  const onReady = () => {
    onDisconnected();
    attempt(0);
  };

  conn.addEventListener('disconnected', onDisconnected);
  conn.addEventListener('ready', onReady);
  attempt(0);

  return () => {
    if (stopped) return;
    stopped = true;
    clearTimeout(timer);
    conn.removeEventListener('disconnected', onDisconnected);
    conn.removeEventListener('ready', onReady);
    drop(unsub);
    unsub = null;
  };
}
