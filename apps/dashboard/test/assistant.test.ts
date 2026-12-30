import { describe, expect, it } from 'vitest';
import { createSseParser, type SseEvent } from '../src/assistant/sse';
import { parseInline, parseMarkdown } from '../src/assistant/markdown';
import { readProposal, type AssistantProposal } from '../src/assistant/client';
import { lostAnswer, mergeProposals, problemOfSubtype, type ChatMessage } from '../src/stores/assistantStore';

// [fork] Haus-Assistent: the chat page's pure parts (apps/assistant/README.md for the stream).

describe('createSseParser', () => {
  const collect = (chunks: string[]) => {
    const out: SseEvent[] = [];
    const p = createSseParser((e) => out.push(e));
    for (const c of chunks) p.push(c);
    p.end();
    return out;
  };

  it('splits events, skips comments and joins data lines', () => {
    expect(collect(['event: tool\ndata: {"name":"x"}\n\n: ping\n\nevent: text\ndata: a\ndata: b\n\n'])).toEqual([
      { event: 'tool', data: '{"name":"x"}' },
      { event: 'text', data: 'a\nb' },
    ]);
  });

  it('copes with chunks that end anywhere, also inside CRLF', () => {
    const src = 'event: text\r\ndata: {"text":"Hallo"}\r\n\r\nevent: done\r\ndata: {"ok":true}\r\n\r\n';
    const whole = collect([src]);
    for (let i = 1; i < src.length; i++) expect(collect([src.slice(0, i), src.slice(i)])).toEqual(whole);
    expect(collect(src.split(''))).toEqual(whole);
    expect(whole).toHaveLength(2);
  });

  it('dispatches a last event without the closing blank line on end()', () => {
    expect(collect(['event: done\ndata: {}'])).toEqual([{ event: 'done', data: '{}' }]);
  });
});

describe('parseMarkdown', () => {
  it('reads paragraphs, line breaks, lists and headings', () => {
    expect(parseMarkdown('## Akku\nStand: **75 %**\nLädt gerade.\n\n- Wohnzimmer: 21,5 °C\n- Bad: 23 °C\n\n1. eins\n2. zwei')).toEqual([
      { kind: 'h', inline: [{ kind: 'text', text: 'Akku' }] },
      {
        kind: 'p',
        lines: [
          [
            { kind: 'text', text: 'Stand: ' },
            { kind: 'strong', text: '75 %' },
          ],
          [{ kind: 'text', text: 'Lädt gerade.' }],
        ],
      },
      { kind: 'ul', items: [[{ kind: 'text', text: 'Wohnzimmer: 21,5 °C' }], [{ kind: 'text', text: 'Bad: 23 °C' }]] },
      { kind: 'ol', start: 1, items: [[{ kind: 'text', text: 'eins' }], [{ kind: 'text', text: 'zwei' }]] },
    ]);
  });

  it('leaves entity ids, HTML and unmatched marks as text', () => {
    expect(parseInline('sensor.akku_ladestand_prozent')).toEqual([{ kind: 'text', text: 'sensor.akku_ladestand_prozent' }]);
    expect(parseInline('<img src=x onerror=alert(1)>')).toEqual([{ kind: 'text', text: '<img src=x onerror=alert(1)>' }]);
    expect(parseInline('5 * 3 und **offen')).toEqual([{ kind: 'text', text: '5 * 3 und **offen' }]);
    expect(parseInline('Wert `sensor.x` *kursiv*')).toEqual([
      { kind: 'text', text: 'Wert ' },
      { kind: 'code', text: 'sensor.x' },
      { kind: 'text', text: ' ' },
      { kind: 'em', text: 'kursiv' },
    ]);
  });

  it('joins an indented continuation into its list item and drops rules', () => {
    expect(parseMarkdown('Schick das:\n> Hallo **Papa**,\n>\n> - eins\n>> doppelt\ndanach')).toEqual([
      { kind: 'p', lines: [[{ kind: 'text', text: 'Schick das:' }]] },
      {
        kind: 'quote',
        blocks: [
          { kind: 'p', lines: [[{ kind: 'text', text: 'Hallo ' }, { kind: 'strong', text: 'Papa' }, { kind: 'text', text: ',' }]] },
          { kind: 'ul', items: [[{ kind: 'text', text: 'eins' }]] },
          { kind: 'p', lines: [[{ kind: 'text', text: 'doppelt' }]] },
        ],
      },
      { kind: 'p', lines: [[{ kind: 'text', text: 'danach' }]] },
    ]);
    expect(parseMarkdown('a > b')).toEqual([{ kind: 'p', lines: [[{ kind: 'text', text: 'a > b' }]] }]);
    expect(parseMarkdown('- erste Zeile\n  weiter\n---\nText')).toEqual([
      { kind: 'ul', items: [[{ kind: 'text', text: 'erste Zeile' }, { kind: 'text', text: ' ' }, { kind: 'text', text: 'weiter' }]] },
      { kind: 'p', lines: [[{ kind: 'text', text: 'Text' }]] },
    ]);
  });
});

