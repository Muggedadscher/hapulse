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
  BLOCKED_SCENE_DOMAINS,
  blockedActions,
  checkChange,
  coverTargets,
  describeChange,
  type ChangeSpec,
  type WriteTool,
} from './changes.js';
import type { HaTools } from './haTools.js';
import { dayKey } from './log.js';

export type ProposalStatus = 'pending' | 'running' | 'done' | 'failed' | 'rejected' | 'expired';

export interface Proposal {
  id: string;
  userId: string;
  user: string;
  sessionId: string;
  tool: WriteTool;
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

  constructor(
    private readonly tools: HaTools,
    private readonly dataDir: string,
    private readonly timeZone: string,
    private readonly now: () => number = Date.now,
    private readonly log: (line: string) => void = () => {},
  ) {}

  /**
   * Checks a call the model wants to make and stores it as a proposal. The reason of a refusal goes back to the
   * model. Nothing is changed in Home Assistant here.
   */
  async propose(args: { tool: string; input: Record<string, unknown>; userId: string; user: string; sessionId: string }): Promise<ProposeResult> {
    this.sweep();
    const check = checkChange(args.tool, args.input);
    if (!check.ok) return check;
    const open = [...this.proposals.values()].filter((p) => p.userId === args.userId && p.status === 'pending');
    if (open.length >= MAX_OPEN_PER_USER) return { ok: false, reason: 'Es liegen schon zu viele offene Vorschläge vor. Erst freigeben oder verwerfen.' };
    const snap = await this.snapshot(check.spec, args.input);
    if (snap.refuse) return { ok: false, reason: snap.refuse };
    const t = this.now();
    const proposal: Proposal = {
      id: randomBytes(9).toString('base64url'),
      userId: args.userId,
      user: args.user,
      sessionId: args.sessionId,
      tool: args.tool as WriteTool,
      input: structuredClone(args.input),
      spec: check.spec,
      title: describeChange(check.spec, args.input),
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
    this.tell(p, `Vorschlag „${p.title}“ wurde verworfen, nichts wurde geändert.`);
    await this.record(p, 'rejected');
    return viewOf(p);
  }

  /** Runs an approved proposal: fresh backup of the current state, then exactly the stored call. */
  async approve(id: string, userId: string): Promise<ProposalView> {
    const p = this.own(id, userId);
    p.status = 'running';
    p.decidedAt = this.now();
    try {
      const snap = await this.snapshot(p.spec, p.input);
      if (snap.refuse) return await this.fail(p, snap.refuse);
      if (p.beforeHash !== null && snap.hash !== p.beforeHash) {
        return await this.fail(p, 'Das hat sich seit dem Vorschlag geändert. Bitte neu fragen, damit der Vorschlag den neuen Stand kennt.');
      }
      await this.backup(p, snap.before);
      const out = await this.tools.call(p.tool, p.input);
      if (!out.ok) return await this.fail(p, out.error ?? 'Home Assistant hat die Änderung abgelehnt.');
      p.status = 'done';
      p.result = shortResult(out.data);
      this.tell(p, `Vorschlag „${p.title}“ wurde freigegeben und ausgeführt. Antwort von Home Assistant: ${JSON.stringify(p.result).slice(0, 1500)}`);
      await this.record(p, 'done');
      return viewOf(p);
    } catch (e) {
      return await this.fail(p, `Fehler beim Ausführen: ${(e as Error)?.message ?? e}`.slice(0, 500));
    }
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
    this.tell(p, `Vorschlag „${p.title}“ wurde freigegeben, aber nicht ausgeführt: ${error}`);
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
   * Reads what the change would touch, and refuses changes that reach a lock, an alarm panel or a gate indirectly: a
   * script, automation or scene that would run one, and a new config that moves a garage door.
   */
  private async snapshot(spec: ChangeSpec, input: Record<string, unknown>): Promise<Snapshot> {
    switch (spec.kind) {
      case 'service': {
        const snap = await this.states(spec.entities, spec.domain === 'cover');
        if (snap.refuse) return snap;
        const runs =
          (spec.domain === 'script' && spec.service === 'turn_on') ||
          (spec.domain === 'automation' && (spec.service === 'turn_on' || spec.service === 'trigger')) ||
          spec.domain === 'scene';
        if (runs) {
          for (const e of spec.entities) {
            const bad = await this.inspect(spec.domain as 'script' | 'automation' | 'scene', e);
            if (bad) return { before: null, hash: null, refuse: bad };
          }
        }
        return snap;
      }
      case 'automation': {
        if (spec.mode === 'switch') {
          const snap = await this.states([spec.target!], false);
          if (snap.refuse) return snap;
          if (input.enabled === true || input.run_actions === true) {
            const bad = await this.inspect('automation', spec.target!);
            if (bad) return { before: null, hash: null, refuse: bad };
          }
          return snap;
        }
        const bad = await this.coversOf(input.config);
        if (bad) return { before: null, hash: null, refuse: bad };
        // config['id'] without entity_id also addresses an existing automation
        const target = spec.target ?? (isObject(input.config) && typeof input.config.id === 'string' ? input.config.id : null);
        if (!target) return { before: null, hash: null };
        return this.config('ha_config_get_automation', { entity_id: target });
      }
      case 'script':
        if (spec.mode === 'run') {
          const entity = spec.target.startsWith('script.') ? spec.target : `script.${spec.target}`;
          const snap = await this.states([entity], false);
          if (snap.refuse || input.run !== 'start') return snap;
          const bad = await this.inspect('script', entity);
          return bad ? { before: null, hash: null, refuse: bad } : snap;
        } else {
          const bad = await this.coversOf(input.config);
          if (bad) return { before: null, hash: null, refuse: bad };
        }
        return this.config('ha_config_get_script', { script_id: spec.target });
      case 'helper': {
        if (!spec.target) return { before: null, hash: null };
        const out = await this.tools.call('ha_config_list_helpers', { helper_type: spec.helperType, limit: 500 });
        if (!out.ok) return { before: null, hash: null, refuse: `Der jetzige Stand ließ sich nicht lesen: ${out.error}` };
        const list = findList(out.data);
        const hit = list.find((h) => h.id === spec.target || h.entity_id === spec.target);
        if (!hit) return { before: null, hash: null, refuse: `Den Helfer „${spec.target}“ gibt es nicht.` };
        return { before: hit, hash: null };
      }
    }
  }

  private async states(entities: string[], coverCheck: boolean): Promise<Snapshot> {
    const out = await this.tools.call('ha_get_state', { entity_id: entities, fields: ['state', 'attributes'] });
    const states = isObject(out.data) && isObject(out.data.data) && isObject(out.data.data.states) ? out.data.data.states : null;
    if (!states) return { before: null, hash: null, refuse: `Der jetzige Zustand ließ sich nicht lesen${out.error ? `: ${out.error}` : '.'}` };
    const before: Record<string, unknown> = {};
    for (const e of entities) {
      const s = states[e];
      if (!isObject(s)) return { before: null, hash: null, refuse: `Die Entität „${e}“ gibt es nicht.` };
      const attrs = isObject(s.attributes) ? s.attributes : {};
      if (coverCheck && BLOCKED_COVER_CLASSES.includes(String(attrs.device_class))) {
        return { before: null, hash: null, refuse: `„${e}“ ist ein Garagentor oder Tor. Tore bleiben im Familien-Chat gesperrt.` };
      }
      before[e] = { state: s.state, attributes: attrs };
    }
    return { before, hash: null };
  }

  /**
   * Reads the stored config of a script, automation or scene that the change would run or switch on, and returns a
   * reason when it reaches something the chat may not touch. A config that cannot be read is refused too: the card
   * would promise something nobody checked.
   */
  private async inspect(kind: 'script' | 'automation' | 'scene', entity: string): Promise<string | null> {
    const call =
      kind === 'script'
        ? this.tools.call('ha_config_get_script', { script_id: entity })
        : kind === 'automation'
          ? this.tools.call('ha_config_get_automation', { entity_id: entity })
          : this.tools.call('ha_config_get_scene', { scene_id: entity });
    const out = await call;
    const config = out.ok && isObject(out.data) ? out.data.config : undefined;
    if (!isObject(config)) return `Was „${entity}“ tut, ließ sich nicht prüfen. Deshalb geht das nur direkt in Home Assistant.`;
    if (kind === 'scene') {
      const entities = isObject(config.entities) ? Object.keys(config.entities) : [];
      const locked = entities.filter((e) => BLOCKED_SCENE_DOMAINS.includes(e.split('.')[0]!));
      if (locked.length) return `„${entity}“ schaltet ${locked.join(', ')}. Das bleibt im Familien-Chat gesperrt.`;
      const covers = entities.filter((e) => e.startsWith('cover.'));
      return covers.length ? ((await this.states(covers, true)).refuse ?? null) : null;
    }
    const bad = blockedActions(config);
    if (bad.length) return `„${entity}“ enthält gesperrte Aktionen (${bad.join(', ')}). Das geht nur direkt in Home Assistant.`;
    return this.coversOf(config);
  }

  /** Refuses a config that would move a garage door or gate (checked against the live device class). */
  private async coversOf(config: unknown): Promise<string | null> {
    const covers = coverTargets(config);
    if (!covers.length) return null;
    return (await this.states(covers, true)).refuse ?? null;
  }

  /** Config of an automation or script; a missing one is new (null). */
  private async config(tool: string, args: Record<string, unknown>): Promise<Snapshot> {
    const out = await this.tools.call(tool, args);
    if (!out.ok) {
      // ha-mcp answered (not found): a new one; no answer at all: refuse, the backup would be missing
      if (out.data === null || out.data === undefined) return { before: null, hash: null, refuse: `Der jetzige Stand ließ sich nicht lesen: ${out.error}` };
      return { before: null, hash: null };
    }
    const d = isObject(out.data) ? out.data : {};
    return { before: d.config ?? null, hash: typeof d.config_hash === 'string' ? d.config_hash : null };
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
    this.log(`change ${event} id=${p.id} user=${p.userId} tool=${p.tool}`);
    try {
      await mkdir(join(this.dataDir, 'changes'), { recursive: true, mode: 0o700 });
      await appendFile(join(this.dataDir, 'changes', 'log.jsonl'), JSON.stringify(line) + '\n', { mode: 0o600 });
    } catch (e) {
      this.log(`change log failed: ${(e as Error)?.message ?? e}`);
    }
  }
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
