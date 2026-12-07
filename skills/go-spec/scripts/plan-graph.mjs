#!/usr/bin/env node
/**
 * plan-graph.mjs — Parse Milestone DAG metadata from a go-spec plan.md,
 * compute topological Waves, detect dependency cycles and same-Wave file
 * ownership conflicts, and emit waves.json.
 *
 * Zero dependencies. Node 22+ ESM.
 *
 * Usage:
 *   node plan-graph.mjs <plan.md> [--out <waves.json>] [--check-only]
 */

import fs from 'node:fs';
import path from 'node:path';

function parseArgs(argv) {
  const opts = { planPath: null, outPath: null, checkOnly: false };
  for (let i = 0; i < argv.length; i += 1) {
    const a = argv[i];
    if (a === '--out') {
      opts.outPath = argv[++i] || null;
    } else if (a === '--check-only') {
      opts.checkOnly = true;
    } else if (!a.startsWith('-') && !opts.planPath) {
      opts.planPath = a;
    } else {
      throw new Error(`Unknown argument: ${a}`);
    }
  }
  return opts;
}

function normalizePath(raw) {
  let p = String(raw || '').trim();
  p = p.replace(/^`+|`+$/g, '').trim();
  p = p.replace(/^(?:仅限|仅|only)\s*/i, '').trim();
  // Strip trailing annotations like （新增） or (new)
  p = p.replace(/[（(][^()（）]*[)）]\s*$/g, '').trim();
  p = p.replace(/[。.;；]+$/g, '').trim();
  p = p.replace(/^`+|`+$/g, '').trim();
  p = p.replace(/^\.\//, '');
  p = p.replace(/\/{2,}/g, '/');
  return p;
}

function extractPaths(rawBlock) {
  const text = String(rawBlock || '').trim();
  if (!text) return [];
  if (/^(?:无|none|n\/a|-|—)$/i.test(text)) return [];

  // Prefer explicit backtick tokens if present (handles Chinese prose around paths cleanly)
  const backticks = [...text.matchAll(/`([^`]+)`/g)].map((m) => normalizePath(m[1])).filter(Boolean);
  if (backticks.length > 0) {
    return [...new Set(backticks)];
  }

  // Fallback: split lines / commas / Chinese commas / semicolons
  const tokens = text
    .split(/[\n,，、;；]+/)
    .map((t) => t.replace(/^\s*[-*]\s*/, ''))
    .map((t) => normalizePath(t))
    .filter((t) => t.length > 0 && !/^(?:无|none|n\/a|-|—)$/i.test(t));

  return [...new Set(tokens)];
}

function extractDependencies(rawLine) {
  let text = String(rawLine || '').trim();
  if (!text) return { deps: [], empty: true };

  // Defensively strip negation clauses like "；不依赖 Milestone-3"
  text = text.replace(/(?:[;；,，。]|^)\s*(?:不依赖|无需依赖|独立于|without\s+depending\s+on)[^;；。]*/gi, '').trim();

  const matches = [...text.matchAll(/Milestone-(\d+)/gi)];
  const ids = [...new Set(matches.map((m) => `Milestone-${Number(m[1])}`))];
  if (ids.length > 0) return { deps: ids, empty: false };

  if (/(?:^|\s)(?:无|none|n\/a|-|—)(?:\s|$|[；;，,。（(])/i.test(text) || /^(?:无|none|n\/a|-|—)$/i.test(text)) {
    return { deps: [], empty: false };
  }
  return { deps: [], empty: true };
}

function parseMilestones(markdown) {
  const lines = markdown.split(/\r?\n/);
  const milestones = [];
  let inFence = false;
  let current = null;

  const flush = () => {
    if (current) {
      milestones.push(current);
      current = null;
    }
  };

  for (let i = 0; i < lines.length; i += 1) {
    const line = lines[i];
    if (/^```/.test(line)) {
      inFence = !inFence;
      continue;
    }
    if (inFence) continue;

    const h2 = line.match(/^##\s+(.*?)\s*$/);
    if (h2) {
      flush();
      const titleText = h2[1];
      const mMatch = titleText.match(/^Milestone-(\d+)$/);
      if (mMatch) {
        current = {
          id: `Milestone-${Number(mMatch[1])}`,
          num: Number(mMatch[1]),
          line: i + 1,
          title: '',
          inHeaderArea: true,
          hasDepsField: false,
          depsRaw: '',
          depends_on: [],
          hasOwnedField: false,
          ownedRawLines: [],
          owned_paths: [],
        };
      }
      continue;
    }

    if (!current) continue;

    if (/^###\s+/.test(line)) {
      current.inHeaderArea = false;
      continue;
    }

    if (!current.inHeaderArea) continue;

    // Capture indented continuation lines for owned_paths
    if (current._collectingOwned && /^\s+[-*]\s+/.test(line)) {
      current.ownedRawLines.push(line);
      continue;
    } else if (!/^\s*$/.test(line)) {
      current._collectingOwned = false;
    }

    const depMatch = line.match(/^[-*]\s*(?:\*\*)?(?:依赖|前置依赖|depends_on|dependencies)(?:\*\*)?\s*[:：]\s*(.*)$/i);
    if (depMatch) {
      current.hasDepsField = true;
      current.depsRaw = depMatch[1].trim();
      const parsed = extractDependencies(current.depsRaw);
      current.depends_on = parsed.deps;
      continue;
    }

    const ownedMatch = line.match(
      /^[-*]\s*(?:\*\*)?(?:可动文件范围|可动文件|文件范围|owned_paths|files)(?:\*\*)?\s*[:：]\s*(.*)$/i
    );
    if (ownedMatch) {
      current.hasOwnedField = true;
      if (ownedMatch[1].trim()) current.ownedRawLines.push(ownedMatch[1].trim());
      current._collectingOwned = true;
      continue;
    }

    if (!current.title && line.trim() && !/^[-*>]/.test(line.trim())) {
      current.title = line.trim();
    }
  }
  flush();

  for (const m of milestones) {
    m.owned_paths = extractPaths(m.ownedRawLines.join('\n'));
    if (!m.title) m.title = m.id;
    delete m._collectingOwned;
    delete m.inHeaderArea;
    delete m.ownedRawLines;
  }
  return milestones;
}

