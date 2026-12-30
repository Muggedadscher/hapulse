/**
 * [fork] Haus-Assistent: calls the assistant service (apps/assistant) that nginx serves under `/assistant/api/` next to
 * the app. Every call carries the Home Assistant access token of this session; the service asks Home Assistant who
 * that is. Interface: apps/assistant/README.md.
 */

import { getLiveConnection } from '../stores/connectionStore';
import { createSseParser } from './sse';

const BASE = '/assistant/api/';

export interface AssistantStatus {
  user: { name: string; isAdmin: boolean };
  model: string;
  budget: { spentUsd: number; dailyUsd: number };
  /** A question of this person is running. */
  busy: boolean;
  /** The person's last finished question (30 minutes), for an answer whose stream broke off. */
  last?: AssistantDone & { question: string; at: string };
  /** The service may propose changes (stage 3). Missing on an older service. */
  writes?: boolean;
  /** The person's open proposals and those decided in the last 30 minutes. */
  proposals?: AssistantProposal[];
}

export type ProposalStatus = 'pending' | 'running' | 'done' | 'failed' | 'rejected' | 'expired';

/** A change the assistant proposed; the service runs it only after the person approves it. */
export interface AssistantProposal {
  id: string;
  /** Short description written by the service (German). */
  title: string;
  /** `message`: words to the person who looks after the house, in `call.text`. */
  kind: 'service' | 'automation' | 'script' | 'helper' | 'message';
  tool: string;
  /** The call as it would run. */
  call: Record<string, unknown>;
  /** State when the proposal was made. */
  before: unknown;
  status: ProposalStatus;
  expiresAt: string;
  error?: string;
}

export interface AssistantDone {
  ok: boolean;
  subtype: string;
  answer: string;
  costUsd: number;
  turns: number;
  sessionId: string;
  error?: string;
  /** Proposals made during this question. */
  proposals?: AssistantProposal[];
}

export type AssistantEvent =
  | { type: 'text'; text: string }
  | { type: 'tool'; name: string }
  | { type: 'denied'; name: string }
  | { type: 'proposal'; proposal: AssistantProposal }
  | ({ type: 'done' } & AssistantDone);

/** Why a call failed; the page has a text for each. */
export type AssistantProblem =
  | 'unavailable' // no assistant service behind this address (or demo mode)
  | 'signedOut' // the token was not accepted
  | 'haDown' // the service cannot reach Home Assistant
  | 'expired' // the conversation is too old to continue
  | 'forbidden'
  | 'busy' // a question is already running
  | 'tooLong'
  | 'offline' // no network
  | 'interrupted' // the stream ended without an answer
  | 'decided' // the proposal was decided already (409)
  | 'proposalExpired' // the proposal is too old or gone (404, 410)
  | 'server';

export class AssistantError extends Error {
  constructor(
    readonly problem: AssistantProblem,
    message?: string,
  ) {
    super(message ?? problem);
  }
}

async function authHeader(): Promise<string> {
  const conn = getLiveConnection();
  if (!conn) throw new AssistantError('unavailable');
  let auth: Awaited<ReturnType<typeof conn.restAuth>>;
  try {
    auth = await conn.restAuth();
  } catch {
    throw new AssistantError('signedOut');
  }
  if (!auth) throw new AssistantError('unavailable');
  return `Bearer ${auth.accessToken}`;
}

function isJson(res: Response): boolean {
  return /^application\/json\b/i.test(res.headers.get('content-type') ?? '');
}

async function problemOf(res: Response): Promise<AssistantError> {
  // without the service nginx answers with the app's index.html
  if (!isJson(res)) return new AssistantError(res.status >= 500 && res.status !== 501 ? 'server' : 'unavailable');
  let message: string | undefined;
  try {
    message = ((await res.json()) as { error?: string }).error;
  } catch {}
  const problem: AssistantProblem =
    res.status === 401
      ? 'signedOut'
      : res.status === 403
        ? 'forbidden'
        : res.status === 404
          ? 'expired'
          : res.status === 429
            ? 'busy'
            : res.status === 400 || res.status === 413
              ? 'tooLong'
              : res.status === 503
                ? 'haDown'
                : 'server';
  return new AssistantError(problem, message);
}

async function send(path: string, init: RequestInit): Promise<Response> {
  const headers = new Headers(init.headers);
  headers.set('Authorization', await authHeader());
  try {
    return await fetch(BASE + path, { ...init, headers, cache: 'no-store', credentials: 'omit' });
  } catch (e) {
    if ((e as Error)?.name === 'AbortError') throw e;
    throw new AssistantError('offline');
  }
}

const STATUSES: readonly ProposalStatus[] = ['pending', 'running', 'done', 'failed', 'rejected', 'expired'];

