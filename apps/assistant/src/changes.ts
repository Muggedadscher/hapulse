// Stage 3: which changes the assistant may PROPOSE, checked by the service and never by the model.
//
// The model sees four changing ha-mcp tools. Every call to one of them stops in `canUseTool` (agent.ts), is checked
// here and, if it passes, stored unchanged as a proposal that a person approves in the chat (proposals.ts). The
// service then runs exactly that stored call. Anything this file does not know is refused: unknown arguments, modes
// that cannot be reviewed on a card (Python transforms, taking control of a blueprint, helper flows), services outside
// the list, and calls on locks, alarm panels, garage doors or the system. No tool can delete anything.

import { MAX_MESSAGE, MESSAGE_TOOL } from './message.js';

/** The changing ha-mcp tools the model may call (as proposals). */
export const WRITE_TOOLS = ['ha_call_service', 'ha_config_set_automation', 'ha_config_set_script', 'ha_config_set_helper'] as const;
export type WriteTool = (typeof WRITE_TOOLS)[number];

/** Everything that can become a proposal: a change in Home Assistant or a message to Jannick (message.ts). */
export type ProposalTool = WriteTool | typeof MESSAGE_TOOL;

export const isWriteTool = (name: string): name is WriteTool => (WRITE_TOOLS as readonly string[]).includes(name);

/** Services a proposal may call, per domain. Every target entity must belong to the same domain. */
export const SERVICES: Readonly<Record<string, readonly string[]>> = {
  light: ['turn_on', 'turn_off', 'toggle'],
  switch: ['turn_on', 'turn_off', 'toggle'],
  fan: ['turn_on', 'turn_off', 'toggle', 'set_percentage', 'set_preset_mode', 'oscillate', 'set_direction'],
  climate: ['turn_on', 'turn_off', 'set_temperature', 'set_hvac_mode', 'set_preset_mode', 'set_fan_mode', 'set_humidity', 'set_swing_mode'],
  cover: [
    'open_cover',
    'close_cover',
    'stop_cover',
    'set_cover_position',
    'open_cover_tilt',
    'close_cover_tilt',
    'stop_cover_tilt',
    'set_cover_tilt_position',
  ],
  humidifier: ['turn_on', 'turn_off', 'set_humidity', 'set_mode'],
  water_heater: ['turn_on', 'turn_off', 'set_temperature', 'set_operation_mode'],
  media_player: [
    'turn_on',
    'turn_off',
    'media_play',
    'media_pause',
    'media_stop',
    'media_next_track',
    'media_previous_track',
    'volume_set',
    'volume_mute',
    'select_source',
  ],
  input_boolean: ['turn_on', 'turn_off', 'toggle'],
  input_number: ['set_value', 'increment', 'decrement'],
  input_select: ['select_option', 'select_next', 'select_previous'],
  input_datetime: ['set_datetime'],
  input_text: ['set_value'],
  input_button: ['press'],
  number: ['set_value'],
  select: ['select_option'],
  counter: ['increment', 'decrement', 'reset', 'set_value'],
  timer: ['start', 'pause', 'cancel', 'finish'],
  scene: ['turn_on'],
  script: ['turn_on', 'turn_off'],
  automation: ['turn_on', 'turn_off', 'trigger'],
};

/** Device classes of `cover` that stay out of the chat (like locks): checked against the live state. */
export const BLOCKED_COVER_CLASSES = ['garage', 'gate'];

/** Simple helper types (one form, no config flow). */
export const HELPER_TYPES = [
  'input_boolean',
  'input_button',
  'input_number',
  'input_select',
  'input_text',
  'input_datetime',
  'counter',
  'timer',
  'schedule',
];

/** Largest automation or script config (JSON characters); a card has to stay reviewable. */
export const MAX_CONFIG_CHARS = 20_000;
/** Most entities one service call may target. */
export const MAX_TARGETS = 20;

/** What the service knows about a checked change: kind and the object it touches. */
export type ChangeSpec =
  | { kind: 'service'; domain: string; service: string; entities: string[] }
  | { kind: 'automation'; target: string | null; mode: 'config' | 'switch' }
  | { kind: 'script'; target: string; mode: 'config' | 'run' }
  | { kind: 'helper'; helperType: string; target: string | null }
  | { kind: 'message'; text: string };

