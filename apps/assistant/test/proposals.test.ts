import { mkdir, mkdtemp, readFile, readdir, rm, stat } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { describe, expect, it } from 'vitest';
import type { HaTools, ToolOutcome } from '../src/haTools.js';
import { ChangeDesk, DecisionError, PROPOSAL_TTL_MS, MAX_OPEN_PER_USER } from '../src/proposals.js';

interface Entity {
  state: string;
  attributes?: Record<string, unknown>;
}

/** Small Home Assistant behind the ha-mcp tool names the desk uses. */
function fakeHa(
  entities: Record<string, Entity>,
  configs: Record<string, { config: unknown; config_hash?: string; references?: unknown }> = {},
  mentions: Record<string, string[]> = {},
) {
  const calls: { tool: string; args: Record<string, unknown> }[] = [];
  let writeResult: ToolOutcome = { ok: true, data: { success: true, entity_id: 'x', extra: 'long dump' } };
  const tools: HaTools = {
    async call(tool, args) {
      calls.push({ tool, args });
      if (tool === 'ha_get_state') {
        const states: Record<string, unknown> = {};
        for (const e of args.entity_id as string[]) if (entities[e]) states[e] = { state: entities[e].state, attributes: entities[e].attributes ?? {} };
        return { ok: true, data: { data: { success: true, states } } };
      }
      if (tool === 'ha_config_get_automation' || tool === 'ha_config_get_script' || tool === 'ha_config_get_scene') {
        const key = String(args.entity_id ?? args.script_id ?? args.scene_id);
        const c = configs[key];
        return c
          ? { ok: true, data: { success: true, ...c } }
          : { ok: false, data: { success: false, error: { code: 'RESOURCE_NOT_FOUND', message: 'not found' } }, error: 'not found' };
      }
      if (tool === 'ha_search') {
        const q = String(args.query);
        return { ok: true, data: { success: true, automations: (mentions[q] ?? []).map((entity_id) => ({ entity_id })), partial: false, config_has_more: false } };
      }
      return writeResult;
    },
  };
  return {
    tools,
    calls,
    writes: () => calls.filter((c) => c.tool.startsWith('ha_call') || c.tool.startsWith('ha_config_set')),
    setWriteResult: (r: ToolOutcome) => {
      writeResult = r;
    },
  };
}

async function desk(ha: ReturnType<typeof fakeHa>, clock = { t: Date.UTC(2026, 11, 3, 8) }) {
  const dir = await mkdtemp(join(tmpdir(), 'desk-'));
  return { d: new ChangeDesk(ha.tools, dir, 'Europe/Berlin', () => clock.t), dir, clock };
}

const who = { userId: 'u-papa', user: 'Papa', sessionId: 's-1' };
const lightOn = { tool: 'ha_call_service', input: { domain: 'light', service: 'turn_on', entity_id: 'light.kueche' }, ...who };

