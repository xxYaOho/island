#!/usr/bin/env node
import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { decideWithJev } from './jev-decide.mjs';

function parseArgs(argv) {
  const opts = {
    runDir: null,
    jevUrl: process.env.EVAL_JEV_URL || null,
    jevModel: process.env.EVAL_JEV_MODEL || 'jev-style-qwen3.5-2b-decision-mlx',
    minConfidence: 0.75,
    swapCheck: false,
    cases: null,
  };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--run-dir') opts.runDir = argv[++i];
    else if (a === '--jev-url') opts.jevUrl = argv[++i];
    else if (a === '--jev-model') opts.jevModel = argv[++i];
    else if (a === '--min-confidence') opts.minConfidence = Number(argv[++i]);
    else if (a === '--swap-check') opts.swapCheck = true;
    else if (a === '--cases') opts.cases = new Set(argv[++i].split(',').map((s) => s.trim()).filter(Boolean));
  }
  return opts;
}

function resolveTarget(spec, workDir, outputDir) {
  if (spec.startsWith('output:')) return path.join(outputDir, spec.slice('output:'.length));
  if (spec.startsWith('work:')) return path.join(workDir, spec.slice('work:'.length));
  return path.join(workDir, spec);
}

function readTargetExcerpt(spec, workDir, outputDir, maxChars = 6000) {
  const full = resolveTarget(spec, workDir, outputDir);
  if (!fs.existsSync(full)) return null;
  const text = fs.readFileSync(full, 'utf8');
  return text.length > maxChars ? `${text.slice(0, maxChars)}\n...[truncated]` : text;
}

function loadManualOverlay(runDir) {
  const p = path.join(runDir, 'manual-grades.json');
  const map = new Map();
  if (!fs.existsSync(p)) return map;
  const raw = JSON.parse(fs.readFileSync(p, 'utf8'));
  for (const e of raw.entries || []) {
    const key = `${e.arm}|${e.case_id}|${e.trial}|${e.bucket}|${e.check_id}`;
    map.set(key, e);
  }
  return map;
}

async function evalCheck(check, ctx, opts, manualMap, bucket) {
  const manualKey = `${ctx.arm}|${ctx.caseId}|${ctx.trial}|${bucket}|${check.id}`;
  if (manualMap.has(manualKey)) {
    const m = manualMap.get(manualKey);
    return {
      id: check.id,
      type: check.type,
      grader: 'L3:manual',
      status: 'DECIDED',
      passed: Boolean(m.passed),
      evidence: m.evidence || 'manual/blind judge override',
    };
  }

  if (check.type === 'command') {
    const r = spawnSync('sh', ['-c', check.command], {
      cwd: ctx.workDir,
      encoding: 'utf8',
      timeout: check.timeout_ms || 30000,
      env: { ...process.env, WORK_DIR: ctx.workDir, OUTPUT_DIR: ctx.outputDir },
    });
    const out = `${r.stdout || ''}${r.stderr ? '\n' + r.stderr : ''}`.trim().slice(0, 400);
    return {
      id: check.id,
      type: 'command',
      grader: 'L1:deterministic',
      status: 'DECIDED',
      passed: r.status === 0,
      evidence: `exit=${r.status}${out ? ` | ${out}` : ''}`,
    };
  }

  if (check.type === 'file_exists') {
    const full = resolveTarget(check.path, ctx.workDir, ctx.outputDir);
    const ok = fs.existsSync(full);
    return {
      id: check.id,
      type: 'file_exists',
      grader: 'L1:deterministic',
      status: 'DECIDED',
      passed: ok,
      evidence: ok ? `exists: ${check.path}` : `missing: ${check.path}`,
    };
  }

  if (check.type === 'regex' || check.type === 'not_regex') {
    const text = readTargetExcerpt(check.target, ctx.workDir, ctx.outputDir, 100000);
    if (text == null) {
      return {
        id: check.id,
        type: check.type,
        grader: 'L1:deterministic',
        status: 'DECIDED',
        passed: false,
        evidence: `missing target: ${check.target}`,
      };
    }
    const re = new RegExp(check.pattern, check.flags || 'm');
    const matched = re.test(text);
    const passed = check.type === 'regex' ? matched : !matched;
    return {
      id: check.id,
      type: check.type,
      grader: 'L1:deterministic',
      status: 'DECIDED',
      passed,
      evidence: `${check.type} /${check.pattern}/ => ${matched ? 'matched' : 'not matched'}`,
    };
  }

  if (check.type === 'jev') {
    if (!opts.jevUrl) {
      return {
        id: check.id,
        type: 'jev',
        grader: 'L2:jev',
        status: 'NEEDS_REVIEW',
        passed: null,
        evidence: 'EVAL_JEV_URL not configured; queued for L3 blind/manual review',
      };
    }
    const targetList = Array.isArray(check.targets) ? check.targets : [check.target];
    const parts = [];
    for (const t of targetList) {
      const txt = readTargetExcerpt(t, ctx.workDir, ctx.outputDir);
      if (txt == null) {
        return {
          id: check.id,
          type: 'jev',
          grader: 'L2:jev',
          status: 'DECIDED',
          passed: false,
          evidence: `missing target for Jev: ${t}`,
        };
      }
      parts.push(`[${t}]\n${txt}`);
    }
    const jevRes = await decideWithJev({
      state: parts.join('\n\n'),
      question: check.question,
      options: check.options,
      url: opts.jevUrl,
      model: opts.jevModel,
      minConfidence: check.min_confidence ?? opts.minConfidence,
      swapCheck: check.swap_check ?? opts.swapCheck,
    });
    if (jevRes.status === 'DECIDED') {
      return {
        id: check.id,
        type: 'jev',
        grader: 'L2:jev',
        status: 'DECIDED',
        passed: jevRes.choice === check.expected,
        confidence: jevRes.confidence,
        probs: jevRes.probs,
        latency_ms: jevRes.latency_ms,
        evidence: `choice=${jevRes.choice} (expected=${check.expected}, conf=${jevRes.confidence})`,
      };
    }
    return {
      id: check.id,
      type: 'jev',
      grader: 'L2:jev',
      status: 'NEEDS_REVIEW',
      passed: null,
      confidence: jevRes.confidence ?? null,
      probs: jevRes.probs ?? null,
      evidence: `Jev ${jevRes.status}: ${jevRes.reason || jevRes.error || 'review required'}`,
    };
  }

  return {
    id: check.id,
    type: check.type || 'manual',
    grader: 'L3:manual',
    status: 'NEEDS_REVIEW',
    passed: null,
    evidence: check.criteria || 'Manual / blind judge review required',
  };
}