export type CheckResult = { ok: true; spec: ChangeSpec } | { ok: false; reason: string };

const ENTITY_RE = /^[a-z_][a-z0-9_]*\.[a-z0-9_]+$/;
/** Arguments that only steer the ha-mcp response or its best-practice check; allowed on every tool. */
const HARMLESS = ['wait', 'BestPracticeKey', 'MandatoryBPS', 'category'];

const set = (v: unknown): boolean => v !== undefined && v !== null && v !== false && v !== '';
const isObject = (v: unknown): v is Record<string, unknown> => typeof v === 'object' && v !== null && !Array.isArray(v);

/** Arguments each write tool may carry; anything else is refused unless it holds an empty default. */
const ALLOWED: Record<string, string[]> = {
  ha_call_service: ['domain', 'service', 'entity_id', 'data', 'return_response', 'result_fields', 'result_attribute_keys', 'verbose'],
  ha_config_set_automation: ['entity_id', 'config', 'config_hash', 'enabled', 'run_actions'],
  ha_config_set_script: ['script_id', 'config', 'config_hash', 'run', 'variables'],
  [MESSAGE_TOOL]: ['text'],
  ha_config_set_helper: ['helper_type', 'helper_id', 'action', 'name', 'config', 'icon', 'area_id', 'labels'],
};

/**
 * The call without other arguments that only hold an empty default (`false`, `''`, `null`, such as
 * `take_control_of_blueprint: false`). They do nothing, so they are dropped instead of refused, and the approved call
 * carries only what was checked.
 */
export function withoutDefaults(tool: string, input: Record<string, unknown>): Record<string, unknown> {
  const allowed = ALLOWED[tool] ?? [];
  const out: Record<string, unknown> = {};
  for (const [k, v] of Object.entries(input)) {
    if (!allowed.includes(k) && !HARMLESS.includes(k) && !set(v)) continue;
    out[k] = v;
  }
  return out;
}

/** Unknown arguments with any value but null (a `false` would still go to ha-mcp with the approved call). */
function unknownKeys(input: Record<string, unknown>, tool: string): string[] {
  const allowed = ALLOWED[tool] ?? [];
  return Object.keys(input).filter((k) => !allowed.includes(k) && !HARMLESS.includes(k) && input[k] !== null && input[k] !== undefined);
}

const no = (reason: string): CheckResult => ({ ok: false, reason });

/** Checks one proposed call. The reason goes back to the model, so it can say what is not possible. */
export function checkChange(tool: string, input: Record<string, unknown>): CheckResult {
  switch (tool) {
    case 'ha_call_service':
      return checkService(input);
    case 'ha_config_set_automation':
      return checkAutomation(input);
    case 'ha_config_set_script':
      return checkScript(input);
    case 'ha_config_set_helper':
      return checkHelper(input);
    case MESSAGE_TOOL:
      return checkMessage(input);
    default:
      return no('Dieses Werkzeug ist im Familien-Chat nicht freigegeben.');
  }
}

function checkMessage(input: Record<string, unknown>): CheckResult {
  const extra = Object.keys(input).filter((k) => k !== 'text');
  if (extra.length) return no(`Nicht erlaubte Angaben: ${extra.join(', ')}. Der Empfänger ist immer Jannick.`);
  const text = typeof input.text === 'string' ? input.text.trim() : '';
  if (!text) return no('Der Text der Nachricht fehlt.');
  if ([...text].length > MAX_MESSAGE) return no(`Die Nachricht ist zu lang (höchstens ${MAX_MESSAGE} Zeichen). Bitte kürzer fassen.`);
  return { ok: true, spec: { kind: 'message', text } };
}