function globToRegExp(pattern) {
  let out = '^';
  for (let i = 0; i < pattern.length; i += 1) {
    const ch = pattern[i];
    if (ch === '*') {
      if (pattern[i + 1] === '*') {
        out += '.*';
        i += 1;
      } else {
        out += '[^/]*';
      }
    } else if (ch === '?') {
      out += '[^/]';
    } else {
      out += ch.replace(/[.+^${}()|[\]\\]/g, '\\$&');
    }
  }
  out += '$';
  return new RegExp(out);
}

function stripTrailingGlob(p) {
  return p.replace(/\/+\*\*$/, '').replace(/\/+\*$/, '').replace(/\/+$/, '');
}

export function pathsOverlap(rawA, rawB) {
  const a = normalizePath(rawA);
  const b = normalizePath(rawB);
  if (!a || !b) return false;
  if (a === b) return true;

  const aIsDir = a.endsWith('/') || a.endsWith('/**') || a.endsWith('/*');
  const bIsDir = b.endsWith('/') || b.endsWith('/**') || b.endsWith('/*');
  const aBase = stripTrailingGlob(a);
  const bBase = stripTrailingGlob(b);

  if (aBase === bBase) return true;
  if (aIsDir && bBase.startsWith(`${aBase}/`)) return true;
  if (bIsDir && aBase.startsWith(`${bBase}/`)) return true;

  // Bare directory vs descendant file (e.g., "apps/api" vs "apps/api/preferences.ts")
  if (!a.includes('*') && b.startsWith(`${aBase}/`)) return true;
  if (!b.includes('*') && a.startsWith(`${bBase}/`)) return true;

  // Wildcard matching (e.g., "apps/web/PreferencesPanel.*" vs "apps/web/PreferencesPanel.tsx")
  const aHasGlob = /[*?]/.test(a);
  const bHasGlob = /[*?]/.test(b);
  if (aHasGlob && !bHasGlob && globToRegExp(a).test(b)) return true;
  if (bHasGlob && !aHasGlob && globToRegExp(b).test(a)) return true;

  // Two globs: compare static prefix up to first wildcard
  if (aHasGlob && bHasGlob) {
    const aDir = path.posix.dirname(a);
    const bDir = path.posix.dirname(b);
    if (aDir === bDir) {
      const aFile = path.posix.basename(a);
      const bFile = path.posix.basename(b);
      const aPrefix = aFile.split(/[*?]/)[0];
      const bPrefix = bFile.split(/[*?]/)[0];
      const aSuffix = aFile.split(/[*?]/).pop();
      const bSuffix = bFile.split(/[*?]/).pop();
      const prefixCompat = aPrefix.startsWith(bPrefix) || bPrefix.startsWith(aPrefix);
      const suffixCompat = aSuffix.endsWith(bSuffix) || bSuffix.endsWith(aSuffix);
      if (prefixCompat && suffixCompat) return true;
    }
  }
  return false;
}

