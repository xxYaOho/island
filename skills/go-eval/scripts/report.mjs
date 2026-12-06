#!/usr/bin/env node
import fs from 'node:fs';
import path from 'node:path';

function parseArgs(argv) {
  const opts = { runDir: null, baseline: null, candidate: null };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--run-dir') opts.runDir = argv[++i];
    else if (a === '--baseline') opts.baseline = argv[++i];
    else if (a === '--candidate') opts.candidate = argv[++i];
  }
  return opts;
}

const pct = (n) => (n == null ? 'N/A' : `${(n * 100).toFixed(1)}%`);
const fmtDeltaPct = (a, b) => {
  if (a == null || b == null) return 'N/A';
  const d = (a - b) * 100;
  return `${d >= 0 ? '+' : ''}${d.toFixed(1)}pp`;
};
const fmtNum = (n) => (n == null ? 'N/A' : Math.round(n).toLocaleString('en-US'));
const fmtDeltaRel = (a, b) => {
  if (a == null || b == null || b === 0) return 'N/A';
  const d = ((a - b) / b) * 100;
  return `${d >= 0 ? '+' : ''}${d.toFixed(1)}%`;
};

function summarizeArm(armData, caseIds) {
  let outPass = 0;
  let outTotal = 0;
  let outReview = 0;
  let procPass = 0;
  let procTotal = 0;
  let casesPassK = 0;
  let casesEvaluated = 0;
  let casesSkipped = 0;
  const tokens = [];
  const durs = [];
  const perCase = {};

  for (const cid of caseIds) {
    const trials = armData.cases?.[cid]?.trials || [];
    if (trials.length === 0) continue;
    casesEvaluated++;
    let allTrialsPass = true;
    let caseReview = false;
    let skipped = false;

    for (const tr of trials) {
      if (tr.timing?.total_tokens != null) tokens.push(tr.timing.total_tokens);
      if (tr.timing?.duration_ms != null) durs.push(tr.timing.duration_ms);
      if (tr.status === 'SKIPPED_UPSTREAM') {
        skipped = true;
        allTrialsPass = false;
        continue;
      }
      if (tr.outcome_passed === null) {
        caseReview = true;
        allTrialsPass = false;
      } else if (!tr.outcome_passed) {
        allTrialsPass = false;
      }
      for (const c of tr.outcome_checks || []) {
        if (c.status === 'NEEDS_REVIEW') outReview++;
        else {
          outTotal++;
          if (c.passed) outPass++;
        }
      }
      for (const p of tr.process_observations || []) {
        if (p.status !== 'NEEDS_REVIEW') {
          procTotal++;
          if (p.passed) procPass++;
        }
      }
    }
    if (allTrialsPass) casesPassK++;
    if (skipped) casesSkipped++;
    perCase[cid] = {
      passK: allTrialsPass,
      review: caseReview,
      skipped,
      trials,
    };
  }

  return {
    outcomeRate: outTotal > 0 ? outPass / outTotal : null,
    outcomePass: outPass,
    outcomeTotal: outTotal,
    outcomeReview: outReview,
    passKRate: casesEvaluated > 0 ? casesPassK / casesEvaluated : null,
    casesPassK,
    casesEvaluated,
    casesSkipped,
    processRate: procTotal > 0 ? procPass / procTotal : null,
    avgTokens: tokens.length > 0 ? tokens.reduce((a, b) => a + b, 0) / tokens.length : null,
    avgDurMs: durs.length > 0 ? durs.reduce((a, b) => a + b, 0) / durs.length : null,
    reused: Boolean(armData.reused),
    stale: Boolean(armData.stale),
    staleReasons: armData.stale_reasons || [],
    source: armData.source || null,
    perCase,
  };
}

function detectNonDiscriminating(baseSum, candSum, caseIds) {
  const hits = [];
  for (const cid of caseIds) {
    const bTrials = baseSum.perCase[cid]?.trials || [];
    const cTrials = candSum.perCase[cid]?.trials || [];
    if (!bTrials.length || !cTrials.length) continue;
    const checkIds = new Set(cTrials.flatMap((t) => (t.outcome_checks || []).map((x) => x.id)));
    for (const id of checkIds) {
      const bAll = bTrials.every((t) => t.outcome_checks?.find((x) => x.id === id)?.passed === true);
      const cAll = cTrials.every((t) => t.outcome_checks?.find((x) => x.id === id)?.passed === true);
      if (bAll && cAll) hits.push(`${cid}/${id}`);
    }
  }
  return hits;
}