function checkService(input: Record<string, unknown>): CheckResult {
  const extra = unknownKeys(input, 'ha_call_service');
  if (set(input.ws_command)) return no('WebSocket-Befehle sind im Familien-Chat gesperrt.');
  if (extra.length) return no(`Nicht erlaubte Angaben: ${extra.join(', ')}.`);
  const domain = typeof input.domain === 'string' ? input.domain : '';
  const service = typeof input.service === 'string' ? input.service : '';
  const allowed = SERVICES[domain];
  if (!allowed) return no(`Der Bereich „${domain || '?'}“ darf über den Chat nicht geschaltet werden.`);
  if (!allowed.includes(service)) return no(`„${domain}.${service || '?'}“ ist im Familien-Chat nicht freigegeben.`);
  const raw = typeof input.entity_id === 'string' ? input.entity_id : '';
  const entities = [...new Set(raw.split(',').map((s) => s.trim()).filter(Boolean))];
  if (!entities.length) return no('Jede Schaltung braucht ausdrücklich genannte Entitäten (entity_id).');
  if (entities.length > MAX_TARGETS) return no(`Höchstens ${MAX_TARGETS} Entitäten auf einmal.`);
  for (const e of entities) {
    if (!ENTITY_RE.test(e)) return no(`Ungültige Entität „${e}“.`);
    if (e.split('.')[0] !== domain) return no(`„${e}“ gehört nicht zum Bereich ${domain}.`);
  }
  if (input.data !== undefined && input.data !== null) {
    if (!isObject(input.data)) return no('„data“ muss ein Objekt sein.');
    // targets only through entity_id, so the card shows every entity the call touches
    for (const k of ['entity_id', 'device_id', 'area_id', 'floor_id', 'label_id', 'target']) {
      if (k in input.data) return no(`Ziele nur über entity_id angeben, nicht über data.${k}.`);
    }
    if (hasTemplate(input.data)) return no('Vorlagen ({{ … }}) sind in einer direkten Schaltung nicht erlaubt.');
  }
  return { ok: true, spec: { kind: 'service', domain, service, entities } };
}

function checkAutomation(input: Record<string, unknown>): CheckResult {
  if (set(input.python_transform)) return no('Python-Umformungen sind gesperrt: bitte die ganze Konfiguration (config) schicken.');
  if (set(input.take_control_of_blueprint)) return no('Eine Automation vom Blueprint zu lösen ist im Familien-Chat gesperrt.');
  const extra = unknownKeys(input, 'ha_config_set_automation');
  if (extra.length) return no(`Nicht erlaubte Angaben: ${extra.join(', ')}.`);
  const target = typeof input.entity_id === 'string' && input.entity_id ? input.entity_id : null;
  if (input.config !== undefined && input.config !== null) {
    const bad = checkConfig(input.config);
    if (bad) return no(bad);
    return { ok: true, spec: { kind: 'automation', target, mode: 'config' } };
  }
  if (!target) return no('Ohne Konfiguration braucht es die entity_id der Automation.');
  if (typeof input.enabled !== 'boolean' && input.run_actions !== true) return no('Es fehlt, was geändert werden soll.');
  return { ok: true, spec: { kind: 'automation', target, mode: 'switch' } };
}

function checkScript(input: Record<string, unknown>): CheckResult {
  if (set(input.python_transform)) return no('Python-Umformungen sind gesperrt: bitte die ganze Konfiguration (config) schicken.');
  if (set(input.take_control_of_blueprint)) return no('Ein Skript vom Blueprint zu lösen ist im Familien-Chat gesperrt.');
  const extra = unknownKeys(input, 'ha_config_set_script');
  if (extra.length) return no(`Nicht erlaubte Angaben: ${extra.join(', ')}.`);
  const target = typeof input.script_id === 'string' ? input.script_id : '';
  if (!target) return no('Es fehlt die script_id.');
  const hasConfig = input.config !== undefined && input.config !== null;
  if (hasConfig && set(input.run)) return no('Konfiguration ändern und Skript starten bitte als zwei Vorschläge.');
  if (hasConfig) {
    const bad = checkConfig(input.config);
    if (bad) return no(bad);
    return { ok: true, spec: { kind: 'script', target, mode: 'config' } };
  }
  if (input.run !== 'start' && input.run !== 'stop') return no('Es fehlt, was geändert werden soll.');
  if (input.variables !== undefined && input.variables !== null && hasTemplate(input.variables)) {
    return no('Vorlagen ({{ … }}) sind in Skript-Variablen nicht erlaubt.');
  }
  return { ok: true, spec: { kind: 'script', target, mode: 'run' } };
}