async function main() {
  const opts = parseArgs(process.argv.slice(2));
  if (!opts.runDir) {
    console.error('Usage: node grade.mjs --run-dir <run-dir> [--jev-url URL] [--jev-model ID] [--min-confidence 0.75] [--swap-check]');
    process.exit(2);
  }
  const runDir = path.resolve(opts.runDir);
  const manifest = JSON.parse(fs.readFileSync(path.join(runDir, 'run-manifest.json'), 'utf8'));
  const suite = JSON.parse(fs.readFileSync(manifest.suite_path, 'utf8'));
  const suiteCaseMap = new Map(suite.cases.map((c) => [c.id, c]));
  const manualMap = loadManualOverlay(runDir);

  const grades = {
    run_id: manifest.run_id,
    graded_at: new Date().toISOString(),
    jev_url: opts.jevUrl,
    arms: {},
  };

  let totalPassed = 0;
  let totalFailed = 0;
  let totalReview = 0;

  for (const [armName, armMeta] of Object.entries(manifest.arms)) {
    if (armMeta.reused) {
      const reused = JSON.parse(fs.readFileSync(path.join(runDir, 'reused', `${armName}.json`), 'utf8'));
      grades.arms[armName] = {
        ...reused.grades,
        reused: true,
        stale: reused.stale,
        stale_reasons: reused.stale_reasons,
        source: `${reused.source_run}:${reused.source_arm}`,
      };
      continue;
    }

    const casesOut = {};
    for (const ci of manifest.cases) {
      if (opts.cases && !opts.cases.has(ci.id)) continue;
      const spec = suiteCaseMap.get(ci.id);
      const trialsOut = [];
      for (const tm of armMeta.cases[ci.id].trials) {
        const trialDir = path.dirname(tm.output_dir);
        const skipPath = path.join(trialDir, 'skipped.json');
        const timingPath = path.join(trialDir, 'timing.json');
        const timing = fs.existsSync(timingPath)
          ? JSON.parse(fs.readFileSync(timingPath, 'utf8'))
          : { total_tokens: null, duration_ms: null };

        if (fs.existsSync(skipPath)) {
          const sk = JSON.parse(fs.readFileSync(skipPath, 'utf8'));
          trialsOut.push({
            trial: tm.trial,
            status: 'SKIPPED_UPSTREAM',
            upstream_case: sk.upstream_case,
            outcome_passed: false,
            outcome_checks: [],
            process_observations: [],
            timing,
          });
          continue;
        }

        const ctx = { arm: armName, caseId: ci.id, trial: tm.trial, workDir: tm.work_dir, outputDir: tm.output_dir };
        const outcomeResults = [];
        for (const chk of spec.outcome_checks || []) {
          const r = await evalCheck(chk, ctx, opts, manualMap, 'outcome_checks');
          outcomeResults.push(r);
          if (r.status === 'NEEDS_REVIEW') totalReview++;
          else if (r.passed) totalPassed++;
          else totalFailed++;
        }

        const processResults = [];
        for (const chk of spec.process_observations || []) {
          const r = await evalCheck(chk, ctx, opts, manualMap, 'process_observations');
          processResults.push(r);
        }

        const hasReview = outcomeResults.some((r) => r.status === 'NEEDS_REVIEW');
        const allPass = !hasReview && outcomeResults.every((r) => r.passed === true);

        trialsOut.push({
          trial: tm.trial,
          status: hasReview ? 'NEEDS_REVIEW' : 'GRADED',
          outcome_passed: hasReview ? null : allPass,
          outcome_checks: outcomeResults,
          process_observations: processResults,
          timing,
          output_dir: path.relative(runDir, tm.output_dir),
        });
      }
      casesOut[ci.id] = { trials: trialsOut };
    }
    grades.arms[armName] = { reused: false, stale: false, cases: casesOut };
  }

  fs.writeFileSync(path.join(runDir, 'grades.json'), JSON.stringify(grades, null, 2));
  console.log(`[GRADE] ${manifest.run_id}: outcome_checks passed=${totalPassed}, failed=${totalFailed}, needs_review=${totalReview}`);
}

main();
