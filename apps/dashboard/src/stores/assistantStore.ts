/**
 * [fork] Haus-Assistent: the chat of this browser tab. Lives outside the page so a running answer keeps streaming
 * while the person looks at another page (leaving would otherwise abort the question, which still costs). Finished
 * messages and the conversation id are kept in sessionStorage for a reload of the tab.
 */

import { create } from 'zustand';
import {
  askAssistant,
  AssistantError,
  decideProposal,
  fetchAssistantStatus,
  type AssistantProblem,
  type AssistantProposal,
  type AssistantStatus,
} from '../assistant/client';

export interface ChatMessage {
  id: string;
  role: 'user' | 'assistant';
  /** The question, or the answer (while running: the text so far). */
  text: string;
  /** Home Assistant lookups so far (assistant messages). */
  lookups: number;
  status: 'running' | 'done' | 'error';
  /** Why it failed: a problem of the call or the service's result subtype. */
  problem?: ChatProblem | undefined;
  /** Ids of the changes proposed in this answer (stage 3), in `proposals` of the store. */
  proposals?: string[] | undefined;
}

export type ChatProblem = AssistantProblem | 'budget' | 'dailyBudget' | 'turns' | 'aborted' | 'failed';

interface AssistantState {
  messages: ChatMessage[];
  sessionId: string | null;
  running: boolean;
  /** Proposals by id, as the service last reported them. */
  proposals: Record<string, AssistantProposal>;
  /** Why the last decision about a proposal failed (call problem), by id. */
  decisionProblems: Record<string, AssistantProblem>;
  send(question: string): void;
  /** Approves or rejects a proposal; the card shows `running` meanwhile. */
  decide(id: string, decision: 'approve' | 'reject'): Promise<void>;
  /** Takes the proposal states from `status` (open ones the service no longer knows count as expired). */
  syncProposals(status: AssistantStatus): void;
  /**
   * The stream broke off (reload, phone in the background) but the service answers on: takes the answer from
   * `status.last` once it is there. True while the newest answer is still missing.
   */
  recover(status: AssistantStatus): boolean;
  reset(): void;
}

/** Problems of a decision after which only the service knows whether the change ran; the card asks it before offering the buttons again. */
const ASK_AFTER: ReadonlySet<AssistantProblem> = new Set(['decided', 'offline', 'interrupted', 'server']);

/** While the service still runs a change whose answer got lost, the card asks again this often, this far apart. */
export const RUNNING_POLLS = 20;
export const RUNNING_POLL_MS = 3000;

/** Problems after which the service may still be answering. */
const LOST: ReadonlySet<ChatProblem> = new Set(['interrupted', 'offline']);

/** The newest answer, if it broke off, with its question. */
export function lostAnswer(messages: ChatMessage[]): { answer: ChatMessage; question: string } | null {
  const answer = messages[messages.length - 1];
  const asked = messages[messages.length - 2];
  if (!answer || !asked || answer.role !== 'assistant' || asked.role !== 'user') return null;
  if (answer.status !== 'error' || !answer.problem || !LOST.has(answer.problem)) return null;
  return { answer, question: asked.text };
}

const STORAGE_KEY = 'hapulse.assistant.chat';
let abort: AbortController | null = null;
let seq = 0;
const newId = () => `${Date.now().toString(36)}-${(seq++).toString(36)}`;

/** A running answer that outlives this page (reload) counts as broken off; the page then asks for it. */
const broken = (m: ChatMessage): ChatMessage =>
  m.status === 'running' ? { ...m, status: 'error', problem: 'interrupted', text: '' } : m;

type Saved = Pick<AssistantState, 'messages' | 'sessionId' | 'proposals'>;

