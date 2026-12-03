/**
 * [fork] Haus-Assistent: reads the answer stream of the assistant service (apps/assistant, `text/event-stream`).
 * Pure and DOM-free so it is testable; the network part is in client.ts.
 */

export interface SseEvent {
  event: string;
  data: string;
}

/**
 * Splits a stream of text chunks into server-sent events. Chunks may end anywhere, also inside a line or a CRLF.
 * Comment lines (`: ping`) and events without data are skipped.
 */
export function createSseParser(onEvent: (ev: SseEvent) => void): { push(chunk: string): void; end(): void } {
  let buf = '';
  let event = '';
  let data: string[] = [];
  const dispatch = () => {
    if (data.length > 0) onEvent({ event: event || 'message', data: data.join('\n') });
    event = '';
    data = [];
  };
  const line = (l: string) => {
    if (l === '') return dispatch();
    if (l.startsWith(':')) return;
    const i = l.indexOf(':');
    const field = i < 0 ? l : l.slice(0, i);
    let value = i < 0 ? '' : l.slice(i + 1);
    if (value.startsWith(' ')) value = value.slice(1);
    if (field === 'event') event = value;
    else if (field === 'data') data.push(value);
  };
  return {
    push(chunk) {
      buf += chunk;
      for (;;) {
        const m = /\r\n|\r|\n/.exec(buf);
        if (!m) break;
        // a lone CR at the very end may be the first half of CRLF: wait for the next chunk
        if (m[0] === '\r' && m.index === buf.length - 1) break;
        line(buf.slice(0, m.index));
        buf = buf.slice(m.index + m[0].length);
      }
    },
    end() {
      if (buf) line(buf);
      buf = '';
      dispatch();
    },
  };
}
