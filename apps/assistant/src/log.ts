// Conversation log: one JSON line per question in `<dataDir>/log/<YYYY-MM-DD>.jsonl`, the day counted in the
// configured time zone. The same file gives the daily spend for the daily budget.

import { appendFile, mkdir, readFile } from 'node:fs/promises';
import { join } from 'node:path';

export interface LogEntry {
  ts: string;
  user: string;
  /** Home Assistant user id of the person who asked (owner of the conversation). */
  userId?: string;
  question: string;
  answer: string;
  subtype: string;
  /** Cost of this question alone (for a follow-up without the earlier turns). */
  costUsd: number;
  /** Cumulative cost of the whole conversation as the SDK reports it. */
  sessionTotalUsd: number;
  /** True when no result came and `costUsd` is the reserved budget instead of a measured value. */
  costEstimated?: boolean;
  turns: number;
  sessionId: string;
  tools: string[];
  denied: string[];
  /** Stage 3: changes the model proposed in this question (id and title; the details are in `changes/log.jsonl`). */
  proposals?: { id: string; title: string }[];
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

  /**
   * Files of today and yesterday, newest first. Going back in steps of 12 h, the first step out of today lands in
   * yesterday, also on days with 23 or 25 hours (a plain `now − 24 h` misses yesterday there).
   */
  private recentFiles(now: Date): string[] {
    const files = [0, 12, 24, 36].map((h) => this.file(new Date(now.getTime() - h * 3600 * 1000)));
    return [...new Set(files)].slice(0, 2);
  }

  async append(entry: LogEntry, now = new Date()): Promise<void> {
    await mkdir(join(this.dataDir, 'log'), { recursive: true, mode: 0o700 });
    await appendFile(this.file(now), JSON.stringify(entry) + '\n', { mode: 0o600 });
  }

  private async read(file: string): Promise<Partial<LogEntry>[]> {
    let raw: string;
    try {
      raw = await readFile(file, 'utf8');
    } catch (e) {
      if ((e as NodeJS.ErrnoException).code === 'ENOENT') return [];
      throw e;
    }
    const out: Partial<LogEntry>[] = [];
    for (const line of raw.split('\n')) {
      if (!line) continue;
      try {
        out.push(JSON.parse(line) as Partial<LogEntry>);
      } catch {}
    }
    return out;
  }

  /** Sum of `costUsd` of today's entries. Unreadable lines count as 0, a missing file as nothing spent. */
  async spentToday(now = new Date()): Promise<number> {
    let sum = 0;
    for (const e of await this.read(this.file(now))) {
      const c = Number(e.costUsd);
      if (Number.isFinite(c) && c > 0) sum += c;
    }
    return sum;
  }

  /**
   * Last cumulative cost of a conversation, looked up today and yesterday (a conversation older than that counts in
   * full again, which only overstates the spend). 0 if not found.
   */
  async lastSessionTotal(sessionId: string, now = new Date()): Promise<number> {
    for (const file of this.recentFiles(now)) {
      const hits = (await this.read(file)).filter((e) => e.sessionId === sessionId);
      for (let i = hits.length - 1; i >= 0; i--) {
        const t = Number(hits[i].sessionTotalUsd);
        if (Number.isFinite(t) && t > 0) return t;
      }
    }
    return 0;
  }

  /** Home Assistant user id that started or continued a conversation, looked up today and yesterday. */
  async sessionOwner(sessionId: string, now = new Date()): Promise<string | null> {
    for (const file of this.recentFiles(now)) {
      const hits = (await this.read(file)).filter((e) => e.sessionId === sessionId && e.userId);
      if (hits.length) return hits[hits.length - 1].userId!;
    }
    return null;
  }
}
