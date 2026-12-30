// Stage 3: proposals and their approval. A proposal is one changing ha-mcp call that the model wanted to make; it is
// stored here unchanged, shown in the chat as a card, and run by the service (not by the model) once the person who
// asked approves it. Before running, the service reads the current state again and writes it to a backup file.
//
// Files under the data folder: `changes/<YYYY-MM-DD>/<id>.json` (one backup per approved change, with the call and the
// state before it) and `changes/log.jsonl` (one line per proposal, decision and result).

import { randomBytes } from 'node:crypto';
import { appendFile, mkdir, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import {
  BLOCKED_COVER_CLASSES,
  NEVER_DOMAINS,
  TRIGGER_DOMAINS,
  checkChange,
  withoutDefaults,
  describeChange,
  entityIdsIn,
  scanConfig,
  type ChangeSpec,
  type ConfigScan,
  type ProposalTool,
} from './changes.js';
import type { HaTools } from './haTools.js';
import { dayKey } from './log.js';
import type { Messenger } from './message.js';

export type ProposalStatus = 'pending' | 'running' | 'done' | 'failed' | 'rejected' | 'expired';

export interface Proposal {
  id: string;
  userId: string;
  user: string;
  sessionId: string;
  tool: ProposalTool;
  /** The call exactly as the model made it; this is what runs. */
  input: Record<string, unknown>;
  spec: ChangeSpec;
  title: string;
  /** State when the proposal was made, for the card. */
  before: unknown;
  /** `config_hash` of the automation or script when the proposal was made; a different hash later stops the change. */
  beforeHash: string | null;
  createdAt: number;
  expiresAt: number;
  status: ProposalStatus;
  /** Set once decided. */
  decidedAt?: number;
  error?: string;
  /** Short result of ha-mcp after running. */
  result?: unknown;
}

/** What the browser gets: no ids of other people, no ha-mcp steering arguments. */
export interface ProposalView {
  id: string;
  title: string;
  kind: ChangeSpec['kind'];
  tool: string;
  call: Record<string, unknown>;
  before: unknown;
  status: ProposalStatus;
  expiresAt: string;
  error?: string;
}

/** How long a proposal can be approved. */
export const PROPOSAL_TTL_MS = 30 * 60_000;
/** Decided proposals stay visible (status of a reloaded chat) this long. */
export const KEEP_DECIDED_MS = 30 * 60_000;
/** Open proposals of one person at the same time. */
export const MAX_OPEN_PER_USER = 5;
/** How many levels of scripts, scenes and automations the check follows. */
export const MAX_REACH_DEPTH = 3;

const HIDDEN_ARGS = new Set(['BestPracticeKey', 'MandatoryBPS', 'wait', 'verbose', 'result_fields', 'result_attribute_keys']);

export function viewOf(p: Proposal): ProposalView {
  const call: Record<string, unknown> = {};
  for (const [k, v] of Object.entries(p.input)) if (!HIDDEN_ARGS.has(k) && v !== null && v !== undefined) call[k] = v;
  return {
    id: p.id,
    title: p.title,
    kind: p.spec.kind,
    tool: p.tool,
    call,
    before: p.before,
    status: p.status,
    expiresAt: new Date(p.expiresAt).toISOString(),
    ...(p.error ? { error: p.error } : {}),
  };
}

export class DecisionError extends Error {
  constructor(
    readonly status: number,
    message: string,
  ) {
    super(message);
  }
}

export type ProposeResult = { ok: true; proposal: Proposal } | { ok: false; reason: string };

const isObject = (v: unknown): v is Record<string, unknown> => typeof v === 'object' && v !== null && !Array.isArray(v);

/** Snapshot of what a change would touch, read through ha-mcp. */
interface Snapshot {
  before: unknown;
  hash: string | null;
  /** The change must not go ahead (missing entity, garage door, unreadable state). */
  refuse?: string;
}

export class ChangeDesk {
  private readonly proposals = new Map<string, Proposal>();
  /** Decisions per conversation the model has not heard of yet. */
  private readonly news = new Map<string, string[]>();
  /** Proposals per person whose check is still running. */
  private readonly checking = new Map<string, number>();

  constructor(
    private readonly tools: HaTools,
    private readonly dataDir: string,
    private readonly timeZone: string,
    private readonly now: () => number = Date.now,
    private readonly log: (line: string) => void = () => {},
    /** Carries messages to Jannick; null: the notification service is not set up. */
    readonly messenger: Messenger | null = null,
  ) {}

  /**
   * Checks a call the model wants to make and stores it as a proposal. The reason of a refusal goes back to the
   * model. Nothing is changed in Home Assistant here.
   */
  async propose(args: { tool: string; input: Record<string, unknown>; userId: string; user: string; sessionId: string }): Promise<ProposeResult> {
    this.sweep();
    const input = withoutDefaults(args.tool, args.input);
    const check = checkChange(args.tool, input);
    if (!check.ok) return check;
    const open = [...this.proposals.values()].filter((p) => p.userId === args.userId && p.status === 'pending');
    // proposals still being checked count too: parallel tool calls of one answer must not pass the limit together
    const checking = this.checking.get(args.userId) ?? 0;
    if (open.length + checking >= MAX_OPEN_PER_USER) return { ok: false, reason: 'Es liegen schon zu viele offene Vorschläge vor. Erst freigeben oder verwerfen.' };
    this.checking.set(args.userId, checking + 1);
    let snap: Snapshot;
    try {
      snap = await this.snapshot(check.spec, input);
    } finally {
      const n = (this.checking.get(args.userId) ?? 1) - 1;
      if (n > 0) this.checking.set(args.userId, n);
      else this.checking.delete(args.userId);
    }
    if (snap.refuse) return { ok: false, reason: snap.refuse };
    const t = this.now();
    const proposal: Proposal = {
      id: randomBytes(9).toString('base64url'),
      userId: args.userId,
      user: args.user,
      sessionId: args.sessionId,
      tool: args.tool as ProposalTool,
      input: structuredClone(input),
      spec: check.spec,
      title: describeChange(check.spec, input),
      before: snap.before,
      beforeHash: snap.hash,
      createdAt: t,
      expiresAt: t + PROPOSAL_TTL_MS,
      status: 'pending',
    };
    this.proposals.set(proposal.id, proposal);
    await this.record(proposal, 'proposed');
    return { ok: true, proposal };
  }

  /** Proposals of a person that are open or were decided recently, oldest first. */
  forUser(userId: string): ProposalView[] {
    this.sweep();
    return [...this.proposals.values()].filter((p) => p.userId === userId).map(viewOf);
  }

  /** What the model should hear at the start of the next question in this conversation (and then not again). */
  takeNews(sessionId: string): string[] {
    const n = this.news.get(sessionId) ?? [];
    this.news.delete(sessionId);
    return n;
  }

  async reject(id: string, userId: string): Promise<ProposalView> {
    const p = this.own(id, userId);
    p.status = 'rejected';
    p.decidedAt = this.now();
    this.tell(p, p.spec.kind === 'message' ? 'Die Nachricht an Jannick wurde verworfen, nichts wurde gesendet.' : `Vorschlag „${p.title}“ wurde verworfen, nichts wurde geändert.`);
    await this.record(p, 'rejected');
    return viewOf(p);
  }

  /**
   * Runs an approved proposal: fresh backup of the current state, then exactly the stored call. `token`: the Home
   * Assistant login of the person who approves, needed only to send a message in their name.
   */
  async approve(id: string, userId: string, token = ''): Promise<ProposalView> {
    const p = this.own(id, userId);
    if (p.spec.kind === 'message') return this.sendMessage(p, p.spec.text, token);
    p.status = 'running';
    p.decidedAt = this.now();
    let out: Awaited<ReturnType<HaTools['call']>>;
    try {
      const snap = await this.snapshot(p.spec, p.input);
      if (snap.refuse) return await this.fail(p, snap.refuse);
      const isConfig = (p.spec.kind === 'automation' || p.spec.kind === 'script') && p.spec.mode === 'config';
      if ((p.beforeHash !== null && snap.hash !== p.beforeHash) || (isConfig && (p.before === null) !== (snap.before === null))) {
        return await this.fail(p, 'Das hat sich seit dem Vorschlag geändert. Bitte neu fragen, damit der Vorschlag den neuen Stand kennt.');
      }
      await this.backup(p, snap.before);
      out = await this.tools.call(p.tool, p.input);
    } catch (e) {
      return await this.fail(p, `Fehler beim Ausführen: ${(e as Error)?.message ?? e}`.slice(0, 500));
    }
    if (!out.ok) return await this.fail(p, out.error ?? 'Home Assistant hat die Änderung abgelehnt.');
    // Home Assistant has done it: nothing after this point may report the change as failed
    p.status = 'done';
    p.result = shortResult(out.data);
    let answer = '';
    try {
      answer = JSON.stringify(p.result).slice(0, 1500);
    } catch {}
    this.tell(p, `Vorschlag „${p.title}“ wurde freigegeben und ausgeführt.${answer ? ` Antwort von Home Assistant: ${answer}` : ''}`);
    await this.record(p, 'done');
    return viewOf(p);
  }

  private async sendMessage(p: Proposal, text: string, token: string): Promise<ProposalView> {
    p.status = 'running';
    p.decidedAt = this.now();
    let r: Awaited<ReturnType<Messenger['send']>>;
    try {
      r = this.messenger ? await this.messenger.send(text, token) : { ok: false, error: 'Der Mitteilungsdienst ist nicht eingerichtet.' };
    } catch (e) {
      this.log(`message failed: ${(e as Error)?.message ?? e}`);
      r = { ok: false, error: 'Der Mitteilungsdienst ist gerade nicht erreichbar.' };
    }
    if (!r.ok) return this.fail(p, r.error);
    p.status = 'done';
    this.tell(p, 'Die Nachricht an Jannick wurde gesendet. Ob Jannick sie schon gelesen hat, weiß der Dienst nicht.');
    await this.record(p, 'done');
    return viewOf(p);
  }

  private own(id: string, userId: string): Proposal {
    this.sweep();
    const p = this.proposals.get(id);
    // someone else's proposal looks like a missing one
    if (!p || p.userId !== userId) throw new DecisionError(404, 'Diesen Vorschlag gibt es nicht (mehr).');
    if (p.status === 'expired') throw new DecisionError(410, 'Der Vorschlag ist abgelaufen. Bitte neu fragen.');
    if (p.status !== 'pending') throw new DecisionError(409, 'Über diesen Vorschlag ist schon entschieden.');
    return p;
  }

  private async fail(p: Proposal, error: string): Promise<ProposalView> {
    p.status = 'failed';
    p.error = error;
    this.tell(p, p.spec.kind === 'message' ? `Die Nachricht an Jannick wurde nicht gesendet: ${error}` : `Vorschlag „${p.title}“ wurde freigegeben, aber nicht ausgeführt: ${error}`);
    await this.record(p, 'failed');
    return viewOf(p);
  }

  private tell(p: Proposal, line: string): void {
    if (!p.sessionId) return;
    const list = this.news.get(p.sessionId) ?? [];
    list.push(line);
    this.news.set(p.sessionId, list);
  }

  /** Expires open proposals and forgets decided ones after a while. */
  private sweep(): void {
    const t = this.now();
    for (const [id, p] of this.proposals) {
      if (p.status === 'pending' && p.expiresAt <= t) {
        p.status = 'expired';
        p.decidedAt = t;
        void this.record(p, 'expired').catch(() => {});
      } else if (p.status !== 'pending' && p.status !== 'running' && (p.decidedAt ?? p.createdAt) + KEEP_DECIDED_MS <= t) {
        this.proposals.delete(id);
      }
    }
  }

  /**
   * Reads what the change would touch, and refuses changes that reach a lock, an alarm panel, a gate or the system
   * indirectly (`reach`): through a script, automation or scene it runs or switches on, through automations that react
   * to a switch or helper it changes, or through a new config that does one of these.
   */
  private async snapshot(spec: ChangeSpec, input: Record<string, unknown>): Promise<Snapshot> {
    const refuse = (why: string): Snapshot => ({ before: null, hash: null, refuse: why });
    switch (spec.kind) {
      case 'message':
        return this.messenger ? { before: null, hash: null } : refuse('Der Mitteilungsdienst ist nicht eingerichtet.');
      case 'service': {
        const snap = await this.states(spec.entities, spec.domain === 'cover');
        if (snap.refuse) return snap;
        const runs =
          (spec.domain === 'script' && spec.service === 'turn_on') ||
          (spec.domain === 'automation' && (spec.service === 'turn_on' || spec.service === 'trigger')) ||
          spec.domain === 'scene';
        const bad = await this.reach({ problems: [], covers: [], refs: runs ? spec.entities : [], targets: spec.entities });
        return bad ? refuse(bad) : snap;
      }
      case 'automation': {
        if (spec.mode === 'switch') {
          const snap = await this.states([spec.target!], false);
          if (snap.refuse) return snap;
          const on = input.enabled === true || input.run_actions === true;
          const bad = on ? await this.reach({ problems: [], covers: [], refs: [spec.target!], targets: [] }) : null;
          return bad ? refuse(bad) : snap;
        }
        const bad = await this.reach(scanConfig(input.config));
        if (bad) return refuse(bad);
        // config['id'] without entity_id also addresses an existing automation
        const target = spec.target ?? (isObject(input.config) && typeof input.config.id === 'string' ? input.config.id : null);
        if (!target) return { before: null, hash: null };
        return this.config('ha_config_get_automation', { entity_id: target });
      }
      case 'script': {
        if (spec.mode === 'run') {
          const entity = spec.target.startsWith('script.') ? spec.target : `script.${spec.target}`;
          const snap = await this.states([entity], false);
          if (snap.refuse || input.run !== 'start') return snap;
          const bad = await this.reach({ problems: [], covers: [], refs: [entity], targets: [] });
          return bad ? refuse(bad) : snap;
        }
        const bad = await this.reach(scanConfig(input.config));
        if (bad) return refuse(bad);
        return this.config('ha_config_get_script', { script_id: spec.target });
      }
      case 'helper': {
        if (!spec.target) return { before: null, hash: null };
        const out = await this.tools.call('ha_config_list_helpers', { helper_type: spec.helperType, limit: 500 });
        if (!out.ok) return refuse(`Der jetzige Stand ließ sich nicht lesen: ${out.error}`);
        const list = findList(out.data);
        const hit = list.find((h) => h.id === spec.target || h.entity_id === spec.target);
        if (!hit) return refuse(`Den Helfer „${spec.target}“ gibt es nicht.`);
        return { before: hit, hash: null };
      }
    }
  }

  /**
   * Follows what a change sets in motion, up to `MAX_REACH_DEPTH` levels: covers (garage doors), scripts, scenes and
   * automations it runs, and automations that mention a switch or helper it changes. Returns a reason or null.
   */
  private async reach(scan: ConfigScan, depth = 0, seen: Set<string> = new Set()): Promise<string | null> {
    if (scan.problems.length) return `Nicht erlaubt: ${scan.problems.join(', ')}. Das geht nur direkt in Home Assistant.`;
    if (scan.covers.length) {
      const bad = (await this.states(scan.covers, true)).refuse;
      if (bad) return bad;
    }
    const next = [...scan.refs];
    for (const e of scan.targets.filter((t) => TRIGGER_DOMAINS.includes(t.split('.')[0]!))) {
      if (seen.has(`?${e}`)) continue;
      seen.add(`?${e}`);
      const found = await this.automationsMentioning(e);
      if (typeof found === 'string') return found;
      next.push(...found);
    }
    for (const ref of next) {
      if (seen.has(ref)) continue;
      seen.add(ref);
      if (depth >= MAX_REACH_DEPTH) return `„${ref}“ ist zu tief verschachtelt, um es zu prüfen. Das geht nur direkt in Home Assistant.`;
      const inner = await this.stored(ref);
      if (typeof inner === 'string') return inner;
      const bad = await this.reach(inner, depth + 1, seen);
      if (bad) return bad.includes(ref) ? bad : `Über „${ref}“: ${bad}`;
    }
    return null;
  }

  /** Automations whose config mentions an entity (ha-mcp search); a reason when the search is incomplete. */
  private async automationsMentioning(entity: string): Promise<string[] | string> {
    const out = await this.tools.call('ha_search', { query: entity, limit: 50, fields: ['automations', 'config_has_more', 'partial'] });
    const d = isObject(out.data) ? out.data : null;
    if (!out.ok || !d || !Array.isArray(d.automations) || d.partial === true || d.config_has_more === true) {
      return `Welche Automationen auf „${entity}“ reagieren, ließ sich nicht vollständig prüfen. Das geht nur direkt in Home Assistant.`;
    }
    const ids = d.automations.map((a) => (isObject(a) && typeof a.entity_id === 'string' ? a.entity_id : null));
    // a record without entity_id would drop out silently and the check would pass
    if (ids.some((x) => x === null)) return `Welche Automationen auf „${entity}“ reagieren, ließ sich nicht sicher lesen.`;
    return ids as string[];
  }

  /** What a stored script, automation or scene does, read through ha-mcp; a reason when it cannot be read. */
  private async stored(entity: string): Promise<ConfigScan | string> {
    const kind = entity.split('.')[0];
    const out =
      kind === 'script'
        ? await this.tools.call('ha_config_get_script', { script_id: entity })
        : kind === 'automation'
          ? await this.tools.call('ha_config_get_automation', { entity_id: entity })
          : kind === 'scene'
            ? await this.tools.call('ha_config_get_scene', { scene_id: entity })
            : null;
    const d = out?.ok && isObject(out.data) ? out.data : null;
    const config = d && isObject(d.config) ? d.config : null;
    if (!config) return `Was „${entity}“ tut, ließ sich nicht prüfen. Deshalb geht das nur direkt in Home Assistant.`;
    const scan: ConfigScan = { problems: [], covers: [], refs: [], targets: [] };
    const note = (list: string[]) => {
      for (const e of list) {
        const dom = e.split('.')[0]!;
        if (NEVER_DOMAINS.includes(dom)) scan.problems.push(`${entity} schaltet ${e}`);
        else if (dom === 'cover') scan.covers.push(e);
        else if (['script', 'scene', 'automation'].includes(dom) && e !== entity) scan.refs.push(e);
        scan.targets.push(e);
      }
    };
    if (kind === 'scene') {
      note(isObject(config.entities) ? Object.keys(config.entities) : []);
      return scan;
    }
    if (isObject(config.use_blueprint)) {
      // what a blueprint does is not in the config; its inputs and Home Assistant's references name what it touches
      const refs = isObject(d!.references) && Array.isArray(d!.references.entities) ? d!.references.entities.filter((x): x is string => typeof x === 'string') : [];
      note([...new Set([...entityIdsIn(config.use_blueprint.input), ...refs])]);
      return scan;
    }
    return scanConfig(config, 'reach');
  }

  private async states(entities: string[], coverCheck: boolean, seen = new Set<string>()): Promise<Snapshot> {
    for (const e of entities) seen.add(e);
    const out = await this.tools.call('ha_get_state', { entity_id: entities, fields: ['state', 'attributes'] });
    const states = isObject(out.data) && isObject(out.data.data) && isObject(out.data.data.states) ? out.data.data.states : null;
    if (!states) return { before: null, hash: null, refuse: `Der jetzige Zustand ließ sich nicht lesen${out.error ? `: ${out.error}` : '.'}` };
    const before: Record<string, unknown> = {};
    const members: string[] = [];
    for (const e of entities) {
      const s = states[e];
      if (!isObject(s)) return { before: null, hash: null, refuse: `Die Entität „${e}“ gibt es nicht.` };
      const attrs = isObject(s.attributes) ? s.attributes : {};
      if (coverCheck && BLOCKED_COVER_CLASSES.includes(String(attrs.device_class))) {
        return { before: null, hash: null, refuse: `„${e}“ ist ein Garagentor oder Tor. Tore bleiben im Familien-Chat gesperrt.` };
      }
      // a cover group: its members count
      if (coverCheck && Array.isArray(attrs.entity_id)) {
        for (const m of attrs.entity_id) if (typeof m === 'string' && m.startsWith('cover.') && !seen.has(m)) members.push(m);
      }
      before[e] = { state: s.state, attributes: attrs };
    }
    if (members.length) {
      const inner = await this.states([...new Set(members)], true, seen);
      if (inner.refuse) return { before: null, hash: null, refuse: inner.refuse };
    }
    return { before, hash: null };
  }

  /**
   * Config of an automation or script. Only ha-mcp's "not found" makes it new (null); any other failure refuses,
   * since the backup and the change check need the stored state.
   */
  private async config(tool: string, args: Record<string, unknown>): Promise<Snapshot> {
    const out = await this.tools.call(tool, args);
    if (!out.ok) {
      if (notFound(out.data)) return { before: null, hash: null };
      return { before: null, hash: null, refuse: `Der jetzige Stand ließ sich nicht lesen: ${out.error ?? 'keine Antwort'}` };
    }
    const d = isObject(out.data) ? out.data : {};
    if (!isObject(d.config)) return { before: null, hash: null, refuse: 'Der jetzige Stand ließ sich nicht lesen.' };
    return { before: d.config, hash: typeof d.config_hash === 'string' ? d.config_hash : null };
  }

  private async backup(p: Proposal, before: unknown): Promise<void> {
    const dir = join(this.dataDir, 'changes', dayKey(new Date(this.now()), this.timeZone));
    await mkdir(dir, { recursive: true, mode: 0o700 });
    const body = {
      id: p.id,
      at: new Date(this.now()).toISOString(),
      user: p.user,
      userId: p.userId,
      sessionId: p.sessionId,
      title: p.title,
      tool: p.tool,
      call: p.input,
      before,
    };
    // the backup must exist before the change runs; a failure here stops the change
    await writeFile(join(dir, `${p.id}.json`), JSON.stringify(body, null, 2) + '\n', { mode: 0o600, flag: 'wx' });
  }

  private async record(p: Proposal, event: string): Promise<void> {
    const line = {
      ts: new Date(this.now()).toISOString(),
      event,
      id: p.id,
      user: p.user,
      userId: p.userId,
      sessionId: p.sessionId,
      tool: p.tool,
      title: p.title,
      ...(event === 'proposed' ? { call: p.input } : {}),
      ...(p.error ? { error: p.error } : {}),
    };
    // the record never fails a decision: a change that ran stays done even when its log line cannot be written
    try {
      this.log(`change ${event} id=${p.id} user=${p.userId} tool=${p.tool}`);
    } catch {}
    try {
      await mkdir(join(this.dataDir, 'changes'), { recursive: true, mode: 0o700 });
      await appendFile(join(this.dataDir, 'changes', 'log.jsonl'), JSON.stringify(line) + '\n', { mode: 0o600 });
    } catch (e) {
      try {
        this.log(`change log failed: ${(e as Error)?.message ?? e}`);
      } catch {}
    }
  }
}

/** ha-mcp's answer for a script or automation that does not exist. */
function notFound(data: unknown): boolean {
  if (!isObject(data)) return false;
  const err = data.error;
  const code = isObject(err) ? err.code : data.error_code;
  return code === 'RESOURCE_NOT_FOUND' || code === 'CONFIG_NOT_FOUND' || code === 'ENTITY_NOT_FOUND';
}

function findList(data: unknown): Record<string, unknown>[] {
  if (Array.isArray(data)) return data.filter(isObject);
  if (isObject(data)) {
    for (const key of ['helpers', 'items', 'data', 'result']) {
      const v = data[key];
      if (Array.isArray(v)) return v.filter(isObject);
      if (isObject(v)) {
        const inner = findList(v);
        if (inner.length) return inner;
      }
    }
  }
  return [];
}

/** The part of a ha-mcp answer worth keeping (and telling the model): no long state dumps. */
function shortResult(data: unknown): unknown {
  if (!isObject(data)) return data;
  const keep: Record<string, unknown> = {};
  for (const k of ['success', 'operation', 'automation_id', 'entity_id', 'script_id', 'helper_id', 'message', 'warnings', 'best_practice_warnings']) {
    if (k in data) keep[k] = data[k];
  }
  return Object.keys(keep).length ? keep : { success: true };
}
