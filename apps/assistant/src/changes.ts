// Stage 3: which changes the assistant may PROPOSE, checked by the service and never by the model.
//
// The model sees four changing ha-mcp tools. Every call to one of them stops in `canUseTool` (agent.ts), is checked
// here and, if it passes, stored unchanged as a proposal that a person approves in the chat (proposals.ts). The
// service then runs exactly that stored call. Anything this file does not know is refused: unknown arguments, modes
// that cannot be reviewed on a card (Python transforms, taking control of a blueprint, helper flows), services outside
// the list, and calls on locks, alarm panels, garage doors or the system. No tool can delete anything.

/** The changing ha-mcp tools the model may call (as proposals). */
export const WRITE_TOOLS = ['ha_call_service', 'ha_config_set_automation', 'ha_config_set_script', 'ha_config_set_helper'] as const;
export type WriteTool = (typeof WRITE_TOOLS)[number];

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

/**
 * Actions an automation or script written through the chat may not contain. Locks, alarm panels and the system stay
 * with Jannick, also when they would run later from an automation.
 */
const BLOCKED_ACTION_DOMAINS = [
  'lock',
  'alarm_control_panel',
  'homeassistant',
  'hassio',
  'backup',
  'update',
  'recorder',
  'logger',
  'system_log',
  'shell_command',
  'rest_command',
  'python_script',
  'pyscript',
  'mqtt',
  'zha',
  'zwave_js',
];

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
  | { kind: 'helper'; helperType: string; target: string | null };

export type CheckResult = { ok: true; spec: ChangeSpec } | { ok: false; reason: string };

const ENTITY_RE = /^[a-z_][a-z0-9_]*\.[a-z0-9_]+$/;
/** Arguments that only steer the ha-mcp response or its best-practice check; allowed on every tool. */
const HARMLESS = ['wait', 'BestPracticeKey', 'MandatoryBPS', 'category'];

const set = (v: unknown): boolean => v !== undefined && v !== null && v !== false && v !== '';
const isObject = (v: unknown): v is Record<string, unknown> => typeof v === 'object' && v !== null && !Array.isArray(v);

function unknownKeys(input: Record<string, unknown>, allowed: string[]): string[] {
  return Object.keys(input).filter((k) => !allowed.includes(k) && !HARMLESS.includes(k) && set(input[k]));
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
    default:
      return no('Dieses Werkzeug ist im Familien-Chat nicht freigegeben.');
  }
}

function checkService(input: Record<string, unknown>): CheckResult {
  const extra = unknownKeys(input, ['domain', 'service', 'entity_id', 'data', 'return_response', 'result_fields', 'result_attribute_keys', 'verbose']);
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
  const extra = unknownKeys(input, ['entity_id', 'config', 'config_hash', 'enabled', 'run_actions']);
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
  const extra = unknownKeys(input, ['script_id', 'config', 'config_hash', 'run', 'variables']);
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
  const extra = unknownKeys(input, ['helper_type', 'helper_id', 'action', 'name', 'config', 'icon', 'area_id', 'labels']);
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

/** Checks an automation or script config. Returns a reason or null. */
export function checkConfig(config: unknown): string | null {
  if (!isObject(config)) return '„config“ muss ein Objekt sein.';
  if (JSON.stringify(config).length > MAX_CONFIG_CHARS) return 'Die Konfiguration ist für eine Freigabe im Chat zu groß.';
  const bad = blockedActions(config);
  if (bad.length) return `Gesperrte Aktionen in der Konfiguration: ${bad.join(', ')}.`;
  return null;
}

/**
 * Actions (`action:` or the older `service:`) a config may not run: blocked domains, and action names built from a
 * template, which the card could not show.
 */
export function blockedActions(node: unknown, out: string[] = []): string[] {
  if (Array.isArray(node)) {
    for (const v of node) blockedActions(v, out);
  } else if (isObject(node)) {
    for (const [k, v] of Object.entries(node)) {
      if ((k === 'action' || k === 'service') && typeof v === 'string') {
        const name = v.trim();
        if (name.includes('{{') || name.includes('{%')) out.push(`${name} (Vorlage)`);
        else if (BLOCKED_ACTION_DOMAINS.includes(name.split('.')[0]!)) out.push(name);
      }
      blockedActions(v, out);
    }
  }
  return [...new Set(out)];
}

/**
 * Cover entities a config would move (`cover.*` actions with their targets). Gates and garage doors stay blocked, and
 * whether a cover is one only its live state says, so the caller checks these. Covers in triggers or conditions are
 * not collected: reading a garage door is fine.
 */
export function coverTargets(node: unknown, out: Set<string> = new Set()): string[] {
  if (Array.isArray(node)) {
    for (const v of node) coverTargets(v, out);
  } else if (isObject(node)) {
    const action = typeof node.action === 'string' ? node.action : typeof node.service === 'string' ? node.service : '';
    if (action.trim().startsWith('cover.')) {
      // the action name itself (`cover.open_cover`) is no entity
      for (const [k, v] of Object.entries(node)) if (k !== 'action' && k !== 'service') collectEntities(v, 'cover', out);
    }
    for (const v of Object.values(node)) coverTargets(v, out);
  }
  return [...out];
}

function collectEntities(node: unknown, domain: string, out: Set<string>): void {
  if (typeof node === 'string') {
    for (const part of node.split(',')) {
      const e = part.trim();
      if (e.startsWith(`${domain}.`) && ENTITY_RE.test(e)) out.add(e);
    }
  } else if (Array.isArray(node)) {
    for (const v of node) collectEntities(v, domain, out);
  } else if (isObject(node)) {
    for (const v of Object.values(node)) collectEntities(v, domain, out);
  }
}

/** Domains a scene may not set: like locks in actions, the chat cannot unlock or disarm through a scene. */
export const BLOCKED_SCENE_DOMAINS = ['lock', 'alarm_control_panel'];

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
      if (spec.mode === 'config') return spec.target ? `Automation „${name}“ ändern` : `Automation „${name ?? 'neu'}“ anlegen`;
      const parts: string[] = [];
      if (input.enabled === true) parts.push('einschalten');
      if (input.enabled === false) parts.push('ausschalten');
      if (input.run_actions === true) parts.push('jetzt ausführen');
      return `Automation ${spec.target}: ${parts.join(' und ')}`;
    }
    case 'script':
      if (spec.mode === 'run') return `Skript ${spec.target} ${input.run === 'stop' ? 'anhalten' : 'starten'}`;
      return `Skript „${isObject(input.config) && typeof input.config.alias === 'string' ? input.config.alias : spec.target}“ speichern`;
    case 'helper': {
      const name = typeof input.name === 'string' && input.name ? input.name : spec.target;
      return spec.target ? `Helfer „${name}“ (${spec.helperType}) ändern` : `Helfer „${name ?? 'neu'}“ (${spec.helperType}) anlegen`;
    }
  }
}
