// HTTP interface of the chat for HAPulse (stage 2). nginx in the HAPulse container forwards `/assistant/` here; only
// its address may connect. Every request carries the Home Assistant access token of the person who is signed in to
// HAPulse (`Authorization: Bearer …`); Home Assistant itself says who that is.
//
//   GET  /assistant/api/status  → { user, model, budget }
//   POST /assistant/api/ask     { question, sessionId? } → text/event-stream with the events of `AgentEvent`

import type { IncomingMessage, ServerResponse } from 'node:http';
import type { AgentEvent, AskInput } from './agent.js';
import type { Config } from './config.js';
import type { HaUser, ValidateToken } from './haAuth.js';

export interface AssistantLike {
  ask(input: AskInput): AsyncGenerator<AgentEvent>;
  sessionOwner(sessionId: string): Promise<string | null>;
  budget(): Promise<{ spentUsd: number; dailyUsd: number }>;
}

export interface ServerDeps {
  cfg: Pick<Config, 'model' | 'allowedPeers' | 'maxQuestionChars'>;
  assistant: AssistantLike;
  validate: ValidateToken;
  /** One line for the journal. Never gets a token or a question. */
  log?: (line: string) => void;
  /** Interval of the SSE heartbeat in ms (tests make it short). */
  heartbeatMs?: number;
}

export const API_PREFIX = '/assistant/api/';
/** Largest request body in bytes. */
export const MAX_BODY = 16 * 1024;
/** Questions that may run at the same time, over all users. */
export const MAX_RUNNING = 4;
/** Session ids of the SDK are UUIDs. */
const SESSION_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/** Socket address without the IPv4-mapped IPv6 prefix. */
export function peerAddress(remote: string | undefined): string {
  if (!remote) return '';
  return remote.startsWith('::ffff:') ? remote.slice(7) : remote;
}

function sendJson(res: ServerResponse, status: number, body: unknown): void {
  const data = JSON.stringify(body);
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Content-Length': Buffer.byteLength(data),
    'Cache-Control': 'no-store',
  });
  res.end(data);
}

function fail(res: ServerResponse, status: number, error: string): void {
  sendJson(res, status, { error });
}

class HttpError extends Error {
  constructor(
    readonly status: number,
    message: string,
  ) {
    super(message);
  }
}

function readBody(req: IncomingMessage, max: number): Promise<string> {
  return new Promise((resolve, reject) => {
    const declared = Number(req.headers['content-length']);
    if (Number.isFinite(declared) && declared > max) {
      reject(new HttpError(413, 'Die Anfrage ist zu groß.'));
      return;
    }
    const chunks: Buffer[] = [];
    let size = 0;
    req.on('data', (c: Buffer) => {
      size += c.length;
      if (size > max) {
        reject(new HttpError(413, 'Die Anfrage ist zu groß.'));
        req.destroy();
        return;
      }
      chunks.push(c);
    });
    req.on('end', () => resolve(Buffer.concat(chunks).toString('utf8')));
    req.on('error', reject);
  });
}

function bearer(req: IncomingMessage): string | null {
  const h = req.headers.authorization;
  if (!h) return null;
  const m = /^Bearer\s+(\S+)\s*$/i.exec(h);
  return m ? m[1] : null;
}

/** What the browser gets from an event. Warnings are for the operator only and go to the journal. */
function publicEvent(ev: AgentEvent): Record<string, unknown> | null {
  switch (ev.type) {
    case 'text':
      return { text: ev.text };
    case 'tool':
    case 'denied':
      return { name: ev.name };
    case 'warning':
      return null;
    case 'done':
      return {
        ok: ev.ok,
        subtype: ev.subtype,
        answer: ev.answer,
        costUsd: ev.costUsd,
        turns: ev.turns,
        sessionId: ev.sessionId,
        ...(ev.error ? { error: ev.error } : {}),
      };
  }
}

export interface ChatServer {
  handle(req: IncomingMessage, res: ServerResponse): void;
  /** Aborts all running questions (on shutdown). */
  abortAll(): void;
  running(): number;
}