function checkHelper(input: Record<string, unknown>): CheckResult {
  const type = typeof input.helper_type === 'string' ? input.helper_type : '';
  if (!HELPER_TYPES.includes(type)) return no(`Helfer der Art „${type || '?'}“ kann der Chat nicht anlegen oder ändern.`);
  for (const k of ['flow_id', 'menu_choice', 'abort', 'entry_id', 'subentry_id', 'subentry_type']) {
    if (set(input[k])) return no('Mehrstufige Helfer-Einrichtungen sind im Familien-Chat gesperrt.');
  }
  const extra = unknownKeys(input, 'ha_config_set_helper');
  if (extra.length) return no(`Nicht erlaubte Angaben: ${extra.join(', ')}.`);
  if (input.config !== undefined && input.config !== null) {
    if (!isObject(input.config)) return no('„config“ muss ein Objekt sein.');
    if (hasTemplate(input.config)) return no('Vorlagen ({{ … }}) sind in einfachen Helfern nicht erlaubt.');
  }
  const target = typeof input.helper_id === 'string' && input.helper_id ? input.helper_id : null;
  if (input.action === 'update' && !target) return no('Zum Ändern braucht es die helper_id.');
  if (input.action === 'create' && target) return no('Beim Anlegen keine helper_id angeben.');
  return { ok: true, spec: { kind: 'helper', helperType: type, target } };
}

/** Domains a scene may not set, and entities a blueprint may not name: the chat cannot unlock or disarm. */
export const NEVER_DOMAINS = ['lock', 'alarm_control_panel'];

/** Domains whose entities typically trigger automations; changing them is checked against those automations. */
export const TRIGGER_DOMAINS = ['switch', 'input_boolean', 'input_button', 'input_select', 'input_number', 'input_datetime', 'input_text', 'counter', 'timer', 'select', 'number'];

/** What a config does, as far as the service can tell from its text. */
export interface ConfigScan {
  /** Reasons the config may not be written or run. */
  problems: string[];
  /** Covers its actions move (to check for garage doors against the live state). */
  covers: string[];
  /** Scripts, scenes and automations it runs or switches on (to check in turn). */
  refs: string[];
  /** All entities its actions target (literal ids). */
  targets: string[];
}

/**
 * `strict`: a config the model wrote. Allow-list: every action is one of `SERVICES` with literal `entity_id` targets
 * of its own domain. `reach`: a config that is already stored in Home Assistant and would now run (script started,
 * automation switched on or triggered, scene). Anything may stay in it except what reaches locks, the alarm, garage
 * doors or the system, or what the service cannot follow.
 */
export type ScanMode = 'strict' | 'reach';

const TARGET_KEYS = ['device_id', 'area_id', 'floor_id', 'label_id'];
/** Keys whose values are triggers or conditions, never actions (wherever they sit). */
const NOT_ACTIONS = ['trigger', 'triggers', 'condition', 'conditions', 'if', 'while', 'until', 'wait_for_trigger'];
/** reach: actions that could do anything, or ask something else to (Assist), are refused outright. */
const REACH_BLOCKED = ['hassio', 'backup', 'update', 'shell_command', 'rest_command', 'python_script', 'pyscript', 'conversation', 'recorder', 'mqtt', 'zha', 'zwave_js'];
/** reach: domains whose actions need literal targets, so the service can see which entities they touch. */
const REACH_TARGETED = ['cover', 'homeassistant', 'scene', 'script', 'automation', ...TRIGGER_DOMAINS];

/** Reads an automation or script config. Templates in data values and conditions stay allowed in both modes. */
export function scanConfig(config: unknown, mode: ScanMode = 'strict'): ConfigScan {
  const scan: ConfigScan = { problems: [], covers: [], refs: [], targets: [] };
  walk(config, scan, mode, true);
  const uniq = (a: string[]) => [...new Set(a)];
  return { problems: uniq(scan.problems), covers: uniq(scan.covers), refs: uniq(scan.refs), targets: uniq(scan.targets) };
}

/**
 * `inActions`: the node sits where Home Assistant reads actions. Like Home Assistant, the place decides, not keys such
 * as `platform`: a device action with an extra `platform` key is still a device action. A `condition` step is a
 * condition.
 */