function decideVerdict(baseSum, candSum) {
  if (candSum.outcomeReview > 0 || (baseSum && baseSum.outcomeReview > 0)) {
    return { verdict: 'INCONCLUSIVE', reason: '存在待复核的 NEEDS_REVIEW 断言' };
  }
  if (baseSum && baseSum.stale) {
    return { verdict: 'INCONCLUSIVE', reason: '复用了指纹过期（STALE）的基线，仅作参考' };
  }
  if (!baseSum) {
    return {
      verdict: candSum.outcomeRate === 1 ? 'KEEP' : 'INCONCLUSIVE',
      reason: '单臂基线记录，无对照组',
    };
  }
  const delta = (candSum.outcomeRate ?? 0) - (baseSum.outcomeRate ?? 0);
  const tokDelta =
    candSum.avgTokens != null && baseSum.avgTokens != null && baseSum.avgTokens > 0
      ? (candSum.avgTokens - baseSum.avgTokens) / baseSum.avgTokens
      : null;

  if (delta < -0.001) return { verdict: 'REGRESS', reason: `结果通过率下降 ${fmtDeltaPct(candSum.outcomeRate, baseSum.outcomeRate)}` };
  if (delta > 0.001) return { verdict: 'KEEP', reason: `结果通过率提升 ${fmtDeltaPct(candSum.outcomeRate, baseSum.outcomeRate)}` };
  if (tokDelta != null && tokDelta <= -0.1) {
    return { verdict: 'KEEP', reason: `结果持平且平均 token 下降 ${Math.abs(tokDelta * 100).toFixed(1)}%（减法消融成立）` };
  }
  if (tokDelta != null && tokDelta > 0.05) {
    return { verdict: 'TRIM', reason: `结果无增益且 token 增加 ${(tokDelta * 100).toFixed(1)}%（疑似 No-Op / 仪式税）` };
  }
  return { verdict: 'TRIM', reason: '结果与基线无差异，建议核查是否存在 No-Op 规则' };
}

