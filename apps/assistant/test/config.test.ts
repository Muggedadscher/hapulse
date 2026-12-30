import { describe, expect, it } from 'vitest';
import { agentEnv, loadConfig } from '../src/config.js';

const env = (over: Record<string, string> = {}) => ({
  ANTHROPIC_API_KEY: 'k',
  HA_MCP_URL: 'http://192.0.2.10:8123/api/webhook/abc/readonly',
  HA_MCP_TOKEN: 't',
  ...over,
});

describe('loadConfig: write address', () => {
  it('is off without HA_MCP_WRITE_URL', () => {
    expect(loadConfig(env()).haMcpWriteUrl).toBeNull();
  });

  it('takes the full endpoint', () => {
    expect(loadConfig(env({ HA_MCP_WRITE_URL: 'http://192.0.2.10:8123/api/webhook/abc' })).haMcpWriteUrl).toBe('http://192.0.2.10:8123/api/webhook/abc');
  });

  it('refuses the read-only endpoint, the read address itself and no URL', () => {
    expect(() => loadConfig(env({ HA_MCP_WRITE_URL: 'http://192.0.2.10:8123/api/webhook/abc/readonly/' }))).toThrow(/full endpoint/);
    expect(() => loadConfig(env({ HA_MCP_WRITE_URL: env().HA_MCP_URL }))).toThrow();
    expect(() => loadConfig(env({ HA_MCP_WRITE_URL: 'webhook' }))).toThrow(/not a URL/);
  });

  it('takes the address of the notification service, without a path', () => {
    expect(loadConfig(env()).pushUrl).toBeNull();
    expect(loadConfig(env({ PUSH_URL: 'http://192.0.2.30:8788/' })).pushUrl).toBe('http://192.0.2.30:8788');
    expect(() => loadConfig(env({ PUSH_URL: 'http://192.0.2.30:8788/push' }))).toThrow(/PUSH_URL/);
  });

  it('keeps the write address and the token out of the agent environment', () => {
    const e = env({ HA_MCP_WRITE_URL: 'http://192.0.2.10:8123/api/webhook/abc' });
    const out = agentEnv(loadConfig(e), e);
    expect(out.HA_MCP_WRITE_URL).toBeUndefined();
    expect(out.HA_MCP_TOKEN).toBeUndefined();
  });
});