function walk(node: unknown, scan: ConfigScan, mode: ScanMode, inActions: boolean): void {
  if (Array.isArray(node)) {
    for (const v of node) walk(v, scan, mode, inActions);
    return;
  }
  if (!isObject(node)) return;
  const isAction = inActions && !('condition' in node);
  if ('use_blueprint' in node) scan.problems.push('Blueprint');
  for (const k of Object.keys(node)) if (/^(service|action|script|scene)_template$/.test(k)) scan.problems.push(k);
  if (isAction && typeof node.device_id === 'string' && typeof node.domain === 'string' && 'type' in node) {
    const d = node.domain;
    if (mode === 'strict' || NEVER_DOMAINS.includes(d) || d === 'cover') scan.problems.push(`Geräte-Aktion ${d}.${String(node.type)}`);
  }
  if (isAction && mode === 'strict' && typeof node.event === 'string') scan.problems.push('Ereignis senden');
  if (isAction && typeof node.scene === 'string') addTargets(scan, 'scene', 'turn_on', [node.scene]);
  const raw = typeof node.action === 'string' ? node.action : typeof node.service === 'string' ? node.service : null;
  if (isAction && raw !== null) checkAction(node, raw, scan, mode);
  // the old top-level `action: [...]` of an automation is a list of actions, walked below
  else if (isAction && [node.action, node.service].some((v) => v !== undefined && !Array.isArray(v))) scan.problems.push('Aktion ohne festen Namen');
  for (const [k, v] of Object.entries(node)) walk(v, scan, mode, inActions && !NOT_ACTIONS.includes(k));
}

/** Literal entity ids of an action, or null when a target is not literal (device, area, template, `all`, …). */
function actionEntities(node: Record<string, unknown>): string[] | null {
  // `data_template` and a `data` written as one template can carry any target, Home Assistant merges them in
  if (node.data_template !== undefined && node.data_template !== null) return null;
  if (node.data !== undefined && node.data !== null && !isObject(node.data)) return null;
  const data = isObject(node.data) ? node.data : {};
  const target = isObject(node.target) ? node.target : {};
  if ('target' in node && !isObject(node.target)) return null;
  for (const where of [node, data, target]) for (const k of TARGET_KEYS) if (k in where) return null;
  const out: string[] = [];
  for (const v of [node.entity_id, data.entity_id, target.entity_id]) {
    if (v === undefined) continue;
    const list = typeof v === 'string' ? v.split(',') : Array.isArray(v) ? v : [v];
    for (const e of list) {
      if (typeof e !== 'string' || !ENTITY_RE.test(e.trim())) return null;
      out.push(e.trim());
    }
  }
  return out;
}

