// Conversation log: one JSON line per question in `<dataDir>/log/<YYYY-MM-DD>.jsonl`, the day counted in the
// configured time zone. The same file gives the daily spend for the daily budget.

import { appendFile, mkdir, readFile } from 'node:fs/promises';
import { join } from 'node:path';

export interface LogEntry {
  ts: string;
  user: string;
  question: string;
  answer: string;
  subtype: string;
  costUsd: number;
  turns: number;
  sessionId: string;
  tools: string[];
  denied: string[];
  error?: string;
}

/** Calendar day `YYYY-MM-DD` of `now` in `timeZone`. */
export function dayKey(now: Date, timeZone: string): string {
  // en-CA formats as YYYY-MM-DD
  return new Intl.DateTimeFormat('en-CA', { timeZone, year: 'numeric', month: '2-digit', day: '2-digit' }).format(now);
}

export class ConversationLog {
  constructor(
    private readonly dataDir: string,
    private readonly timeZone: string,
  ) {}

  private file(now: Date): string {
    return join(this.dataDir, 'log', `${dayKey(now, this.timeZone)}.jsonl`);
  }

  async append(entry: LogEntry, now = new Date()): Promise<void> {
    await mkdir(join(this.dataDir, 'log'), { recursive: true, mode: 0o700 });
    await appendFile(this.file(now), JSON.stringify(entry) + '\n', { mode: 0o600 });
  }

  /** Sum of `costUsd` of today's entries. Unreadable lines count as 0, a missing file as nothing spent. */
  async spentToday(now = new Date()): Promise<number> {
    let raw: string;
    try {
      raw = await readFile(this.file(now), 'utf8');
    } catch (e) {
      if ((e as NodeJS.ErrnoException).code === 'ENOENT') return 0;
      throw e;
    }
    let sum = 0;
    for (const line of raw.split('\n')) {
      if (!line) continue;
      try {
        const c = Number((JSON.parse(line) as Partial<LogEntry>).costUsd);
        if (Number.isFinite(c) && c > 0) sum += c;
      } catch {}
    }
    return sum;
  }
}