export function analyzePlan(markdown, planName = 'plan') {
  const milestones = parseMilestones(markdown);
  const errors = [];
  const conflicts = [];

  if (milestones.length === 0) {
    return {
      plan: planName,
      total_milestones: 0,
      total_waves: 0,
      max_parallelism: 0,
      mode: 'none',
      waves: [],
      milestones: {},
      conflicts: [],
      errors: [],
    };
  }

  const byId = new Map();
  for (const m of milestones) {
    if (byId.has(m.id)) {
      errors.push({ code: 'DUPLICATE_MILESTONE', milestone: m.id, message: `重复的里程碑编号: ${m.id}` });
    }
    byId.set(m.id, m);

    if (!m.hasDepsField) {
      errors.push({
        code: 'MISSING_DEPENDS_ON',
        milestone: m.id,
        message: `${m.id} 缺少 Milestone 级「依赖」声明（须写在 ### Task-1 之前，无前置写「依赖：无」）`,
      });
    }
    if (!m.hasOwnedField || m.owned_paths.length === 0) {
      errors.push({
        code: 'MISSING_OWNED_PATHS',
        milestone: m.id,
        message: `${m.id} 缺少 Milestone 级「可动文件范围」声明（须写在 ### Task-1 之前）`,
      });
    }
  }

  for (const m of milestones) {
    for (const dep of m.depends_on) {
      if (dep === m.id) {
        errors.push({ code: 'SELF_DEPENDENCY', milestone: m.id, message: `${m.id} 不能依赖自身` });
      } else if (!byId.has(dep)) {
        errors.push({
          code: 'UNKNOWN_DEPENDENCY',
          milestone: m.id,
          dependency: dep,
          message: `${m.id} 依赖了不存在的节点: ${dep}`,
        });
      }
    }
  }

  // Topological Wave peeling (wave = max(deps) + 1)
  const waveOf = new Map();
  const waves = [];
  const remaining = new Set(milestones.map((m) => m.id));

  let waveNum = 1;
  while (remaining.size > 0) {
    const ready = [];
    for (const id of remaining) {
      const m = byId.get(id);
      const validDeps = m.depends_on.filter((d) => byId.has(d) && d !== id);
      if (validDeps.every((d) => waveOf.has(d))) {
        ready.push(m);
      }
    }
    if (ready.length === 0) {
      const cyclic = [...remaining].sort((a, b) => byId.get(a).num - byId.get(b).num);
      errors.push({
        code: 'DEPENDENCY_CYCLE',
        milestones: cyclic,
        message: `检测到循环依赖，涉及节点: ${cyclic.join(', ')}`,
      });
      break;
    }
    ready.sort((a, b) => a.num - b.num);
    for (const m of ready) {
      waveOf.set(m.id, waveNum);
      remaining.delete(m.id);
    }
    waves.push({
      wave: waveNum,
      parallel: ready.length > 1,
      milestones: ready.map((m) => m.id),
    });
    waveNum += 1;
  }

  // Same-Wave file ownership collision check
  for (const w of waves) {
    if (w.milestones.length < 2) continue;
    for (let i = 0; i < w.milestones.length; i += 1) {
      for (let j = i + 1; j < w.milestones.length; j += 1) {
        const mA = byId.get(w.milestones[i]);
        const mB = byId.get(w.milestones[j]);
        for (const pA of mA.owned_paths) {
          for (const pB of mB.owned_paths) {
            if (pathsOverlap(pA, pB)) {
              conflicts.push({
                code: 'FILE_CONFLICT',
                wave: w.wave,
                milestones: [mA.id, mB.id],
                paths: [pA, pB],
                message: `Wave ${w.wave} 并行冲突：${mA.id}（${pA}）与 ${mB.id}（${pB}）文件范围重叠。请把共享契约前移到前置 Wave，或加依赖边改为串行。`,
              });
            }
          }
        }
      }
    }
  }

  const maxParallelism = waves.reduce((acc, w) => Math.max(acc, w.milestones.length), 0);
  let mode = 'serial';
  if (maxParallelism > 1) {
    mode = waves.length === 1 ? 'parallel' : 'mixed';
  }

  const milestonesOut = {};
  for (const m of milestones.sort((a, b) => a.num - b.num)) {
    milestonesOut[m.id] = {
      title: m.title,
      wave: waveOf.get(m.id) ?? null,
      depends_on: m.depends_on,
      owned_paths: m.owned_paths,
    };
  }

  return {
    plan: planName,
    total_milestones: milestones.length,
    total_waves: waves.length,
    max_parallelism: maxParallelism,
    mode,
    waves,
    milestones: milestonesOut,
    conflicts,
    errors,
  };
}

