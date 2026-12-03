import { describe, expect, it } from 'vitest';
import { checkChange, describeChange, entityIdsIn, MAX_TARGETS, scanConfig, withoutDefaults } from '../src/changes.js';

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

  it('refuses python_transform, blueprint takeover, blocked and templated actions, unknown arguments', () => {
    expect(checkChange('ha_config_set_automation', { config, foo: false }).ok).toBe(false);
    expect(checkChange('ha_config_set_automation', { config, foo: null }).ok).toBe(true);
    expect(checkChange('ha_config_set_automation', { entity_id: 'automation.a', python_transform: 'x' }).ok).toBe(false);
    expect(checkChange('ha_config_set_automation', { entity_id: 'automation.a', take_control_of_blueprint: true }).ok).toBe(false);
    const lock = { ...config, actions: [{ action: 'lock.unlock', target: { entity_id: 'lock.haustuer' } }] };
    expect(checkChange('ha_config_set_automation', { config: lock })).toMatchObject({ ok: false, reason: expect.stringMatching(/lock.unlock/) });
    const titled = checkChange('ha_config_set_automation', { config, run_actions: true });
    expect(titled.ok && describeChange(titled.spec, { config, run_actions: true })).toBe('Automation „Licht aus“ anlegen (und sofort ausführen)');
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

describe('scanConfig: strict (configs the model writes)', () => {
  const acts = (...actions: unknown[]) => ({ alias: 'x', triggers: [{ trigger: 'time', at: '23:00' }], actions });
  const problems = (cfg: unknown) => scanConfig(cfg).problems;

  it('allows the switching services with fixed targets, also in nested blocks and the old form', () => {
    const cfg = {
      alias: 'x',
      trigger: [{ platform: 'state', entity_id: 'lock.haustuer', to: 'unlocked' }],
      condition: [{ condition: 'template', value_template: '{{ is_state("sun.sun", "below_horizon") }}' }],
      action: [
        { choose: [{ conditions: [], sequence: [{ action: 'light.turn_on', target: { entity_id: ['light.flur'] }, data: { brightness_pct: '{{ 40 }}' } }] }] },
        { service: 'cover.close_cover', entity_id: 'cover.a, cover.b' },
        { delay: '00:01:00' },
      ],
    };
    expect(scanConfig(cfg)).toEqual({ problems: [], covers: ['cover.a', 'cover.b'], refs: [], targets: ['light.flur', 'cover.a', 'cover.b'] });
  });

  it('refuses what the review found: device actions, scene.apply, case, templates, blueprints, events', () => {
    expect(problems(acts({ device_id: 'abc', domain: 'lock', entity_id: 'lock.front', type: 'unlock' }))).toHaveLength(1);
    expect(problems(acts({ action: 'scene.apply', data: { entities: { 'lock.front': 'unlocked' } } }))).toEqual(['scene.apply']);
    expect(problems(acts({ action: 'Lock.unlock', target: { entity_id: 'lock.front' } }))[0]).toMatch(/Schreibweise/);
    expect(problems(acts({ service_template: 'lock.unlock' }))).toContain('service_template');
    expect(problems({ alias: 'x', use_blueprint: { path: 'a.yaml', input: {} } })).toEqual(['Blueprint']);
    expect(problems(acts({ event: 'open_garage' }))).toEqual(['Ereignis senden']);
    expect(problems(acts({ action: 'notify.mobile_app', data: { message: '{{ states("sensor.x") }}' } }))).toEqual(['notify.mobile_app']);
    expect(problems(acts({ action: 'conversation.process', data: { text: 'öffne das Garagentor' } }))).toEqual(['conversation.process']);
  });

  it('needs literal targets of the action domain', () => {
    expect(problems(acts({ action: 'cover.open_cover', target: { area_id: 'garage' } }))).toHaveLength(1);
    expect(problems(acts({ action: 'cover.open_cover', target: { device_id: 'x' } }))).toHaveLength(1);
    expect(problems(acts({ action: 'cover.open_cover', entity_id: 'all' }))).toHaveLength(1);
    expect(problems(acts({ action: 'cover.open_cover', target: { entity_id: "{{ 'cover.garage' }}" } }))).toHaveLength(1);
    expect(problems(acts({ action: 'light.turn_on', target: { entity_id: 'switch.x' } }))).toHaveLength(1);
    expect(problems(acts({ action: 'light.turn_on' }))).toEqual(['light.turn_on ohne entity_id']);
  });

  it('refuses targets hidden in data_template or a data template, and device actions with trigger keys', () => {
    expect(problems(acts({ action: 'cover.open_cover', entity_id: 'cover.a', data_template: { area_id: 'garage' } }))).toHaveLength(1);
    expect(problems(acts({ action: 'cover.open_cover', entity_id: 'cover.a', data: "{{ {'area_id': 'garage'} }}" }))).toHaveLength(1);
    expect(problems(acts({ platform: 'device', device_id: 'abc', domain: 'lock', entity_id: 'lock.front', type: 'unlock' }))).toHaveLength(1);
    expect(problems(acts({ trigger: 'device', device_id: 'abc', domain: 'lock', entity_id: 'lock.front', type: 'unlock' }))).toHaveLength(1);
  });

  it('lists scripts, scenes and automations it runs', () => {
    const cfg = acts(
      { action: 'script.unlock_front_door' },
      { action: 'script.turn_on', target: { entity_id: 'script.b' } },
      { scene: 'scene.abend' },
      { action: 'automation.trigger', target: { entity_id: 'automation.c' } },
      { action: 'script.turn_off', target: { entity_id: 'script.d' } },
    );
    expect(scanConfig(cfg).refs).toEqual(['script.unlock_front_door', 'script.b', 'scene.abend', 'automation.c']);
  });
});

describe('scanConfig: reach (stored configs that would run)', () => {
  const reach = (...actions: unknown[]) => scanConfig({ sequence: actions }, 'reach');

  it('lets ordinary actions through, also those the chat may not write', () => {
    expect(reach({ action: 'notify.mobile_app', data: { message: 'hi' } }, { action: 'light.turn_on', target: { area_id: 'kueche' } }).problems).toEqual([]);
  });

  it('refuses locks, the alarm, the system, Assist and untraceable cover targets', () => {
    expect(reach({ action: 'lock.unlock', target: { entity_id: 'lock.a' } }).problems).toEqual(['lock.unlock']);
    expect(reach({ action: 'homeassistant.turn_on', target: { entity_id: 'lock.a' } }).problems).toEqual(['lock.a']);
    expect(reach({ action: 'homeassistant.restart' }).problems).toEqual(['homeassistant.restart']);
    expect(reach({ action: 'conversation.process', data: { text: 'x' } }).problems).toEqual(['conversation.process']);
    expect(reach({ action: 'scene.apply', data: { entities: { 'alarm_control_panel.home': 'disarmed' } } }).problems).toEqual(['alarm_control_panel.home']);
    expect(reach({ action: 'cover.open_cover', target: { area_id: 'garage' } }).problems).toHaveLength(1);
    expect(reach({ device_id: 'x', domain: 'cover', type: 'open' }).problems).toHaveLength(1);
    expect(reach({ action: 'cover.open_cover', target: { entity_id: 'cover.g' } })).toMatchObject({ problems: [], covers: ['cover.g'] });
  });

  it('closes the gaps of the second review: data_template, trigger domains, actions behind trigger keys', () => {
    expect(reach({ action: 'cover.open_cover', entity_id: 'cover.a', data_template: { area_id: 'garage' } }).problems).toHaveLength(1);
    expect(reach({ action: 'homeassistant.turn_on', data: "{{ {'area_id': 'garage'} }}" }).problems).toHaveLength(1);
    expect(reach({ action: 'switch.turn_on', target: { area_id: 'keller' } }).problems).toHaveLength(1);
    expect(reach({ action: 'input_boolean.turn_on', target: { label_id: 'x' } }).problems).toHaveLength(1);
    expect(reach({ platform: 'device', device_id: 'abc', domain: 'lock', type: 'unlock', entity_id: 'x' }).problems).toHaveLength(1);
    // device triggers and conditions on a lock are fine: they only read it
    const auto = {
      triggers: [{ trigger: 'device', device_id: 'abc', domain: 'lock', type: 'unlocked', entity_id: 'x' }],
      conditions: [{ condition: 'device', device_id: 'abc', domain: 'lock', type: 'is_locked', entity_id: 'x' }],
      actions: [
        { if: [{ condition: 'device', device_id: 'abc', domain: 'lock', type: 'is_unlocked', entity_id: 'x' }], then: [{ action: 'light.turn_on', target: { entity_id: 'light.flur' } }] },
        { wait_for_trigger: [{ platform: 'device', device_id: 'abc', domain: 'lock', type: 'locked', entity_id: 'x' }] },
      ],
    };
    expect(scanConfig(auto, 'reach').problems).toEqual([]);
  });

  it('finds entity ids in blueprint inputs', () => {
    expect(entityIdsIn({ a: ['climate.x'], b: { c: 'lock.y, cover.z' }, d: 21 }).sort()).toEqual(['climate.x', 'cover.z', 'lock.y']);
  });
});

describe('withoutDefaults', () => {
  it('drops other arguments that only hold an empty default, and keeps the rest', () => {
    const input = { entity_id: 'automation.a', enabled: false, take_control_of_blueprint: false, python_transform: '', abort: null, wait: true };
    expect(withoutDefaults('ha_config_set_automation', input)).toEqual({ entity_id: 'automation.a', enabled: false, wait: true });
    expect(withoutDefaults('ha_config_set_automation', { ...input, take_control_of_blueprint: true })).toMatchObject({ take_control_of_blueprint: true });
  });
});

describe('describeChange', () => {
  it('names switching an automation on together with its new config', () => {
    const input = { entity_id: 'automation.a', config: { alias: 'Flur', triggers: [], actions: [] }, enabled: true };
    const r = checkChange('ha_config_set_automation', input);
    expect(r.ok && describeChange(r.spec, input)).toBe('Automation „Flur“ ändern (eingeschaltet)');
  });

  it('writes a German title', () => {
    const input = { entity_id: 'automation.a', enabled: true, run_actions: true };
    const r = checkChange('ha_config_set_automation', input);
    expect(r.ok && describeChange(r.spec, input)).toBe('Automation automation.a: einschalten und jetzt ausführen');
  });
});