export function createChatServer(deps: ServerDeps): ChatServer {
  const log = deps.log ?? (() => {});
  const heartbeatMs = deps.heartbeatMs ?? 15_000;
  const peers = new Set(deps.cfg.allowedPeers);
  /** User ids with a running question, and their abort handles. */
  const busy = new Map<string, AbortController>();

  async function authenticate(req: IncomingMessage): Promise<HaUser> {
    const token = bearer(req);
    if (!token) throw new HttpError(401, 'Nicht angemeldet.');
    let user: HaUser | null;
    try {
      user = await deps.validate(token);
    } catch (e) {
      log(`login check failed: ${(e as Error)?.message ?? e}`);
      throw new HttpError(503, 'Home Assistant ist gerade nicht erreichbar.');
    }
    if (!user) throw new HttpError(401, 'Die Anmeldung ist abgelaufen. Bitte die Seite neu laden.');
    return user;
  }

  async function status(req: IncomingMessage, res: ServerResponse): Promise<void> {
    const user = await authenticate(req);
    const budget = await deps.assistant.budget();
    sendJson(res, 200, {
      user: { name: user.name, isAdmin: user.isAdmin },
      model: deps.cfg.model,
      budget: { spentUsd: round(budget.spentUsd), dailyUsd: budget.dailyUsd },
      busy: busy.has(user.id),
    });
  }

  async function ask(req: IncomingMessage, res: ServerResponse): Promise<void> {
    const type = String(req.headers['content-type'] ?? '');
    if (!/^application\/json\b/i.test(type)) throw new HttpError(415, 'Erwartet wird JSON.');
    const user = await authenticate(req);
    let body: { question?: unknown; sessionId?: unknown };
    try {
      body = JSON.parse(await readBody(req, MAX_BODY));
    } catch (e) {
      if (e instanceof HttpError) throw e;
      throw new HttpError(400, 'Die Anfrage ist kein gültiges JSON.');
    }
    if (!body || typeof body !== 'object') throw new HttpError(400, 'Die Anfrage ist kein gültiges JSON.');
    const question = typeof body.question === 'string' ? body.question.trim() : '';
    if (!question) throw new HttpError(400, 'Die Frage fehlt.');
    if (question.length > deps.cfg.maxQuestionChars) {
      throw new HttpError(400, `Die Frage ist zu lang (höchstens ${deps.cfg.maxQuestionChars} Zeichen).`);
    }
    let resume: string | undefined;
    if (body.sessionId !== undefined && body.sessionId !== null && body.sessionId !== '') {
      if (typeof body.sessionId !== 'string' || !SESSION_RE.test(body.sessionId)) throw new HttpError(400, 'Ungültiges Gespräch.');
      const owner = await deps.assistant.sessionOwner(body.sessionId);
      if (owner === null) throw new HttpError(404, 'Dieses Gespräch ist abgelaufen. Bitte ein neues beginnen.');
      if (owner !== user.id) throw new HttpError(403, 'Dieses Gespräch gehört jemand anderem.');
      resume = body.sessionId;
    }
    if (busy.has(user.id)) throw new HttpError(429, 'Es läuft schon eine Frage. Bitte warten, bis sie beantwortet ist.');
    if (busy.size >= MAX_RUNNING) throw new HttpError(429, 'Gerade fragen zu viele gleichzeitig. Bitte gleich nochmal.');

    const abort = new AbortController();
    busy.set(user.id, abort);
    const onClose = () => {
      if (!res.writableEnded) abort.abort();
    };
    res.on('close', onClose);
    res.writeHead(200, {
      'Content-Type': 'text/event-stream; charset=utf-8',
      'Cache-Control': 'no-store',
      'X-Accel-Buffering': 'no',
      Connection: 'keep-alive',
    });
    res.flushHeaders();
    const write = (event: string, data: unknown) => {
      if (!res.writableEnded && !res.destroyed) res.write(`event: ${event}\ndata: ${JSON.stringify(data)}\n\n`);
    };
    const heartbeat = setInterval(() => {
      if (!res.writableEnded && !res.destroyed) res.write(': ping\n\n');
    }, heartbeatMs);
    const t0 = Date.now();
    log(`ask user=${user.id} resume=${resume ? 'yes' : 'no'}`);
    try {
      for await (const ev of deps.assistant.ask({ question, user: user.name, userId: user.id, resume, signal: abort.signal })) {
        if (ev.type === 'warning') log(`warning: ${ev.message}`);
        if (ev.type === 'done') {
          log(
            `done user=${user.id} ok=${ev.ok} subtype=${ev.subtype} turns=${ev.turns} cost=${ev.costUsd.toFixed(4)} ms=${Date.now() - t0}`,
          );
        }
        const data = publicEvent(ev);
        if (data) write(ev.type, data);
      }
    } catch (e) {
      log(`ask failed: ${(e as Error)?.message ?? e}`);
      write('done', { ok: false, subtype: 'exception', answer: '', costUsd: 0, turns: 0, sessionId: resume ?? '', error: 'Interner Fehler.' });
    } finally {
      clearInterval(heartbeat);
      busy.delete(user.id);
      res.off('close', onClose);
      if (!res.writableEnded) res.end();
    }
  }

  function handle(req: IncomingMessage, res: ServerResponse): void {
    const peer = peerAddress(req.socket.remoteAddress);
    if (!peers.has(peer)) {
      log(`refused peer ${peer || '?'}`);
      fail(res, 403, 'Nicht erlaubt.');
      return;
    }
    const path = (req.url ?? '').split('?')[0];
    const route = path.startsWith(API_PREFIX) ? path.slice(API_PREFIX.length) : null;
    let work: Promise<void>;
    if (route === 'status') {
      if (req.method !== 'GET') return fail(res, 405, 'Methode nicht erlaubt.');
      work = status(req, res);
    } else if (route === 'ask') {
      if (req.method !== 'POST') return fail(res, 405, 'Methode nicht erlaubt.');
      work = ask(req, res);
    } else {
      return fail(res, 404, 'Nicht gefunden.');
    }
    work.catch((e) => {
      if (res.headersSent) {
        if (!res.writableEnded) res.end();
        return;
      }
      if (e instanceof HttpError) {
        if (e.status === 413) res.setHeader('Connection', 'close');
        fail(res, e.status, e.message);
      } else {
        log(`request failed: ${(e as Error)?.message ?? e}`);
        fail(res, 500, 'Interner Fehler.');
      }
    });
  }

  return {
    handle,
    abortAll: () => {
      for (const a of busy.values()) a.abort();
    },
    running: () => busy.size,
  };
}

function round(n: number): number {
  return Math.round(n * 10000) / 10000;
}