function main() {
  const opts = parseArgs(process.argv.slice(2));
  if (!opts.planPath) {
    console.error('plan-graph.mjs: 用法: node plan-graph.mjs <plan.md> [--out <waves.json>] [--check-only]');
    process.exit(64);
  }
  const absPlan = path.resolve(opts.planPath);
  if (!fs.existsSync(absPlan)) {
    console.error(`plan-graph.mjs: 文件不存在: ${absPlan}`);
    process.exit(66);
  }

  const md = fs.readFileSync(absPlan, 'utf8');
  const planName = path.basename(absPlan, '.md');
  const result = analyzePlan(md, planName);

  const hasFatal = result.errors.length > 0 || result.conflicts.length > 0;
  if (hasFatal) {
    for (const e of result.errors) {
      console.error(`plan-graph.mjs: [ERROR/${e.code}] ${e.message}`);
    }
    for (const c of result.conflicts) {
      console.error(`plan-graph.mjs: [CONFLICT/${c.code}] ${c.message}`);
    }
    if (opts.outPath && fs.existsSync(opts.outPath)) {
      fs.unlinkSync(opts.outPath);
    }
    process.exit(1);
  }

  if (opts.outPath && !opts.checkOnly && result.total_milestones > 0) {
    fs.mkdirSync(path.dirname(path.resolve(opts.outPath)), { recursive: true });
    fs.writeFileSync(opts.outPath, `${JSON.stringify(result, null, 2)}\n`, 'utf8');
  }

  const summary = result.waves
    .map((w) => `Wave ${w.wave}: ${w.milestones.join(w.parallel ? ' ∥ ' : '')}`)
    .join(' → ');
  console.log(
    `plan-graph.mjs: OK (${result.mode}, ${result.total_milestones} milestones, ${result.total_waves} waves, max_parallelism=${result.max_parallelism})${summary ? ` | ${summary}` : ''}`
  );
}

const isDirect = process.argv[1] && path.resolve(process.argv[1]) === path.resolve(new URL(import.meta.url).pathname);
if (isDirect) {
  main();
}
