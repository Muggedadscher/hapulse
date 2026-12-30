// The notification service: `node dist/serve.js`, started by systemd (deploy/hapulse-push.service).

import { createServer } from 'node:http';
import { HAAuthError, connectToHA, type HAConnection } from '@hapulse/core';
import { cachedValidator, fetchCurrentUser } from '../../assistant/src/haAuth.js';
import { Apns } from './apns.js';
import { LivePost } from './livepost.js';
import { loadConfig, type Config } from './config.js';
import { HouseWatch } from './house.js';
import { Pictures } from './pictures.js';
import { Post } from './post.js';
import { createPushServer } from './server.js';
import { Store } from './store.js';

/** Settings are wrong: starting again does not help, and every try with a refused token counts as a failed login in
 *  Home Assistant (up to a ban). systemd does not restart on this code (RestartPreventExitStatus). */
const EXIT_CONFIG = 78;

const log = (line: string) => process.stdout.write(`${line}\n`);
const giveUp = (why: string): never => {
  process.stderr.write(`${why}\n`);
  process.exit(EXIT_CONFIG);
};

async function connectHome(cfg: Config): Promise<HAConnection> {
  for (let wait = 2_000; ; wait = Math.min(wait * 2, 60_000)) {
    try {
      return await connectToHA({ url: cfg.haUrl, token: cfg.haToken });
    } catch (e) {
      if (e instanceof HAAuthError) giveUp('Home Assistant nimmt HA_TOKEN nicht an');
      log(`Home Assistant not reachable, next try in ${wait / 1000} s`);
      await new Promise((r) => setTimeout(r, wait));
    }
  }
}

async function main(): Promise<void> {
  let cfg: Config;
  let apns: Apns;
  try {
    cfg = loadConfig();
    // "today" and "18:00" are the house's, whatever the container is set to
    process.env.TZ = cfg.timeZone;
    apns = new Apns(cfg.keys, cfg.topic);
  } catch (e) {
    return giveUp((e as Error).message);
  }
  const store = new Store(cfg.dataDir, log);
  const live = new LivePost({ store, apns, timeZone: cfg.timeZone, log });
  const watch: HouseWatch = new HouseWatch({
    store,
    sentinel: cfg.sentinel,
    log,
    send: (notes) => void post.send(notes),
    live: () => void live.sync(),
  });
  const pictures = new Pictures((what) => watch.loadPicture(what), Date.now, log);
  const post = new Post({ store, apns, pictures, timeZone: cfg.timeZone, log });
  const server = createServer(
    createPushServer({
      allowedPeers: cfg.allowedPeers,
      messageTo: cfg.messageTo,
      validate: cachedValidator((token) => fetchCurrentUser(cfg.haUrl, token)),
      store,
      post,
      live,
      pictures,
      apns,
      watch,
      log,
    }),
  );
  server.requestTimeout = 30_000;
  server.listen(cfg.port, cfg.listenHost, () => {
    const keys = Object.keys(cfg.keys);
    log(`listening on ${cfg.listenHost}:${cfg.port}, peers ${cfg.allowedPeers.join(',')}, Apple key ${keys.join(' + ') || 'missing (nothing is sent)'}, messages ${cfg.messageTo ? 'on' : 'off'}`);
  });

  const stop = () => {
    log('stopping');
    server.close();
    watch.stop();
    apns.close();
    void store.save().finally(() => process.exit(0));
  };
  process.on('SIGTERM', stop);
  process.on('SIGINT', stop);

  const ha = await connectHome(cfg);
  ha.onStatus((s) => {
    // the library gives up only when Home Assistant refuses the token
    if (s === 'disconnected') giveUp('Home Assistant nimmt HA_TOKEN nicht mehr an');
  });
  await watch.start(ha);
}

// Nothing should get here. If it does, start again (systemd), but say what it was: Home Assistant's refusals are plain
// objects, of which Node's own message only says "#<Object>".
process.on('unhandledRejection', (e: unknown) => {
  const { code, message } = (e ?? {}) as { code?: unknown; message?: unknown };
  process.stderr.write(`unhandled rejection: ${(e as Error)?.stack ?? `${String(code ?? e)} ${String(message ?? '')}`}\n`);
  process.exit(1);
});

main().catch((e: unknown) => {
  process.stderr.write(`${(e as Error)?.stack ?? e}\n`);
  process.exit(1);
});
