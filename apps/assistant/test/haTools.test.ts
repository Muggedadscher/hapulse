import { describe, expect, it } from 'vitest';
import { parseToolResult } from '../src/haTools.js';

describe('parseToolResult', () => {
  it('prefers structured content and parses JSON text otherwise', () => {
    expect(parseToolResult({ structuredContent: { success: true, a: 1 } })).toEqual({ ok: true, data: { success: true, a: 1 } });
    expect(parseToolResult({ content: [{ type: 'text', text: '{"config":{"alias":"x"}}' }] })).toEqual({ ok: true, data: { config: { alias: 'x' } } });
    expect(parseToolResult({ content: [{ type: 'text', text: 'plain' }] })).toEqual({ ok: true, data: 'plain' });
  });

  it('treats isError and success: false as failures with a readable error', () => {
    expect(parseToolResult({ isError: true, content: [{ type: 'text', text: 'boom' }] })).toEqual({ ok: false, data: 'boom', error: 'boom' });
    expect(parseToolResult({ structuredContent: { success: false, error: { message: 'not found' } } })).toMatchObject({ ok: false, error: 'not found' });
    expect(parseToolResult({ structuredContent: { success: false } }).error).toMatch(/abgelehnt/);
  });
});
