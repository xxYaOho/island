#!/usr/bin/env node
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

function parseArgs(argv) {
  const opts = {
    seedStage: false,
    suite: null,
    out: null,
    runDir: null,
    arm: null,
    caseId: null,
    trial: 1,
    arms: ['with_skill', 'without_skill'],
    skillDir: null,
    oldSkillDir: null,
    reuseBaselines: [],
    allowStale: false,
    preferFrozenSeed: false,
    cases: null,
    trials: 1,
    model: 'unknown',
    harness: 'unknown',
  };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--seed-stage') opts.seedStage = true;
    else if (a === '--suite') opts.suite = argv[++i];
    else if (a === '--out') opts.out = argv[++i];
    else if (a === '--run-dir') opts.runDir = argv[++i];
    else if (a === '--arm') opts.arm = argv[++i];
    else if (a === '--case') opts.caseId = argv[++i];
    else if (a === '--trial') opts.trial = Number(argv[++i]);
    else if (a === '--arms') opts.arms = argv[++i].split(',').map((s) => s.trim()).filter(Boolean);
    else if (a === '--skill-dir') opts.skillDir = argv[++i];
    else if (a === '--old-skill-dir') opts.oldSkillDir = argv[++i];
    else if (a === '--reuse-baseline') opts.reuseBaselines.push(argv[++i]);
    else if (a === '--allow-stale') opts.allowStale = true;
    else if (a === '--prefer-frozen-seed') opts.preferFrozenSeed = true;
    else if (a === '--cases') opts.cases = new Set(argv[++i].split(',').map((s) => s.trim()).filter(Boolean));
    else if (a === '--trials') opts.trials = Number(argv[++i]);
    else if (a === '--model') opts.model = argv[++i];
    else if (a === '--harness') opts.harness = argv[++i];
  }
  return opts;
}

function hashDirectory(dirPath) {
  if (!dirPath || !fs.existsSync(dirPath)) return null;
  const hash = crypto.createHash('sha256');
  const walk = (d) => {
    const items = fs.readdirSync(d, { withFileTypes: true }).sort((a, b) => a.name.localeCompare(b.name));
    for (const it of items) {
      if (it.name === '.DS_Store' || it.name === 'node_modules' || it.name === '.git') continue;
      const full = path.join(d, it.name);
      const rel = path.relative(dirPath, full);
      if (it.isDirectory()) {
        hash.update(`D:${rel}\n`);
        walk(full);
      } else {
        hash.update(`F:${rel}\n`);
        hash.update(fs.readFileSync(full));
        hash.update('\n');
      }
    }
  };
  walk(dirPath);
  return hash.digest('hex').slice(0, 16);
}

function hashCase(c, suiteDir, seedMode) {
  const hash = crypto.createHash('sha256');
  hash.update(JSON.stringify({
    id: c.id,
    prompt: c.prompt,
    depends_on: c.depends_on || null,
    seed_mode: seedMode,
    outcome_checks: c.outcome_checks || [],
  }));
  const fixturePath = c.fixture ? path.resolve(suiteDir, c.fixture) : null;
  const frozenPath = seedMode === 'frozen_seed' && c.frozen_seed ? path.resolve(suiteDir, c.frozen_seed) : null;
  if (fixturePath) hash.update(`FIXTURE:${hashDirectory(fixturePath) || 'missing'}`);
  if (frozenPath) hash.update(`FROZEN:${hashDirectory(frozenPath) || 'missing'}`);
  return hash.digest('hex').slice(0, 16);
}

function copyDirClean(src, dest) {
  fs.mkdirSync(dest, { recursive: true });
  for (const it of fs.readdirSync(src, { withFileTypes: true })) {
    if (it.name === '.DS_Store' || it.name === '.git') continue;
    const s = path.join(src, it.name);
    const d = path.join(dest, it.name);
    if (it.isDirectory()) copyDirClean(s, d);
    else fs.copyFileSync(s, d);
  }
}