function main() {
  const opts = parseArgs(process.argv.slice(2));
  if (!opts.runDir) {
    console.error('Usage: node report.mjs --run-dir <run-dir> [--baseline <arm>] [--candidate <arm>]');
    process.exit(2);
  }
  const runDir = path.resolve(opts.runDir);
  const manifest = JSON.parse(fs.readFileSync(path.join(runDir, 'run-manifest.json'), 'utf8'));
  const grades = JSON.parse(fs.readFileSync(path.join(runDir, 'grades.json'), 'utf8'));
  const armNames = Object.keys(grades.arms);
  const caseIds = manifest.cases.map((c) => c.id);

  const baselineName =
    opts.baseline ||
    (armNames.includes('old_skill') ? 'old_skill' : armNames.includes('without_skill') ? 'without_skill' : null);
  const candidateName =
    opts.candidate ||
    (armNames.includes('with_skill') ? 'with_skill' : armNames.find((a) => a !== baselineName) || armNames[0]);

  const summaries = Object.fromEntries(
    armNames.map((a) => [a, summarizeArm(grades.arms[a], caseIds)])
  );
  const baseSum = baselineName ? summaries[baselineName] : null;
  const candSum = summaries[candidateName];
  const { verdict, reason } = decideVerdict(baseSum, candSum);
  const nonDisc = baseSum ? detectNonDiscriminating(baseSum, candSum, caseIds) : [];

  const brief = [];
  brief.push(`## Eval Brief — ${manifest.skill_name} (${manifest.run_id})`);
  brief.push(`**结论：${verdict}** — ${reason}（model: \`${manifest.model}\`, harness: \`${manifest.harness}\`, trials: ${manifest.trials}）`);
  brief.push('');
  brief.push('| Arm | Outcome | pass^k | Process (观测) | Avg Tokens | Avg Time | 来源 |');
  brief.push('|---|---:|---:|---:|---:|---:|---|');
  for (const a of armNames) {
    const s = summaries[a];
    const src = s.reused ? (s.stale ? 'reused(STALE)' : 'reused(valid)') : 'fresh';
    const skipNote = s.casesSkipped > 0 ? `, ${s.casesSkipped} skipped` : '';
    brief.push(
      `| \`${a}\` | ${pct(s.outcomeRate)} (${s.outcomePass}/${s.outcomeTotal}) | ${pct(s.passKRate)} (${s.casesPassK}/${s.casesEvaluated}${skipNote}) | ${pct(s.processRate)} | ${fmtNum(s.avgTokens)} | ${s.avgDurMs != null ? `${(s.avgDurMs / 1000).toFixed(1)}s` : 'N/A'} | ${src} |`
    );
  }
  if (baseSum) {
    brief.push(
      `| **Delta (${candidateName} vs ${baselineName})** | **${fmtDeltaPct(candSum.outcomeRate, baseSum.outcomeRate)}** | **${fmtDeltaPct(candSum.passKRate, baseSum.passKRate)}** | ${fmtDeltaPct(candSum.processRate, baseSum.processRate)} | **${fmtDeltaRel(candSum.avgTokens, baseSum.avgTokens)}** | ${fmtDeltaRel(candSum.avgDurMs, baseSum.avgDurMs)} | — |`
    );
  }

  const anomalies = [];
  for (const cid of caseIds) {
    const c = candSum.perCase[cid];
    const b = baseSum?.perCase[cid];
    if (c?.skipped) anomalies.push(`- \`${cid}\`: SKIPPED_UPSTREAM（上游阶段未通过）`);
    else if (c?.review) anomalies.push(`- \`${cid}\`: 存在 NEEDS_REVIEW 项待补判`);
    else if (b && c && c.passK !== b.passK) {
      anomalies.push(`- \`${cid}\`: ${c.passK ? '胜出（Baseline 失败 → Candidate 通过）' : '退化（Baseline 通过 → Candidate 失败）'}`);
    } else if (c && !c.passK) {
      anomalies.push(`- \`${cid}\`: Candidate 失败`);
    }
  }
  if (anomalies.length > 0) {
    brief.push('', '**差异与异常：**', ...anomalies);
  }
  if (nonDisc.length > 0) {
    brief.push('', `**无区分度检查（两臂均 100% 通过，提示排查 No-Op）：** ${nonDisc.join(', ')}`);
  }
  brief.push('', `完整报告：\`${path.join(runDir, 'report.md')}\``);

  const reportLines = [
    ...brief,
    '',
    '---',
    '',
    '## 运行指纹',
    `- Suite: \`${manifest.suite_path}\``,
    `- Sandbox Root: \`${manifest.sandbox_root}\``,
    ...armNames.map((a) => {
      const m = manifest.arms[a];
      const extra = m.reused ? ` | reused from \`${m.source}\`${m.stale ? ` | STALE: ${m.stale_reasons.join('; ')}` : ''}` : '';
      return `- Arm \`${a}\`: skill_hash=\`${m.skill_hash}\`${extra}`;
    }),
    '',
    '## 逐用例明细',
  ];

  for (const ci of manifest.cases) {
    reportLines.push('', `### ${ci.id} — ${ci.name} (\`${ci.seed_mode}\`, fixture_hash=\`${ci.fixture_hash}\`)`);
    for (const a of armNames) {
      const trs = grades.arms[a]?.cases?.[ci.id]?.trials || [];
      for (const tr of trs) {
        reportLines.push(`- **${a} / trial ${tr.trial}** (\`${tr.status}\`, outcome=${tr.outcome_passed}, output=\`${tr.output_dir || 'reused'}\`)`);
        for (const chk of tr.outcome_checks || []) {
          const probStr = chk.probs ? ` probs=${JSON.stringify(chk.probs)}` : '';
          reportLines.push(`  - [outcome] \`${chk.id}\` (${chk.grader}): ${chk.status === 'NEEDS_REVIEW' ? 'NEEDS_REVIEW' : chk.passed ? 'PASS' : 'FAIL'} — ${chk.evidence}${probStr}`);
        }
        for (const obs of tr.process_observations || []) {
          reportLines.push(`  - [process] \`${obs.id}\` (${obs.grader}): ${obs.status === 'NEEDS_REVIEW' ? 'NEEDS_REVIEW' : obs.passed ? 'PASS' : 'FAIL'} — ${obs.evidence}`);
        }
      }
    }
  }

  fs.writeFileSync(path.join(runDir, 'report.md'), reportLines.join('\n') + '\n');
  console.log(brief.join('\n'));
}

main();