describe('ChangeDesk', () => {
  it('stores a checked call with the state before, and changes nothing', async () => {
    const ha = fakeHa({ 'light.kueche': { state: 'off' } });
    const { d } = await desk(ha);
    const r = await d.propose(lightOn);
    expect(r.ok).toBe(true);
    expect(ha.writes()).toEqual([]);
    expect(d.forUser('u-papa')).toMatchObject([
      { title: 'light.turn_on: light.kueche', status: 'pending', before: { 'light.kueche': { state: 'off' } }, call: lightOn.input },
    ]);
    expect(d.forUser('u-mama')).toEqual([]);
  });

  it('refuses what the checks or the live state do not allow', async () => {
    const ha = fakeHa({ 'cover.garage': { state: 'closed', attributes: { device_class: 'garage' } } });
    const { d } = await desk(ha);
    expect(await d.propose({ ...lightOn, input: { domain: 'lock', service: 'unlock', entity_id: 'lock.tuer' } })).toMatchObject({ ok: false });
    expect(await d.propose(lightOn)).toMatchObject({ ok: false, reason: expect.stringMatching(/gibt es nicht/) });
    expect(await d.propose({ ...lightOn, input: { domain: 'cover', service: 'open_cover', entity_id: 'cover.garage' } })).toMatchObject({
      ok: false,
      reason: expect.stringMatching(/Garagentor/),
    });
  });

  it('lets the switch of the battery automation be proposed: it only sets the battery itself', async () => {
    // Home Assistant's own automation, shortened: off sets the command to 0, on starts it again
    const auto = {
      triggers: [{ trigger: 'state', entity_id: 'input_boolean.akku' }, { trigger: 'homeassistant', event: 'start' }],
      actions: [
        {
          choose: [
            {
              conditions: [{ condition: 'trigger', id: 'aus' }],
              sequence: [{ action: 'number.set_value', data: { value: 0 }, target: { entity_id: 'number.akku_sollwert' } }],
            },
            {
              conditions: [{ condition: 'numeric_state', entity_id: 'sensor.akku', above: 94 }],
              sequence: [{ action: 'number.set_value', data: { value: "{{ 0 - (states('input_number.akku_leistung') | int(300)) }}" }, target: { entity_id: 'number.akku_sollwert' } }],
            },
          ],
        },
      ],
    };
    const ha = fakeHa(
      { 'input_boolean.akku': { state: 'on' } },
      { 'automation.akku': { config: auto } },
      { 'input_boolean.akku': ['automation.akku'], 'number.akku_sollwert': ['automation.akku'] },
    );
    const { d } = await desk(ha);
    const r = await d.propose({ tool: 'ha_call_service', input: { domain: 'input_boolean', service: 'turn_off', entity_id: 'input_boolean.akku' }, ...who });
    expect(r).toMatchObject({ ok: true });
  });

  it('refuses scripts, automations and scenes that would reach a lock or a garage door', async () => {
    const ha = fakeHa(
      {
        'script.tuer': { state: 'off' },
        'script.licht': { state: 'off' },
        'script.unbekannt': { state: 'off' },
        'automation.garage': { state: 'off' },
        'scene.nacht': { state: 'unknown' },
        'cover.garage': { state: 'closed', attributes: { device_class: 'garage' } },
      },
      {
        'script.tuer': { config: { sequence: [{ action: 'lock.unlock', target: { entity_id: 'lock.haustuer' } }] } },
        'script.licht': { config: { sequence: [{ action: 'light.turn_on', target: { entity_id: 'light.flur' } }] } },
        'automation.garage': { config: { actions: [{ action: 'cover.open_cover', target: { entity_id: 'cover.garage' } }] }, config_hash: 'h' },
        'scene.nacht': { config: { entities: { 'lock.haustuer': { state: 'locked' } } } },
      },
    );
    const { d } = await desk(ha);
    const run = (domain: string, service: string, entity_id: string) => d.propose({ ...lightOn, input: { domain, service, entity_id } });
    expect(await run('script', 'turn_on', 'script.tuer')).toMatchObject({ ok: false, reason: expect.stringMatching(/lock.unlock/) });
    expect(await run('script', 'turn_on', 'script.unbekannt')).toMatchObject({ ok: false, reason: expect.stringMatching(/nicht prüfen/) });
    expect(await run('automation', 'trigger', 'automation.garage')).toMatchObject({ ok: false, reason: expect.stringMatching(/Garagentor/) });
    expect(await run('scene', 'turn_on', 'scene.nacht')).toMatchObject({ ok: false, reason: expect.stringMatching(/lock.haustuer/) });
    expect(await run('script', 'turn_off', 'script.tuer')).toMatchObject({ ok: true });
    expect(await run('script', 'turn_on', 'script.licht')).toMatchObject({ ok: true });
    const enable = { ...lightOn, tool: 'ha_config_set_automation', input: { entity_id: 'automation.garage', enabled: true } };
    expect(await d.propose(enable)).toMatchObject({ ok: false });
    const fresh = {
      ...lightOn,
      tool: 'ha_config_set_automation',
      input: { config: { alias: 'Auf', triggers: [], actions: [{ action: 'cover.open_cover', entity_id: 'cover.garage' }] } },
    };
    expect(await d.propose(fresh)).toMatchObject({ ok: false, reason: expect.stringMatching(/Garagentor/) });
  });

  it('runs an approved proposal exactly as proposed, after a backup', async () => {
    const ha = fakeHa({ 'light.kueche': { state: 'off' } });
    const { d, dir } = await desk(ha);
    const r = await d.propose({ ...lightOn, input: { ...lightOn.input, data: { brightness_pct: 40 } } });
    if (!r.ok) throw new Error(r.reason);
    const v = await d.approve(r.proposal.id, 'u-papa');
    expect(v.status).toBe('done');
    expect(ha.writes()).toEqual([{ tool: 'ha_call_service', args: { ...lightOn.input, data: { brightness_pct: 40 } } }]);
    const file = join(dir, 'changes', '2026-12-03', `${r.proposal.id}.json`);
    const backup = JSON.parse(await readFile(file, 'utf8'));
    expect(backup).toMatchObject({ user: 'Papa', tool: 'ha_call_service', before: { 'light.kueche': { state: 'off' } } });
    expect((await stat(file)).mode & 0o777).toBe(0o600);
    const log = (await readFile(join(dir, 'changes', 'log.jsonl'), 'utf8')).trim().split('\n').map((l) => JSON.parse(l));
    expect(log.map((l) => l.event)).toEqual(['proposed', 'done']);
    // the model hears it once, at the next question of this conversation
    expect(d.takeNews('s-1')[0]).toMatch(/freigegeben und ausgeführt/);
    expect(d.takeNews('s-1')).toEqual([]);
  });

  it('decides only once, only for the asker, only in time', async () => {
    const ha = fakeHa({ 'light.kueche': { state: 'off' } });
    const { d, clock } = await desk(ha);
    const a = await d.propose(lightOn);
    const b = await d.propose(lightOn);
    if (!a.ok || !b.ok) throw new Error('propose');
    await expect(d.approve(a.proposal.id, 'u-mama')).rejects.toMatchObject({ status: 404 });
    const first = d.approve(a.proposal.id, 'u-papa');
    // a double tap while the first one runs
    await expect(d.approve(a.proposal.id, 'u-papa')).rejects.toBeInstanceOf(DecisionError);
    await first;
    expect((await d.reject(b.proposal.id, 'u-papa')).status).toBe('rejected');
    await expect(d.approve(b.proposal.id, 'u-papa')).rejects.toMatchObject({ status: 409 });
    const c = await d.propose(lightOn);
    if (!c.ok) throw new Error('propose');
    clock.t += PROPOSAL_TTL_MS + 1;
    await expect(d.approve(c.proposal.id, 'u-papa')).rejects.toMatchObject({ status: 410 });
    expect(ha.writes()).toHaveLength(1);
  });

  it('limits open proposals per person', async () => {
    const ha = fakeHa({ 'light.kueche': { state: 'off' } });
    const { d } = await desk(ha);
    for (let i = 0; i < MAX_OPEN_PER_USER; i++) expect((await d.propose(lightOn)).ok).toBe(true);
    expect(await d.propose(lightOn)).toMatchObject({ ok: false, reason: expect.stringMatching(/zu viele/) });
  });

  it('stops when the automation changed since the proposal', async () => {
    const configs = { 'automation.abend': { config: { alias: 'Abend', triggers: [], actions: [] }, config_hash: 'h1' } };
    const ha = fakeHa({}, configs);
    const { d, dir } = await desk(ha);
    const input = { entity_id: 'automation.abend', config: { alias: 'Abend', triggers: [], actions: [] }, config_hash: 'h1' };
    const r = await d.propose({ ...lightOn, tool: 'ha_config_set_automation', input });
    if (!r.ok) throw new Error(r.reason);
    expect(r.proposal.before).toEqual(configs['automation.abend'].config);
    configs['automation.abend'].config_hash = 'h2';
    const v = await d.approve(r.proposal.id, 'u-papa');
    expect(v).toMatchObject({ status: 'failed', error: expect.stringMatching(/geändert/) });
    expect(ha.writes()).toEqual([]);
    expect(await readdir(join(dir, 'changes'))).toEqual(['log.jsonl']);
  });

  it('keeps a change that ran as done when writing its record fails afterwards', async () => {
    const ha = fakeHa({ 'light.kueche': { state: 'off' } });
    const dir = await mkdtemp(join(tmpdir(), 'desk-'));
    const clock = { t: Date.UTC(2026, 11, 3, 8) };
    const d = new ChangeDesk(ha.tools, dir, 'Europe/Berlin', () => clock.t, (line) => {
      if (line.startsWith('change done')) throw new Error('stdout closed');
    });
    const r = await d.propose(lightOn);
    if (!r.ok) throw new Error(r.reason);
    // the log file cannot be appended to: a folder stands in its way
    await rm(join(dir, 'changes', 'log.jsonl'));
    await mkdir(join(dir, 'changes', 'log.jsonl'));
    const v = await d.approve(r.proposal.id, 'u-papa');
    expect(v).toMatchObject({ status: 'done' });
    expect(v.error).toBeUndefined();
    expect(ha.writes()).toHaveLength(1);
    expect(d.forUser('u-papa')).toMatchObject([{ status: 'done' }]);
    expect(d.takeNews('s-1')).toEqual([expect.stringMatching(/freigegeben und ausgeführt/)]);
    await expect(d.approve(r.proposal.id, 'u-papa')).rejects.toMatchObject({ status: 409 });
  });

  it('reports a refusal of Home Assistant as failed', async () => {
    const ha = fakeHa({ 'light.kueche': { state: 'off' } });
    ha.setWriteResult({ ok: false, data: { success: false }, error: 'Service not found' });
    const { d } = await desk(ha);
    const r = await d.propose(lightOn);
    if (!r.ok) throw new Error(r.reason);
    expect(await d.approve(r.proposal.id, 'u-papa')).toMatchObject({ status: 'failed', error: 'Service not found' });
    expect(d.takeNews('s-1')[0]).toMatch(/nicht ausgeführt: Service not found/);
  });

  it('follows nested scripts, scenes and automations reached through switches and helpers', async () => {
    const ha = fakeHa(
      {
        'script.a': { state: 'off' },
        'input_boolean.zuhause': { state: 'off' },
        'switch.pumpe': { state: 'off' },
        'cover.garage': { state: 'closed', attributes: { device_class: 'garage' } },
        'cover.alle': { state: 'open', attributes: { entity_id: ['cover.wohnzimmer', 'cover.garage'] } },
        'cover.wohnzimmer': { state: 'open' },
      },
      {
        'script.a': { config: { sequence: [{ action: 'script.b' }] } },
        'script.b': { config: { sequence: [{ action: 'lock.unlock', target: { entity_id: 'lock.tuer' } }] } },
        'automation.garage_auf': { config: { triggers: [], actions: [{ action: 'cover.open_cover', target: { entity_id: 'cover.garage' } }] } },
        'automation.pool': { config: { triggers: [], actions: [{ action: 'notify.x', data: { message: 'an' } }] } },
      },
      { 'input_boolean.zuhause': ['automation.garage_auf'], 'switch.pumpe': ['automation.pool'] },
    );
    const { d } = await desk(ha);
    const run = (domain: string, service: string, entity_id: string) => d.propose({ ...lightOn, input: { domain, service, entity_id } });
    expect(await run('script', 'turn_on', 'script.a')).toMatchObject({ ok: false, reason: expect.stringMatching(/script.b.*lock.unlock|lock.unlock/) });
    expect(await run('input_boolean', 'turn_on', 'input_boolean.zuhause')).toMatchObject({ ok: false, reason: expect.stringMatching(/Garagentor/) });
    // an automation that only notifies may run
    expect(await run('switch', 'turn_on', 'switch.pumpe')).toMatchObject({ ok: true });
    // a cover group with a garage door in it
    expect(await run('cover', 'close_cover', 'cover.alle')).toMatchObject({ ok: false, reason: expect.stringMatching(/cover.garage/) });
    // a new script that calls a script that unlocks
    const fresh = { ...lightOn, tool: 'ha_config_set_script', input: { script_id: 'neu', config: { sequence: [{ action: 'script.b' }] } } };
    expect(await d.propose(fresh)).toMatchObject({ ok: false, reason: expect.stringMatching(/lock.unlock/) });
  });

  it('refuses when the search answers with records it cannot read, and survives cover groups in a circle', async () => {
    const ha = fakeHa({
      'switch.pumpe': { state: 'off' },
      'cover.a': { state: 'open', attributes: { entity_id: ['cover.b'] } },
      'cover.b': { state: 'open', attributes: { entity_id: ['cover.a'] } },
    });
    const inner = ha.tools.call;
    ha.tools.call = async (tool, args) =>
      tool === 'ha_search' ? { ok: true, data: { success: true, automations: [{ id: '123' }], partial: false, config_has_more: false } } : inner(tool, args);
    const { d } = await desk(ha);
    expect(await d.propose({ ...lightOn, input: { domain: 'switch', service: 'turn_on', entity_id: 'switch.pumpe' } })).toMatchObject({ ok: false, reason: expect.stringMatching(/nicht sicher/) });
    expect(await d.propose({ ...lightOn, input: { domain: 'cover', service: 'close_cover', entity_id: 'cover.a' } })).toMatchObject({ ok: true });
  });

  it('stores the call without empty defaults', async () => {
    const ha = fakeHa({ 'light.kueche': { state: 'off' } });
    const { d } = await desk(ha);
    const r = await d.propose({ ...lightOn, input: { ...lightOn.input, ws_command: '', verbose: false } });
    expect(r.ok && r.proposal.input).toEqual({ domain: 'light', service: 'turn_on', entity_id: 'light.kueche', verbose: false });
  });

  it('refuses to treat a failed read as a new automation, and an automation that appeared meanwhile', async () => {
    const configs: Record<string, { config: unknown; config_hash?: string }> = {};
    const ha = fakeHa({}, configs);
    const { d } = await desk(ha);
    const input = { entity_id: 'automation.neu', config: { alias: 'Neu', triggers: [], actions: [] } };
    const r = await d.propose({ ...lightOn, tool: 'ha_config_set_automation', input });
    if (!r.ok) throw new Error(r.reason);
    expect(r.proposal.before).toBeNull();
    configs['automation.neu'] = { config: { alias: 'Schon da', triggers: [], actions: [] }, config_hash: 'h' };
    expect(await d.approve(r.proposal.id, 'u-papa')).toMatchObject({ status: 'failed', error: expect.stringMatching(/geändert/) });
    expect(ha.writes()).toEqual([]);

    const broken: HaTools = {
      async call(tool) {
        if (tool === 'ha_config_get_automation') return { ok: false, data: { success: false, error: { code: 'TIMEOUT' } }, error: 'timeout' };
        return { ok: true, data: {} };
      },
    };
    const d2 = new ChangeDesk(broken, (await desk(ha)).dir, 'Europe/Berlin');
    expect(await d2.propose({ ...lightOn, tool: 'ha_config_set_automation', input })).toMatchObject({ ok: false, reason: expect.stringMatching(/ließ sich nicht lesen/) });
  });

  it('keeps the limit of open proposals also for parallel calls', async () => {
    const ha = fakeHa({ 'light.kueche': { state: 'off' } });
    const { d } = await desk(ha);
    const results = await Promise.all(Array.from({ length: MAX_OPEN_PER_USER + 3 }, () => d.propose(lightOn)));
    expect(results.filter((r) => r.ok)).toHaveLength(MAX_OPEN_PER_USER);
  });
});