function load(): Saved {
  try {
    const raw = sessionStorage.getItem(STORAGE_KEY);
    if (raw) {
      const v = JSON.parse(raw) as { messages?: ChatMessage[]; sessionId?: string | null; proposals?: Record<string, AssistantProposal> };
      if (Array.isArray(v.messages)) {
        const proposals = v.proposals && typeof v.proposals === 'object' ? v.proposals : {};
        return { messages: v.messages.map(broken), sessionId: v.sessionId ?? null, proposals };
      }
    }
  } catch {}
  return { messages: [], sessionId: null, proposals: {} };
}

function save({ messages, sessionId, proposals }: Saved): void {
  try {
    sessionStorage.setItem(STORAGE_KEY, JSON.stringify({ messages: messages.map(broken), sessionId, proposals }));
  } catch {}
}

/** Adds proposal ids to a message, keeping their order and no duplicates. */
const withIds = (m: ChatMessage, ids: string[]): ChatMessage['proposals'] => {
  const all = [...(m.proposals ?? [])];
  for (const id of ids) if (!all.includes(id)) all.push(id);
  return all.length ? all : undefined;
};

/**
 * Proposal states from the service. Known ids take the service's state; an open one the service does not list any
 * more (service restarted, forgotten after half an hour) can no longer be approved.
 */
export function mergeProposals(
  local: Record<string, AssistantProposal>,
  fromService: AssistantProposal[],
  complete: boolean,
): Record<string, AssistantProposal> {
  const next = { ...local };
  const listed = new Set<string>();
  for (const p of fromService) {
    listed.add(p.id);
    if (next[p.id]) next[p.id] = p;
  }
  if (complete) {
    for (const [id, p] of Object.entries(next)) {
      if ((p.status === 'pending' || p.status === 'running') && !listed.has(id)) next[id] = { ...p, status: 'expired' };
    }
  }
  return next;
}

/** Result subtype of the service → the page's problem. */
export function problemOfSubtype(subtype: string): ChatProblem {
  switch (subtype) {
    case 'daily_budget':
      return 'dailyBudget';
    case 'error_max_budget_usd':
      return 'budget';
    case 'error_max_turns':
      return 'turns';
    case 'aborted':
      return 'aborted';
    default:
      return 'failed';
  }
}

