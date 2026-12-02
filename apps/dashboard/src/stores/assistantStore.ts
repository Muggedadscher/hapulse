/**
 * [fork] Haus-Assistent: the chat of this browser tab. Lives outside the page so a running answer keeps streaming
 * while the person looks at another page (leaving would otherwise abort the question, which still costs). Finished
 * messages and the conversation id are kept in sessionStorage for a reload of the tab.
 */

import { create } from 'zustand';
import { askAssistant, AssistantError, type AssistantProblem, type AssistantStatus } from '../assistant/client';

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
}

export type ChatProblem = AssistantProblem | 'budget' | 'dailyBudget' | 'turns' | 'aborted' | 'failed';

interface AssistantState {
  messages: ChatMessage[];
  sessionId: string | null;
  running: boolean;
  send(question: string): void;
  /**
   * The stream broke off (reload, phone in the background) but the service answers on: takes the answer from
   * `status.last` once it is there. True while the newest answer is still missing.
   */
  recover(status: AssistantStatus): boolean;
  reset(): void;
}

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

function load(): Pick<AssistantState, 'messages' | 'sessionId'> {
  try {
    const raw = sessionStorage.getItem(STORAGE_KEY);
    if (raw) {
      const v = JSON.parse(raw) as { messages?: ChatMessage[]; sessionId?: string | null };
      if (Array.isArray(v.messages)) {
        return { messages: v.messages.map(broken), sessionId: v.sessionId ?? null };
      }
    }
  } catch {}
  return { messages: [], sessionId: null };
}

function save(messages: ChatMessage[], sessionId: string | null): void {
  try {
    sessionStorage.setItem(STORAGE_KEY, JSON.stringify({ messages: messages.map(broken), sessionId }));
  } catch {}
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
  const persist = () => save(get().messages, get().sessionId);

  return {
    ...load(),
    running: false,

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
        },
      })
        .then((done) => {
          if (done.sessionId) set({ sessionId: done.sessionId });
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

    reset() {
      abort?.abort();
      abort = null;
      set({ messages: [], sessionId: null, running: false });
      persist();
    },
  };
});
