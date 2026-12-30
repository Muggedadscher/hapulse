// The chat service (stages 2 and 3): `node dist/serve.js`, started by systemd (deploy/hapulse-assistant.service). With
// HA_MCP_WRITE_URL set, the model may propose changes and the service runs approved ones (proposals.ts).
// SIGTERM finishes cleanly (running questions are aborted and logged), SIGHUP reads the house notes again.

import { query } from '@anthropic-ai/claude-agent-sdk';
import { createServer } from 'node:http';
import { Assistant } from './agent.js';
import { loadConfig } from './config.js';
import { cachedValidator, fetchCurrentUser } from './haAuth.js';
import { mcpHaTools } from './haTools.js';
import { pushMessenger } from './message.js';
import { ChangeDesk } from './proposals.js';
import { createChatServer } from './server.js';

const log = (line: string) => process.stdout.write(`${line}\n`);

function main(): void {
  const cfg = loadConfig();
  const desk = cfg.haMcpWriteUrl
    ? new ChangeDesk(mcpHaTools(cfg.haMcpWriteUrl, cfg.haMcpToken), cfg.dataDir, cfg.timeZone, Date.now, log, cfg.pushUrl ? pushMessenger(cfg.pushUrl) : null)
    : null;
  const assistant = new Assistant(cfg, query, () => new Date(), desk);
  const chat = createChatServer({
    cfg,
    assistant,
    desk,
    validate: cachedValidator((token) => fetchCurrentUser(cfg.haUrl, token)),
    log,
  });
  const server = createServer((req, res) => chat.handle(req, res));
  // a question may take minutes; the stream keeps the socket busy, idle keep-alive sockets close after 65 s
  server.keepAliveTimeout = 65_000;
  server.requestTimeout = 30_000;
  server.listen(cfg.port, cfg.listenHost, () => {
    log(
      `listening on ${cfg.listenHost}:${cfg.port}, model ${cfg.model}, peers ${cfg.allowedPeers.join(',')}, ` +
        `changes ${desk ? 'with approval' : 'off (read only)'}, messages ${desk?.messenger ? 'on' : 'off'}`,
    );
  });

  let stopping = false;
  const stop = () => {
    if (stopping) return;
    stopping = true;
    log(`stopping, ${chat.running()} question(s) running`);
    server.close();
    chat.abortAll();
    const wait = setInterval(() => {
      if (chat.running() === 0) {
        clearInterval(wait);
        server.closeAllConnections();
        process.exit(0);
      }
    }, 100);
    setTimeout(() => process.exit(0), 10_000).unref();
  };
  process.on('SIGTERM', stop);
  process.on('SIGINT', stop);
  process.on('SIGHUP', () => {
    assistant.reloadNotes();
    log('house notes will be read again');
  });
}

try {
  main();
} catch (e) {
  process.stderr.write(`${(e as Error)?.message ?? e}\n`);
  process.exit(1);
}
