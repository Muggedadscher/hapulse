import { appendFile, mkdtemp } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { describe, expect, it } from 'vitest';
import { ConversationLog, dayKey, type LogEntry } from '../src/log.js';

const entry = (costUsd: number): LogEntry => ({
  ts: '',
  user: 'T',
  question: 'q',
  answer: 'a',
  subtype: 'success',
  costUsd,
  sessionTotalUsd: costUsd,
  turns: 1,
  sessionId: 's',
  tools: [],
  denied: [],
});

describe('dayKey', () => {
  it('counts the day in the given time zone', () => {
    // 23:30 UTC on 2 Dec is already 3 Dec in Berlin
    expect(dayKey(new Date('2026-12-02T23:30:00Z'), 'Europe/Berlin')).toBe('2026-12-03');
    expect(dayKey(new Date('2026-12-02T23:30:00Z'), 'UTC')).toBe('2026-12-02');
  });
});

describe('ConversationLog', () => {
  it('sums today, ignores other days and broken lines', async () => {
    const dir = await mkdtemp(join(tmpdir(), 'log-'));
    const log = new ConversationLog(dir, 'Europe/Berlin');
    const today = new Date('2026-12-02T12:00:00Z');
    expect(await log.spentToday(today)).toBe(0);
    await log.append(entry(0.25), today);
    await log.append(entry(0.5), today);
    await log.append(entry(9), new Date('2026-12-01T12:00:00Z'));
    await appendFile(join(dir, 'log', '2026-12-02.jsonl'), '{kaputt\n');
    expect(await log.spentToday(today)).toBeCloseTo(0.75);
  });
});

describe('lastSessionTotal', () => {
  it('finds the last cumulative cost of a conversation, today or yesterday', async () => {
    const dir = await mkdtemp(join(tmpdir(), 'log-'));
    const log = new ConversationLog(dir, 'Europe/Berlin');
    const today = new Date('2026-12-02T12:00:00Z');
    await log.append({ ...entry(0.2), sessionId: 'a', sessionTotalUsd: 0.2 }, new Date('2026-12-01T20:00:00Z'));
    expect(await log.lastSessionTotal('a', today)).toBeCloseTo(0.2);
    await log.append({ ...entry(0.3), sessionId: 'a', sessionTotalUsd: 0.5 }, today);
    await log.append({ ...entry(1), sessionId: 'b', sessionTotalUsd: 1 }, today);
    expect(await log.lastSessionTotal('a', today)).toBeCloseTo(0.5);
    expect(await log.lastSessionTotal('x', today)).toBe(0);
  });
});
