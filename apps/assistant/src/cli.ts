// Command-line test of stage 1: `node dist/cli.js [--user Name] [--resume <session>] "Frage"`.
// Reads the configuration from the environment (see README), prints the answer as it streams and the cost at the end.

import { query } from '@anthropic-ai/claude-agent-sdk';
import { parseArgs } from 'node:util';
import { Assistant } from './agent.js';
import { loadConfig } from './config.js';

async function main(): Promise<number> {
  const { values, positionals } = parseArgs({
    options: { user: { type: 'string', default: 'Test' }, resume: { type: 'string' } },
    allowPositionals: true,
  });
  const question = positionals.join(' ').trim();
  if (!question) {
    process.stderr.write('Aufruf: node dist/cli.js [--user Name] [--resume <session>] "Frage"\n');
    return 2;
  }
  const cfg = loadConfig();
  const assistant = new Assistant(cfg, query);
  const ac = new AbortController();
  process.once('SIGINT', () => ac.abort());
  for await (const ev of assistant.ask({ question, user: values.user!, resume: values.resume, signal: ac.signal })) {
    switch (ev.type) {
      case 'text':
        process.stdout.write(ev.text);
        break;
      case 'tool':
        process.stderr.write(`\n[Werkzeug: ${ev.name}]\n`);
        break;
      case 'denied':
        process.stderr.write(`\n[abgelehnt: ${ev.name}]\n`);
        break;
      case 'warning':
        process.stderr.write(`\n[Warnung: ${ev.message}]\n`);
        break;
      case 'done':
        process.stdout.write('\n');
        process.stderr.write(
          `\n[${ev.ok ? 'fertig' : `Fehler: ${ev.error}`}; ${ev.turns} Runden; ${ev.costUsd.toFixed(4)} $; Sitzung ${ev.sessionId}]\n`,
        );
        return ev.ok ? 0 : 1;
    }
  }
  return 1;
}

main().then(
  (code) => process.exit(code),
  (e) => {
    process.stderr.write(`${(e as Error)?.message ?? e}\n`);
    process.exit(1);
  },
);