function checkAction(node: Record<string, unknown>, raw: string, scan: ConfigScan, mode: ScanMode): void {
  const name = raw.trim();
  if (name !== name.toLowerCase() || /[{%]/.test(name)) return void scan.problems.push(`${name} (Schreibweise oder Vorlage)`);
  const [domain = '', service = ''] = name.split('.');
  // `action: script.morning` runs that script directly
  if (domain === 'script' && !(SERVICES.script ?? []).includes(service) && service !== 'reload' && /^[a-z0-9_]+$/.test(service)) {
    scan.refs.push(`script.${service}`);
    return;
  }
  const entities = actionEntities(node);
  if (mode === 'strict') {
    if (!(SERVICES[domain] ?? []).includes(service)) return void scan.problems.push(name);
    if (entities === null) return void scan.problems.push(`${name}: Ziele nur als feste entity_id`);
    if (!entities.length) return void scan.problems.push(`${name} ohne entity_id`);
    const foreign = entities.find((e) => e.split('.')[0] !== domain);
    if (foreign) return void scan.problems.push(`${name} mit ${foreign}`);
  } else {
    if (NEVER_DOMAINS.includes(domain) || REACH_BLOCKED.includes(domain)) return void scan.problems.push(name);
    if (domain === 'homeassistant' && !['turn_on', 'turn_off', 'toggle', 'update_entity'].includes(service)) return void scan.problems.push(name);
    // scene.apply / scene.create set entities through data.entities
    if (domain === 'scene' && service !== 'turn_on') {
      const set = isObject(node.data) && isObject(node.data.entities) ? Object.keys(node.data.entities) : null;
      if (set === null) return void scan.problems.push(name);
      for (const e of set) noteEntity(scan, e);
      return;
    }
    if (entities === null) {
      if (REACH_TARGETED.includes(domain)) scan.problems.push(`${name}: Ziel nicht nachvollziehbar`);
      return;
    }
    for (const e of entities) noteEntity(scan, e);
  }
  addTargets(scan, domain, service, entities ?? []);
}

/** reach: an entity an action touches, whatever the action. */
function noteEntity(scan: ConfigScan, e: string): void {
  const d = e.split('.')[0]!;
  if (NEVER_DOMAINS.includes(d)) scan.problems.push(e);
  else if (d === 'cover') scan.covers.push(e);
}

function addTargets(scan: ConfigScan, domain: string, service: string, entities: string[]): void {
  scan.targets.push(...entities);
  if (domain === 'cover') scan.covers.push(...entities);
  const runs = domain === 'scene' || (domain === 'script' && service === 'turn_on') || (domain === 'automation' && (service === 'turn_on' || service === 'trigger'));
  if (runs) {
    for (const e of entities) {
      if (!ENTITY_RE.test(e) || e.split('.')[0] !== domain) scan.problems.push(`${domain}: Ziel ${JSON.stringify(e)}`);
      else scan.refs.push(e);
    }
  }
  // homeassistant.turn_on and friends act on any domain
  if (domain === 'homeassistant') for (const e of entities) if (['script', 'scene', 'automation'].includes(e.split('.')[0]!)) scan.refs.push(e);
}

/** Entity ids anywhere in a value (blueprint inputs). */
export function entityIdsIn(v: unknown, out: Set<string> = new Set()): string[] {
  if (typeof v === 'string') {
    for (const part of v.split(',')) if (ENTITY_RE.test(part.trim())) out.add(part.trim());
  } else if (Array.isArray(v)) for (const x of v) entityIdsIn(x, out);
  else if (isObject(v)) for (const x of Object.values(v)) entityIdsIn(x, out);
  return [...out];
}

/** Checks an automation or script config before it is proposed. Returns a reason or null. */
export function checkConfig(config: unknown): string | null {
  if (!isObject(config)) return '„config“ muss ein Objekt sein.';
  if (JSON.stringify(config).length > MAX_CONFIG_CHARS) return 'Die Konfiguration ist für eine Freigabe im Chat zu groß.';
  const { problems } = scanConfig(config);
  if (problems.length) return `Nicht erlaubt in der Konfiguration: ${problems.join(', ')}. Erlaubt sind nur die freigegebenen Schaltungen mit festen entity_id.`;
  return null;
}

function hasTemplate(v: unknown): boolean {
  if (typeof v === 'string') return v.includes('{{') || v.includes('{%');
  if (Array.isArray(v)) return v.some(hasTemplate);
  if (isObject(v)) return Object.values(v).some(hasTemplate);
  return false;
}

/** A short German title for the card and the log. */
export function describeChange(spec: ChangeSpec, input: Record<string, unknown>): string {
  switch (spec.kind) {
    case 'service':
      return `${spec.domain}.${spec.service}: ${spec.entities.join(', ')}`;
    case 'automation': {
      const name = isObject(input.config) && typeof input.config.alias === 'string' ? input.config.alias : spec.target;
      if (spec.mode === 'config') {
        const base = spec.target ? `Automation „${name}“ ändern` : `Automation „${name ?? 'neu'}“ anlegen`;
        const extra = [
          input.enabled === false ? 'ausgeschaltet' : input.enabled === true ? 'eingeschaltet' : '',
          input.run_actions === true ? 'und sofort ausführen' : '',
        ].filter(Boolean);
        return extra.length ? `${base} (${extra.join(', ')})` : base;
      }
      const parts: string[] = [];
      if (input.enabled === true) parts.push('einschalten');
      if (input.enabled === false) parts.push('ausschalten');
      if (input.run_actions === true) parts.push('jetzt ausführen');
      return `Automation ${spec.target}: ${parts.join(' und ')}`;
    }
    case 'script':
      if (spec.mode === 'run') return `Skript ${spec.target} ${input.run === 'stop' ? 'anhalten' : 'starten'}`;
      return `Skript „${isObject(input.config) && typeof input.config.alias === 'string' ? input.config.alias : spec.target}“ speichern`;
    case 'message':
      return 'Nachricht an Jannick';
    case 'helper': {
      const name = typeof input.name === 'string' && input.name ? input.name : spec.target;
      return spec.target ? `Helfer „${name}“ (${spec.helperType}) ändern` : `Helfer „${name ?? 'neu'}“ (${spec.helperType}) anlegen`;
    }
  }
}