describe('assistant store helpers', () => {
  const user = (text: string): ChatMessage => ({ id: `u-${text}`, role: 'user', text, lookups: 0, status: 'done' });
  const bot = (over: Partial<ChatMessage>): ChatMessage => ({ id: 'b', role: 'assistant', text: '', lookups: 0, status: 'done', ...over });

  it('finds an answer whose stream broke off', () => {
    expect(lostAnswer([user('Akku?'), bot({ status: 'error', problem: 'interrupted' })])?.question).toBe('Akku?');
    expect(lostAnswer([user('Akku?'), bot({ status: 'error', problem: 'offline' })])?.question).toBe('Akku?');
    expect(lostAnswer([user('Akku?'), bot({ status: 'error', problem: 'budget' })])).toBeNull();
    expect(lostAnswer([user('Akku?'), bot({ status: 'done' })])).toBeNull();
    expect(lostAnswer([user('Akku?')])).toBeNull();
    expect(lostAnswer([])).toBeNull();
  });

  it('maps result subtypes to texts of the page', () => {
    expect(problemOfSubtype('daily_budget')).toBe('dailyBudget');
    expect(problemOfSubtype('error_max_budget_usd')).toBe('budget');
    expect(problemOfSubtype('error_max_turns')).toBe('turns');
    expect(problemOfSubtype('aborted')).toBe('aborted');
    expect(problemOfSubtype('exception')).toBe('failed');
  });
});

describe('proposals', () => {
  const p = (id: string, status: AssistantProposal['status']): AssistantProposal => ({
    id,
    title: `T ${id}`,
    kind: 'service',
    tool: 'ha_call_service',
    call: { domain: 'light' },
    before: null,
    status,
    expiresAt: '2026-12-03T09:00:00.000Z',
  });

  it('reads a proposal of the service and refuses anything else', () => {
    expect(readProposal({ ...p('a', 'pending'), extra: 1 })).toEqual(p('a', 'pending'));
    expect(readProposal({ id: 'a', title: 'x', status: 'unknown' })).toBeNull();
    expect(readProposal(null)).toBeNull();
    expect(readProposal({ id: 'a', title: 'x', status: 'done', call: [1] })).toMatchObject({ call: {}, kind: 'service' });
  });

  it('takes the service state for known proposals and expires open ones it forgot', () => {
    const local = { a: p('a', 'pending'), b: p('b', 'pending'), c: p('c', 'done') };
    const merged = mergeProposals(local, [p('a', 'done'), p('x', 'pending')], true);
    expect(merged).toEqual({ a: p('a', 'done'), b: p('b', 'expired'), c: p('c', 'done') });
    // without a complete list nothing expires
    expect(mergeProposals(local, [], false)).toEqual(local);
  });
});