function computeWaves(cases, selectedIds) {
  const map = new Map(cases.map((c) => [c.id, c]));
  const waveMemo = new Map();
  const visiting = new Set();

  const getWave = (id) => {
    if (waveMemo.has(id)) return waveMemo.get(id);
    if (visiting.has(id)) throw new Error(`Cycle detected in depends_on at "${id}"`);
    visiting.add(id);
    const c = map.get(id);
    let w = 0;
    if (c.depends_on && selectedIds.has(c.depends_on)) {
      w = getWave(c.depends_on) + 1;
    }
    visiting.delete(id);
    waveMemo.set(id, w);
    return w;
  };

  for (const c of cases) getWave(c.id);
  const grouped = new Map();
  for (const c of cases) {
    const w = waveMemo.get(c.id);
    if (!grouped.has(w)) grouped.set(w, []);
    grouped.get(w).push(c.id);
  }
  return [...grouped.entries()].sort((a, b) => a[0] - b[0]).map(([wave, ids]) => ({ wave, cases: ids }));
}

function runSeedStage(opts) {
  if (!opts.runDir || !opts.arm || !opts.caseId) {
    console.error('Usage: node prepare-run.mjs --seed-stage --run-dir <dir> --arm <arm> --case <case-id> [--trial 1]');
    process.exit(2);
  }
  const runDir = path.resolve(opts.runDir);
  const manifest = JSON.parse(fs.readFileSync(path.join(runDir, 'run-manifest.json'), 'utf8'));
  const caseEntry = manifest.cases.find((c) => c.id === opts.caseId);
  if (!caseEntry || !caseEntry.depends_on) {
    console.error(`Case "${opts.caseId}" has no depends_on`);
    process.exit(2);
  }
  const upId = caseEntry.depends_on;
  const gradesPath = path.join(runDir, 'grades.json');
  let upstreamFailed = false;
  if (fs.existsSync(gradesPath)) {
    const grades = JSON.parse(fs.readFileSync(gradesPath, 'utf8'));
    const upTrial = grades.arms?.[opts.arm]?.cases?.[upId]?.trials?.find((t) => t.trial === opts.trial);
    if (upTrial && (upTrial.status === 'SKIPPED_UPSTREAM' || upTrial.outcome_passed === false)) {
      upstreamFailed = true;
    }
  }

  const downMeta = manifest.arms[opts.arm]?.cases?.[opts.caseId]?.trials?.find((t) => t.trial === opts.trial);
  const upMeta = manifest.arms[opts.arm]?.cases?.[upId]?.trials?.find((t) => t.trial === opts.trial);
  if (!downMeta || !upMeta) {
    console.error('Missing trial metadata in run-manifest.json');
    process.exit(2);
  }

  if (upstreamFailed) {
    const skipFile = path.join(path.dirname(downMeta.output_dir), 'skipped.json');
    fs.writeFileSync(skipFile, JSON.stringify({ status: 'SKIPPED_UPSTREAM', upstream_case: upId }, null, 2));
    console.log(JSON.stringify({ seeded: false, status: 'SKIPPED_UPSTREAM', upstream_case: upId }));
    return;
  }

  const copied = [];
  if (Array.isArray(caseEntry.seed_paths) && caseEntry.seed_paths.length > 0) {
    for (const rel of caseEntry.seed_paths) {
      const fromOut = path.join(upMeta.output_dir, rel);
      const fromWork = path.join(upMeta.work_dir, rel);
      const src = fs.existsSync(fromOut) ? fromOut : fs.existsSync(fromWork) ? fromWork : null;
      if (!src) throw new Error(`Seed path "${rel}" not found in upstream ${upId}`);
      const dest = path.join(downMeta.work_dir, rel);
      fs.mkdirSync(path.dirname(dest), { recursive: true });
      if (fs.statSync(src).isDirectory()) copyDirClean(src, dest);
      else fs.copyFileSync(src, dest);
      copied.push(rel);
    }
  } else if (fs.existsSync(upMeta.output_dir)) {
    copyDirClean(upMeta.output_dir, downMeta.work_dir);
    copied.push('(all upstream outputs)');
  }
  console.log(JSON.stringify({ seeded: true, upstream_case: upId, copied, work_dir: downMeta.work_dir }));
}

