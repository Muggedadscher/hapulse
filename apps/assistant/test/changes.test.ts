import { describe, expect, it } from 'vitest';
import { blockedActions, checkChange, coverTargets, describeChange, MAX_TARGETS } from '../src/changes.js';

const svc = (over: Record<string, unknown> = {}) => ({ domain: 'light', service: 'turn_on', entity_id: 'light.kueche', ...over });

describe('checkChange: services', () => {
  it('accepts an allowed service on named entities of its own domain', () => {
    expect(checkChange('ha_call_service', svc({ data: { brightness_pct: 50 }, wait: true }))).toEqual({
      ok: true,
      spec: { kind: 'service', domain: 'light', service: 'turn_on', entities: ['light.kueche'] },
    });
    const r = checkChange('ha_call_service', svc({ entity_id: 'light.a, light.b,light.a' }));
    expect(r.ok && r.spec.kind === 'service' && r.spec.entities).toEqual(['light.a', 'light.b']);
  });

  it('refuses locks, alarms, buttons, the system and unknown services', () => {
    for (const [domain, service] of [
      ['lock', 'unlock'],
      ['alarm_control_panel', 'alarm_disarm'],
      ['button', 'press'],
      ['homeassistant', 'restart'],
      ['light', 'delete'],
    ]) {
      expect(checkChange('ha_call_service', svc({ domain, service, entity_id: `${domain}.x` })).ok).toBe(false);
    }
  });

  it('needs explicit entities of the same domain and no targets in data', () => {
    expect(checkChange('ha_call_service', svc({ entity_id: undefined })).ok).toBe(false);
    expect(checkChange('ha_call_service', svc({ entity_id: 'switch.pumpe' })).ok).toBe(false);
    expect(checkChange('ha_call_service', svc({ entity_id: 'light.*' })).ok).toBe(false);
    expect(checkChange('ha_call_service', svc({ data: { area_id: 'kueche' } })).ok).toBe(false);
    expect(checkChange('ha_call_service', svc({ data: { entity_id: 'light.flur' } })).ok).toBe(false);
    const many = Array.from({ length: MAX_TARGETS + 1 }, (_, i) => `light.l${i}`).join(',');
    expect(checkChange('ha_call_service', svc({ entity_id: many })).ok).toBe(false);
  });

  it('refuses templates, WebSocket commands and unknown arguments', () => {
    expect(checkChange('ha_call_service', svc({ data: { brightness: '{{ 3 }}' } })).ok).toBe(false);
    expect(checkChange('ha_call_service', svc({ ws_command: 'config/x' })).ok).toBe(false);
    expect(checkChange('ha_call_service', svc({ target: { area_id: 'x' } })).ok).toBe(false);
  });

  it('refuses tools it does not know', () => {
    expect(checkChange('ha_config_remove_automation', { identifier: 'automation.x' }).ok).toBe(false);
  });
});

describe('checkChange: automations, scripts, helpers', () => {
  const config = { alias: 'Licht aus', triggers: [{ trigger: 'time', at: '23:00' }], actions: [{ action: 'light.turn_off', target: { entity_id: 'light.flur' } }] };

  it('accepts a full automation config and a switch', () => {
    expect(checkChange('ha_config_set_automation', { config })).toEqual({ ok: true, spec: { kind: 'automation', target: null, mode: 'config' } });
    expect(checkChange('ha_config_set_automation', { entity_id: 'automation.a', enabled: false })).toEqual({
      ok: true,
      spec: { kind: 'automation', target: 'automation.a', mode: 'switch' },
    });
  });

  it('refuses python_transform, blueprint takeover, blocked and templated actions', () => {
    expect(checkChange('ha_config_set_automation', { entity_id: 'automation.a', python_transform: 'x' }).ok).toBe(false);
    expect(checkChange('ha_config_set_automation', { entity_id: 'automation.a', take_control_of_blueprint: true }).ok).toBe(false);
    const lock = { ...config, actions: [{ action: 'lock.unlock', target: { entity_id: 'lock.haustuer' } }] };
    expect(checkChange('ha_config_set_automation', { config: lock })).toMatchObject({ ok: false, reason: expect.stringMatching(/lock.unlock/) });
    const old = { ...config, action: [{ service: 'homeassistant.restart' }] };
    expect(checkChange('ha_config_set_automation', { config: old }).ok).toBe(false);
    const tpl = { ...config, actions: [{ action: '{{ "lock" }}.unlock' }] };
    expect(checkChange('ha_config_set_script', { script_id: 's', config: tpl }).ok).toBe(false);
  });

  it('keeps config change and script run apart', () => {
    expect(checkChange('ha_config_set_script', { script_id: 's', config, run: 'start' }).ok).toBe(false);
    expect(checkChange('ha_config_set_script', { script_id: 's', run: 'start' })).toEqual({ ok: true, spec: { kind: 'script', target: 's', mode: 'run' } });
    expect(checkChange('ha_config_set_script', { script_id: 's', run: 'start', variables: { x: '{{ 1 }}' } }).ok).toBe(false);
  });

  it('allows only simple helper types without a config flow', () => {
    expect(checkChange('ha_config_set_helper', { helper_type: 'input_boolean', action: 'create', name: 'Urlaub' })).toEqual({
      ok: true,
      spec: { kind: 'helper', helperType: 'input_boolean', target: null },
    });
    expect(checkChange('ha_config_set_helper', { helper_type: 'template', action: 'create', name: 'x' }).ok).toBe(false);
    expect(checkChange('ha_config_set_helper', { helper_type: 'input_boolean', flow_id: 'abc' }).ok).toBe(false);
    expect(checkChange('ha_config_set_helper', { helper_type: 'input_boolean', action: 'update' }).ok).toBe(false);
  });
});

describe('config inspection', () => {
  it('finds blocked actions at any depth', () => {
    const cfg = { actions: [{ choose: [{ sequence: [{ action: 'alarm_control_panel.alarm_disarm' }] }] }, { service: 'light.turn_on' }] };
    expect(blockedActions(cfg)).toEqual(['alarm_control_panel.alarm_disarm']);
  });

  it('collects covers that actions move, not covers in triggers', () => {
    const cfg = {
      triggers: [{ trigger: 'state', entity_id: 'cover.garage' }],
      actions: [
        { action: 'cover.open_cover', target: { entity_id: ['cover.wohnzimmer', 'cover.garage2'] } },
        { action: 'cover.close_cover', entity_id: 'cover.a, cover.b' },
        { action: 'light.turn_on', target: { entity_id: 'light.x' } },
      ],
    };
    expect(coverTargets(cfg).sort()).toEqual(['cover.a', 'cover.b', 'cover.garage2', 'cover.wohnzimmer']);
  });
});

describe('describeChange', () => {
  it('writes a German title', () => {
    const input = { entity_id: 'automation.a', enabled: true, run_actions: true };
    const r = checkChange('ha_config_set_automation', input);
    expect(r.ok && describeChange(r.spec, input)).toBe('Automation automation.a: einschalten und jetzt ausführen');
  });
});