/** Reads a proposal from the service; null when it is not one. */
export function readProposal(v: unknown): AssistantProposal | null {
  if (typeof v !== 'object' || v === null) return null;
  const p = v as Record<string, unknown>;
  if (typeof p.id !== 'string' || typeof p.title !== 'string' || !STATUSES.includes(p.status as ProposalStatus)) return null;
  const kind = (['service', 'automation', 'script', 'helper', 'message'] as const).find((k) => k === p.kind) ?? 'service';
  return {
    id: p.id,
    title: p.title,
    kind,
    tool: typeof p.tool === 'string' ? p.tool : '',
    call: typeof p.call === 'object' && p.call !== null && !Array.isArray(p.call) ? (p.call as Record<string, unknown>) : {},
    before: p.before ?? null,
    status: p.status as ProposalStatus,
    expiresAt: typeof p.expiresAt === 'string' ? p.expiresAt : '',
    ...(typeof p.error === 'string' ? { error: p.error } : {}),
  };
}

const readProposals = (v: unknown): AssistantProposal[] =>
  Array.isArray(v) ? v.map(readProposal).filter((p): p is AssistantProposal => p !== null) : [];

/**
 * Approves or rejects a proposal. Resolves with the proposal as the service reports it afterwards (`done`, `failed`
 * with `error`, `rejected`). Approving waits until Home Assistant has answered.
 */
export async function decideProposal(id: string, decision: 'approve' | 'reject'): Promise<AssistantProposal> {
  const res = await send('change', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ id, decision }),
  });
  if (!res.ok || !isJson(res)) {
    const err = await problemOf(res);
    if (res.status === 409) throw new AssistantError('decided', err.message);
    if (res.status === 404 || res.status === 410) throw new AssistantError('proposalExpired', err.message);
    throw err;
  }
  const proposal = readProposal(((await res.json()) as { proposal?: unknown }).proposal);
  if (!proposal) throw new AssistantError('server');
  return proposal;
}

export async function fetchAssistantStatus(signal?: AbortSignal | undefined): Promise<AssistantStatus> {
  const res = await send('status', { signal: signal ?? null });
  if (!res.ok || !isJson(res)) throw await problemOf(res);
  const status = (await res.json()) as AssistantStatus;
  return {
    ...status,
    proposals: readProposals(status.proposals),
    ...(status.last ? { last: { ...status.last, proposals: readProposals(status.last.proposals) } } : {}),
  };
}

/**
 * Asks one question and calls `onEvent` for every event of the answer, the last one being `done`. Resolves with the
 * `done` event; throws an `AssistantError` (or an AbortError when `signal` fires).
 */
export async function askAssistant(opts: {
  question: string;
  sessionId?: string | undefined;
  signal?: AbortSignal | undefined;
  onEvent: (ev: AssistantEvent) => void;
}): Promise<AssistantDone> {
  const res = await send('ask', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ question: opts.question, ...(opts.sessionId ? { sessionId: opts.sessionId } : {}) }),
    signal: opts.signal ?? null,
  });
  if (!res.ok || !/^text\/event-stream\b/i.test(res.headers.get('content-type') ?? '') || !res.body) {
    throw await problemOf(res);
  }
  const result: { done: AssistantDone | null } = { done: null };
  const parser = createSseParser(({ event, data }) => {
    let payload: Record<string, unknown>;
    try {
      payload = JSON.parse(data) as Record<string, unknown>;
    } catch {
      return;
    }
    if (event === 'text' && typeof payload.text === 'string') opts.onEvent({ type: 'text', text: payload.text });
    else if ((event === 'tool' || event === 'denied') && typeof payload.name === 'string') {
      opts.onEvent({ type: event, name: payload.name });
    } else if (event === 'proposal') {
      const proposal = readProposal(payload.proposal);
      if (proposal) opts.onEvent({ type: 'proposal', proposal });
    } else if (event === 'done') {
      const done: AssistantDone = {
        ok: payload.ok === true,
        subtype: String(payload.subtype ?? ''),
        answer: typeof payload.answer === 'string' ? payload.answer : '',
        costUsd: Number(payload.costUsd) || 0,
        turns: Number(payload.turns) || 0,
        sessionId: typeof payload.sessionId === 'string' ? payload.sessionId : '',
        ...(typeof payload.error === 'string' ? { error: payload.error } : {}),
        ...(Array.isArray(payload.proposals) ? { proposals: readProposals(payload.proposals) } : {}),
      };
      result.done = done;
      opts.onEvent({ type: 'done', ...done });
    }
  });
  const reader = res.body.pipeThrough(new TextDecoderStream()).getReader();
  try {
    for (;;) {
      const { value, done: end } = await reader.read();
      if (end) break;
      parser.push(value);
    }
    parser.end();
  } catch (e) {
    if ((e as Error)?.name === 'AbortError' || opts.signal?.aborted) throw e;
    throw new AssistantError('interrupted');
  } finally {
    reader.releaseLock();
  }
  if (!result.done) throw new AssistantError('interrupted');
  return result.done;
}