function main() {
  const opts = parseArgs(process.argv.slice(2));
  if (opts.seedStage) {
    runSeedStage(opts);
    return;
  }
  if (!opts.suite || !opts.out) {
    console.error('Usage: node prepare-run.mjs --suite <suite.json> --out <run-dir> [options]');
    process.exit(2);
  }

  const suitePath = path.resolve(opts.suite);
  const suiteDir = path.dirname(suitePath);
  const suite = JSON.parse(fs.readFileSync(suitePath, 'utf8'));
  const selectedCases = opts.cases ? suite.cases.filter((c) => opts.cases.has(c.id)) : suite.cases;
  const selectedIds = new Set(selectedCases.map((c) => c.id));

  const caseInfo = selectedCases.map((c) => {
    let seedMode = 'independent';
    if (c.depends_on) {
      if (opts.preferFrozenSeed && c.frozen_seed) seedMode = 'frozen_seed';
      else if (selectedIds.has(c.depends_on)) seedMode = 'live_chain';
      else if (c.frozen_seed) seedMode = 'frozen_seed';
      else throw new Error(`Case "${c.id}" depends_on "${c.depends_on}" which is not selected and has no frozen_seed`);
    }
    return {
      id: c.id,
      name: c.name || c.id,
      depends_on: seedMode === 'live_chain' ? c.depends_on : null,
      seed_mode: seedMode,
      seed_paths: c.seed_paths || [],
      fixture_hash: hashCase(c, suiteDir, seedMode),
    };
  });

  const waves = computeWaves(
    caseInfo.map((c) => ({ id: c.id, depends_on: c.depends_on })),
    selectedIds
  );

  const reuseMap = new Map();
  for (const spec of opts.reuseBaselines) {
    const eq = spec.indexOf('=');
    if (eq === -1) throw new Error(`Invalid --reuse-baseline "${spec}", expected arm=prevRunDir[:prevArm]`);
    const targetArm = spec.slice(0, eq).trim();
    const rhs = spec.slice(eq + 1).trim();
    const lastColon = rhs.lastIndexOf(':');
    let prevDir = rhs;
    let prevArm = targetArm;
    if (lastColon > 1 && !fs.existsSync(rhs)) {
      prevDir = rhs.slice(0, lastColon);
      prevArm = rhs.slice(lastColon + 1);
    }
    reuseMap.set(targetArm, { prevDir: path.resolve(prevDir), prevArm });
  }

  const runDir = path.resolve(opts.out);
  const runId = path.basename(runDir);
  const sandboxRoot = path.join(os.tmpdir(), `go-eval-${runId}-${Date.now().toString(36)}`);
  fs.mkdirSync(runDir, { recursive: true });

  const armsManifest = {};
  for (const arm of opts.arms) {
    if (reuseMap.has(arm)) {
      const { prevDir, prevArm } = reuseMap.get(arm);
      const prevManifest = JSON.parse(fs.readFileSync(path.join(prevDir, 'run-manifest.json'), 'utf8'));
      const prevGrades = JSON.parse(fs.readFileSync(path.join(prevDir, 'grades.json'), 'utf8'));
      const prevArmGrades = prevGrades.arms?.[prevArm];
      if (!prevArmGrades) throw new Error(`Arm "${prevArm}" not found in ${prevDir}/grades.json`);

      const staleReasons = [];
      if (prevManifest.model !== opts.model) {
        staleReasons.push(`model mismatch: cached=${prevManifest.model}, current=${opts.model}`);
      }
      if ((prevManifest.trials || 1) < opts.trials) {
        staleReasons.push(`trials insufficient: cached=${prevManifest.trials}, current=${opts.trials}`);
      }
      for (const ci of caseInfo) {
        const prevCase = prevManifest.cases.find((x) => x.id === ci.id);
        if (!prevCase) staleReasons.push(`case "${ci.id}" missing in cached baseline`);
        else if (prevCase.fixture_hash !== ci.fixture_hash) {
          staleReasons.push(`case "${ci.id}" fixture/prompt hash changed`);
        }
      }

      if (staleReasons.length > 0 && !opts.allowStale) {
        console.error(`[BASELINE_STALE] Cannot reuse "${arm}" from ${prevDir}:${prevArm}:`);
        for (const r of staleReasons) console.error(`  - ${r}`);
        console.error('Re-run this baseline fresh or pass --allow-stale to mark stale explicitly.');
        process.exit(1);
      }

      fs.mkdirSync(path.join(runDir, 'reused'), { recursive: true });
      fs.writeFileSync(
        path.join(runDir, 'reused', `${arm}.json`),
        JSON.stringify(
          {
            source_run: prevDir,
            source_arm: prevArm,
            source_model: prevManifest.model,
            skill_hash: prevManifest.arms?.[prevArm]?.skill_hash || 'unknown',
            stale: staleReasons.length > 0,
            stale_reasons: staleReasons,
            grades: prevArmGrades,
          },
          null,
          2
        )
      );

      armsManifest[arm] = {
        reused: true,
        source: `${prevDir}:${prevArm}`,
        stale: staleReasons.length > 0,
        stale_reasons: staleReasons,
        skill_hash: prevManifest.arms?.[prevArm]?.skill_hash || 'unknown',
      };
      continue;
    }

    const armSkillDir =
      arm === 'without_skill'
        ? null
        : arm === 'old_skill'
          ? opts.oldSkillDir && path.resolve(opts.oldSkillDir)
          : opts.skillDir && path.resolve(opts.skillDir);

    const casesMap = {};
    for (const c of selectedCases) {
      const ci = caseInfo.find((x) => x.id === c.id);
      const trialsArr = [];
      for (let t = 1; t <= opts.trials; t++) {
        const workDir = path.join(sandboxRoot, arm, c.id, `trial-${t}`, 'work');
        const outputDir = path.join(runDir, 'arms', arm, c.id, `trial-${t}`, 'outputs');
        fs.mkdirSync(workDir, { recursive: true });
        fs.mkdirSync(outputDir, { recursive: true });

        if (c.fixture) {
          copyDirClean(path.resolve(suiteDir, c.fixture), workDir);
        }
        if (ci.seed_mode === 'frozen_seed' && c.frozen_seed) {
          copyDirClean(path.resolve(suiteDir, c.frozen_seed), workDir);
        }
        trialsArr.push({ trial: t, work_dir: workDir, output_dir: outputDir });
      }
      casesMap[c.id] = { trials: trialsArr };
    }

    armsManifest[arm] = {
      reused: false,
      stale: false,
      skill_dir: armSkillDir,
      skill_hash: armSkillDir ? hashDirectory(armSkillDir) : 'none',
      cases: casesMap,
    };
  }

  const manifest = {
    run_id: runId,
    created_at: new Date().toISOString(),
    suite_path: suitePath,
    skill_name: suite.skill_name,
    model: opts.model,
    harness: opts.harness,
    trials: opts.trials,
    sandbox_root: sandboxRoot,
    waves,
    cases: caseInfo,
    arms: armsManifest,
  };

  fs.writeFileSync(path.join(runDir, 'run-manifest.json'), JSON.stringify(manifest, null, 2));
  console.log(
    JSON.stringify(
      {
        run_dir: runDir,
        sandbox_root: sandboxRoot,
        waves,
        arms: Object.fromEntries(
          Object.entries(armsManifest).map(([k, v]) => [k, v.reused ? `reused(${v.stale ? 'STALE' : 'valid'})` : 'fresh'])
        ),
      },
      null,
      2
    )
  );
}

main();
