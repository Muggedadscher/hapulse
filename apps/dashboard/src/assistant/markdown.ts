/**
 * [fork] Haus-Assistent: the little Markdown the answers use (paragraphs, lists, quotes, bold, italics, code,
 * headings), parsed into plain data. The chat renders it with React elements only, never as HTML, so nothing in an answer
 * (which can quote entity names or log entries) can inject markup.
 */

export type Inline =
  | { kind: 'text'; text: string }
  | { kind: 'strong'; text: string }
  | { kind: 'em'; text: string }
  | { kind: 'code'; text: string };

export type Block =
  | { kind: 'p'; lines: Inline[][] }
  | { kind: 'h'; inline: Inline[] }
  | { kind: 'ul'; items: Inline[][] }
  | { kind: 'ol'; items: Inline[][]; start: number }
  /** `> …`: a text to pass on, with its own paragraphs and lists; a quote in a quote is part of the same one. */
  | { kind: 'quote'; blocks: Block[] };

const UL = /^\s{0,3}[-*•]\s+(.*)$/;
const OL = /^\s{0,3}(\d{1,3})[.)]\s+(.*)$/;
const H = /^\s{0,3}#{1,6}\s+(.*?)\s*#*\s*$/;
const QUOTE = /^(?:\s{0,3}>)+\s?(.*)$/;
const RULE = /^\s{0,3}([-*_])(\s*\1){2,}\s*$/;

/**
 * `**bold**`, `*em*`, `` `code` ``; anything unmatched stays text. Underscores are left alone: entity ids such as
 * `sensor.akku_ladestand` must stay intact.
 */
export function parseInline(src: string): Inline[] {
  const out: Inline[] = [];
  const re = /(`+)([^`]+?)\1|\*\*(?=\S)([\s\S]+?)\*\*|\*(?=\S)([^*]+?)\*/g;
  let last = 0;
  for (const m of src.matchAll(re)) {
    const at = m.index ?? 0;
    if (at > last) out.push({ kind: 'text', text: src.slice(last, at) });
    if (m[2] !== undefined) out.push({ kind: 'code', text: m[2] });
    else if (m[3] !== undefined) out.push({ kind: 'strong', text: m[3] });
    else out.push({ kind: 'em', text: m[4]! });
    last = at + m[0].length;
  }
  if (last < src.length) out.push({ kind: 'text', text: src.slice(last) });
  return out;
}

export function parseMarkdown(src: string): Block[] {
  return parse(src, false);
}

function parse(src: string, quoted: boolean): Block[] {
  const blocks: Block[] = [];
  let para: Inline[][] | null = null;
  let list: Extract<Block, { kind: 'ul' | 'ol' }> | null = null;
  /** the lines of the open quote, without their marks */
  let quote: string[] | null = null;
  const close = () => {
    if (para) blocks.push({ kind: 'p', lines: para });
    if (list) blocks.push(list);
    if (quote) blocks.push({ kind: 'quote', blocks: parse(quote.join('\n'), true) });
    para = null;
    list = null;
    quote = null;
  };
  for (const raw of src.replace(/\r\n?/g, '\n').split('\n')) {
    const line = raw.trimEnd();
    const q = quoted ? null : QUOTE.exec(line);
    if (q) {
      if (!quote) {
        close();
        quote = [];
      }
      quote.push(q[1]!);
      continue;
    }
    if (quote) close();
    if (!line.trim() || RULE.test(line)) {
      close();
      continue;
    }
    const h = H.exec(line);
    if (h) {
      close();
      blocks.push({ kind: 'h', inline: parseInline(h[1]!) });
      continue;
    }
    const ul = UL.exec(line);
    const ol = ul ? null : OL.exec(line);
    if (ul) {
      if (!list || list.kind !== 'ul') {
        close();
        list = { kind: 'ul', items: [] };
      }
      list.items.push(parseInline(ul[1]!));
      continue;
    }
    if (ol) {
      if (!list || list.kind !== 'ol') {
        close();
        list = { kind: 'ol', items: [], start: Number(ol[1]) };
      }
      list.items.push(parseInline(ol[2]!));
      continue;
    }
    if (list && /^\s{2,}\S/.test(raw)) {
      // continuation of a list item
      const item = list.items[list.items.length - 1]!;
      item.push({ kind: 'text', text: ' ' }, ...parseInline(line.trim()));
      continue;
    }
    if (list) close();
    if (!para) para = [];
    para.push(parseInline(line.trim()));
  }
  close();
  return blocks;
}