export const useAssistantStore = create<AssistantState>((set, get) => {
  const patch = (id: string, change: (m: ChatMessage) => Partial<ChatMessage>) =>
    set((s) => ({ messages: s.messages.map((m) => (m.id === id ? { ...m, ...change(m) } : m)) }));
  const persist = () => save(get());
  const addProposals = (messageId: string, list: AssistantProposal[] | undefined) => {
    if (!list?.length) return;
    set((s) => ({
      proposals: { ...s.proposals, ...Object.fromEntries(list.map((p) => [p.id, p])) },
      messages: s.messages.map((m) => (m.id === messageId ? { ...m, proposals: withIds(m, list.map((p) => p.id)) } : m)),
    }));
  };
  const setProposal = (p: AssistantProposal) => set((s) => ({ proposals: { ...s.proposals, [p.id]: p } }));
  /**
   * Takes the proposal states from the service after a decision whose answer got lost. While the service still runs
   * the change (a proxy gave up waiting), it asks again for a while. False when the service told nothing about
   * proposals (not reachable, or an older service).
   */
  const askService = async (id: string): Promise<boolean> => {
    let answered = false;
    for (let i = 0; ; i++) {
      let status: AssistantStatus;
      try {
        status = await fetchAssistantStatus();
      } catch {
        return answered;
      }
      if (status.proposals === undefined || status.writes === undefined) return answered;
      get().syncProposals(status);
      answered = true;
      if (get().proposals[id]?.status !== 'running' || i >= RUNNING_POLLS) return true;
      await new Promise((resolve) => setTimeout(resolve, RUNNING_POLL_MS));
    }
  };

  return {
    ...load(),
    running: false,
    decisionProblems: {},

    send(question) {
      const q = question.trim();
      if (!q || get().running) return;
      const answerId = newId();
      set((s) => ({
        running: true,
        messages: [
          ...s.messages,
          { id: newId(), role: 'user', text: q, lookups: 0, status: 'done' },
          { id: answerId, role: 'assistant', text: '', lookups: 0, status: 'running' },
        ],
      }));
      persist();
      const ac = new AbortController();
      abort = ac;
      askAssistant({
        question: q,
        sessionId: get().sessionId ?? undefined,
        signal: ac.signal,
        onEvent: (ev) => {
          if (ev.type === 'text') patch(answerId, (m) => ({ text: m.text + ev.text }));
          // text before a lookup is a work note, not the answer
          else if (ev.type === 'tool') patch(answerId, (m) => ({ text: '', lookups: m.lookups + 1 }));
          else if (ev.type === 'proposal') {
            addProposals(answerId, [ev.proposal]);
            persist();
          }
        },
      })
        .then((done) => {
          if (done.sessionId) set({ sessionId: done.sessionId });
          addProposals(answerId, done.proposals);
          patch(answerId, (m) =>
            done.ok
              ? { status: 'done', text: done.answer || m.text }
              : { status: 'error', text: done.answer, problem: problemOfSubtype(done.subtype) },
          );
        })
        .catch((e: unknown) => {
          const problem: ChatProblem =
            e instanceof AssistantError ? e.problem : (e as Error)?.name === 'AbortError' ? 'aborted' : 'failed';
          // an old or foreign conversation cannot be continued: the next question starts a new one
          if (problem === 'expired' || problem === 'forbidden') set({ sessionId: null });
          patch(answerId, (m) => ({ status: 'error', problem, text: problem === 'aborted' ? m.text : '' }));
        })
        .finally(() => {
          if (abort === ac) abort = null;
          set({ running: false });
          persist();
        });
    },

    recover(status) {
      const lost = lostAnswer(get().messages);
      if (!lost || get().running) return false;
      const last = status.last;
      if (last && last.question === lost.question) {
        if (last.sessionId) set({ sessionId: last.sessionId });
        addProposals(lost.answer.id, last.proposals);
        patch(lost.answer.id, () =>
          last.ok
            ? { status: 'done', text: last.answer, problem: undefined }
            : { status: 'error', text: last.answer, problem: problemOfSubtype(last.subtype) },
        );
        persist();
        return false;
      }
      return status.busy;
    },

    async decide(id, decision) {
      const before = get().proposals[id];
      if (!before || before.status !== 'pending') return;
      set((s) => {
        const { [id]: _gone, ...rest } = s.decisionProblems;
        return { decisionProblems: rest };
      });
      setProposal({ ...before, status: 'running' });
      try {
        setProposal(await decideProposal(id, decision));
      } catch (e) {
        const problem: AssistantProblem = e instanceof AssistantError ? e.problem : 'server';
        if (problem === 'proposalExpired') setProposal({ ...before, status: 'expired' });
        else if (ASK_AFTER.has(problem)) {
          // decided elsewhere, or the answer got lost on the way (also a 5xx of a proxy, or an answer that cannot be
          // read: the change may have run): the service knows how it ended. The card stays "running" meanwhile, so
          // "Freigeben" does not flash back; only without an answer of the service it is open again as before.
          const answered = await askService(id);
          if (!answered && get().proposals[id]) setProposal(before);
          if (get().proposals[id]?.status === 'pending' && problem !== 'decided') {
            set((s) => ({ decisionProblems: { ...s.decisionProblems, [id]: problem } }));
          }
        } else {
          setProposal(before);
          set((s) => ({ decisionProblems: { ...s.decisionProblems, [id]: problem } }));
        }
      } finally {
        persist();
      }
    },

    syncProposals(status) {
      // an older service without stage 3 says nothing about proposals
      if (status.proposals === undefined || status.writes === undefined) return;
      set((s) => ({ proposals: mergeProposals(s.proposals, status.proposals ?? [], true) }));
      persist();
    },

    reset() {
      abort?.abort();
      abort = null;
      set({ messages: [], sessionId: null, running: false, proposals: {}, decisionProblems: {} });
      persist();
    },
  };
});
