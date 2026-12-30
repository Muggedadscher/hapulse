// [fork] glas-checks-blocks.cjs — the blocks of the runtime checks (`glas-shots.cjs checks`) and how they run at the same
// time. Every block opens its own documents, so blocks do not depend on each other: `runUnits` starts each one as a
// process of its own (`checks <url> --part … --only … --jobs 1`), several at once, and puts their results together.
//
// Which blocks exist is not written down anywhere: a part's function called with `opts.list` only names its blocks. A new
// block therefore runs without any further entry, and a block without a result makes the run red (`unitsMissing`).

const { spawn } = require('child_process');

/**
 * The blocks of one part. `opts.only` names blocks (`pagesKeep`) or parts of one (`pagesKeep:devices`): after a fix only
 * the affected checks run. `opts.list` (an array) collects the blocks instead of running them.
 */
function blocks(part, out, opts = {}) {
  const only = opts.only || [];
  const ran = [];
  const pageErrors = [];
  /**
   * One check: an exception marks it failed (with the message) instead of ending the run. `fn` gets `has(name)`: does this
   * part of the block run? Its names stand in `how.parts` (a name that is missing there throws, so no part of a check
   * can be left out unnoticed). `how.alone`: measures times, runs while nothing else does.
   */
  const block = async (name, fn, how = {}) => {
    const parts = how.parts || [];
    if (opts.list) {
      opts.list.push({ part, name, parts, alone: !!how.alone });
      return;
    }
    if (only.length && !only.some((o) => o.split(':')[0] === name)) return;
    const wanted = only.filter((o) => o.startsWith(`${name}:`)).map((o) => o.slice(name.length + 1));
    const asked = new Set();
    const has = (p) => {
      if (!parts.includes(p)) throw new Error(`${name}: the part "${p}" is not in its list of parts`);
      asked.add(p);
      return !wanted.length || wanted.includes(p);
    };
    ran.push(name);
    try {
      await fn(has);
      const never = parts.filter((p) => !asked.has(p));
      if (never.length) throw new Error(`${name}: no check for the part ${never.join(', ')}`);
    } catch (e) {
      // WebKit has no CDP (Etappe 7, K112): a block that needs it is skipped and listed, never counted as green
      if (/CDP session is only available in Chromium/.test(String(e && e.message))) {
        ran.splice(ran.indexOf(name), 1);
        (out.skippedNoCdp = out.skippedNoCdp || []).push(name);
        return;
      }
      out[name + 'Error'] = String(e && e.message).split('\n')[0].slice(0, 300);
      out[name + 'Ok'] = false;
    }
  };
  const done = () => {
    if (opts.list) return true;
    out[part + 'PageErrors'] = pageErrors;
    return ran.every((k) => out[k + 'Ok']) && pageErrors.length === 0;
  };
  return { block, pageErrors, done };
}

/** The units `--only` leaves, a block with parts as one unit per part. Throws for a name that does not exist. */
function unitsOf(list, only) {
  const units = list.flatMap((b) => (b.parts.length ? b.parts.map((p) => ({ ...b, id: `${b.name}:${p}` })) : [{ ...b, id: b.name }]));
  const unknown = only.filter((o) => !units.some((u) => u.id === o || u.name === o));
  if (unknown.length) throw new Error(`--only: no such block: ${unknown.join(', ')} (there are ${units.map((u) => u.id).join(', ')})`);
  return only.length ? units.filter((u) => only.includes(u.id) || only.includes(u.name)) : units;
}

/** Puts the results of two units together: objects by key, lists one after the other, counts added, `…Ok` only if both are.
 *  Two different values under one key stay both. */
function merge(a, b) {
  for (const [k, v] of Object.entries(b)) {
    const had = a[k];
    if (had === undefined) a[k] = v;
    else if (Array.isArray(had) && Array.isArray(v)) a[k] = [...had, ...v];
    else if (had && v && typeof had === 'object' && typeof v === 'object') merge(had, v);
    else if (typeof had === 'boolean' && typeof v === 'boolean') a[k] = had && v;
    else if (typeof had === 'number' && typeof v === 'number') a[k] = had + v;
    else if (had !== v) a[k] = [].concat(had, v);
  }
  return a;
}

/** Runs one unit in its own process: { code, out }. */
function runUnit(script, url, unit, args, env) {
  return new Promise((resolve) => {
    const child = spawn(process.execPath, [script, 'checks', url, '--part', unit.part, '--only', unit.id, '--jobs', '1', ...args],
      { env: { ...process.env, ...env }, stdio: ['ignore', 'pipe', 'pipe'] });
    let text = '';
    let err = '';
    child.stdout.on('data', (d) => { text += d; });
    child.stderr.on('data', (d) => { err += d; });
    child.on('close', (code) => {
      let out = null;
      try { out = JSON.parse(text); } catch { /* no result: reported below */ }
      resolve({ code, out, err: err.trim().slice(-600) });
    });
  });
}

/**
 * Runs the units, `jobs` at a time, those that measure times afterwards and one by one. Says on stderr what is done.
 * Returns { ok, out }: green only if every unit gave a green result.
 */
async function runUnits({ script, url, units, jobs, args = [], env = {}, skipped = () => false }) {
  const results = new Map();
  let n = 0;
  const work = async (queue) => {
    for (let u = queue.shift(); u; u = queue.shift()) {
      const t0 = Date.now();
      const r = await runUnit(script, url, u, args, env);
      results.set(u, r);
      n++;
      console.error(`${String(n).padStart(3)}/${units.length} ${r.code === 0 ? 'ok ' : 'RED'} ${u.id} ${((Date.now() - t0) / 1000).toFixed(1)} s`);
    }
  };
  // the longest units stand at the end of the list: they start first, so that none is left over at the end
  const together = units.filter((u) => !u.alone).reverse();
  await Promise.all(Array.from({ length: jobs }, () => work(together)));
  await work(units.filter((u) => u.alone));
  let ok = true;
  const out = {};
  const missing = [];
  for (const u of units) {
    const { code, out: got, err } = results.get(u);
    if (code !== 0) ok = false;
    const { ok: _, ...rest } = got || {};
    const has = got && (typeof got[u.name + 'Ok'] === 'boolean' || (got.skippedNoCdp || []).includes(u.name) || skipped(got));
    if (!has) missing.push(`${u.id}: exit ${code}${err ? ', ' + err : ''}`);
    merge(out, rest);
  }
  if (out.skippedNoCdp) out.skippedNoCdp = [...new Set(out.skippedNoCdp)];
  if (missing.length) {
    ok = false;
    out.unitsMissing = missing;
  }
  return { ok, out };
}

module.exports = { blocks, unitsOf, merge, runUnits };
