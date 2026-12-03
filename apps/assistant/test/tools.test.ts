import { describe, expect, it } from 'vitest';
import { WRITE_TOOLS } from '../src/changes.js';
import { BLOCKED_TOOLS, READ_TOOLS, allowedTools, decide, disallowedTools, writeServerDisallowed } from '../src/tools.js';

describe('tool lists', () => {
  it('do not overlap', () => {
    const read = new Set<string>(READ_TOOLS);
    expect(BLOCKED_TOOLS.filter((t) => read.has(t))).toEqual([]);
  });

  it('allow only reading tools', () => {
    // names that change something must never be on the allow-list
    const writing = /(_set_|_remove_|_delete_|_call_|_manage_|_bulk_|_write_|_restart|_reload|_report_)/;
    expect(READ_TOOLS.filter((t) => writing.test(t))).toEqual([]);
  });

  it('use the MCP names of server "ha"', () => {
    expect(allowedTools()).toContain('mcp__ha__ha_get_state');
    expect(disallowedTools()).toContain('mcp__ha__ha_call_service');
    expect(disallowedTools()).toContain('mcp__ha__ha_config_set_automation');
  });
});

describe('decide', () => {
  it('allows a read tool with the input unchanged', () => {
    const input = { entity_id: 'sensor.x' };
    expect(decide('mcp__ha__ha_get_state', input)).toEqual({ behavior: 'allow', updatedInput: input });
  });

  it('refuses blocked, unknown and built-in tools', () => {
    for (const name of ['mcp__ha__ha_call_service', 'mcp__ha__ha_new_tool', 'Bash', 'mcp__other__ha_get_state']) {
      expect(decide(name, {}).behavior).toBe('deny');
    }
  });
});

describe('write server', () => {
  it('keeps only the four changing tools of server "haw"', () => {
    const off = new Set(writeServerDisallowed());
    for (const t of WRITE_TOOLS) expect(off.has(`mcp__haw__${t}`)).toBe(false);
    expect(off.has('mcp__haw__ha_get_state')).toBe(true);
    expect(off.has('mcp__haw__ha_config_remove_automation')).toBe(true);
    expect(off.size).toBe(READ_TOOLS.length + BLOCKED_TOOLS.length - WRITE_TOOLS.length);
  });
});
