#!/usr/bin/env node
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

export function buildJevPrompt(state, question, options) {
  const optLines = options.map((opt, idx) => `${String.fromCharCode(65 + idx)}. ${opt}`).join('\n');
  return [
    'You are a decision function. Read the state, then answer the question by choosing exactly one option.',
    '',
    '[State]',
    state,
    '',
    '[Question]',
    question,
    '',
    '[Options]',
    optLines,
    '',
    'Answer:',
  ].join('\n');
}

async function callJevOnce({ state, question, options, url, model, timeoutMs }) {
  const endpoint = `${url.replace(/\/$/, '')}/v1/chat/completions`;
  const validLetters = options.map((_, i) => String.fromCharCode(65 + i));
  const t0 = performance.now();
  const res = await fetch(endpoint, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    signal: AbortSignal.timeout(timeoutMs),
    body: JSON.stringify({
      model,
      messages: [{ role: 'user', content: buildJevPrompt(state, question, options) }],
      max_tokens: 4,
      temperature: 0,
      logprobs: true,
      top_logprobs: Math.max(5, options.length + 2),
    }),
  });
  const latencyMs = Math.round(performance.now() - t0);
  if (!res.ok) {
    throw new Error(`HTTP ${res.status}: ${(await res.text()).slice(0, 200)}`);
  }
  const data = await res.json();
  const choiceObj = data.choices?.[0];
  const rawChoice = (choiceObj?.message?.content || '').trim().toUpperCase().slice(0, 1);

  const rawTop = choiceObj?.logprobs?.content?.[0]?.top_logprobs || [];
  const rawProbs = {};
  for (const entry of rawTop) {
    const tok = (entry.token || '').trim().toUpperCase();
    if (validLetters.includes(tok)) {
      rawProbs[tok] = (rawProbs[tok] || 0) + Math.exp(entry.logprob);
    }
  }

  let probs = null;
  let choice = validLetters.includes(rawChoice) ? rawChoice : null;
  let confidence = null;

  const probSum = Object.values(rawProbs).reduce((a, b) => a + b, 0);
  if (probSum > 0) {
    probs = {};
    for (const l of validLetters) {
      probs[l] = Number(((rawProbs[l] || 0) / probSum).toFixed(4));
    }
    const sorted = Object.entries(probs).sort((a, b) => b[1] - a[1]);
    choice = sorted[0][0];
    confidence = sorted[0][1];
  }

  return { choice, confidence, probs, latency_ms: latencyMs };
}

export async function decideWithJev({
  state,
  question,
  options,
  url = process.env.EVAL_JEV_URL || 'http://100.66.149.21:1234',
  model = process.env.EVAL_JEV_MODEL || 'jev-style-qwen3.5-2b-decision-mlx',
  minConfidence = 0.75,
  swapCheck = false,
  timeoutMs = 15000,
}) {
  if (!Array.isArray(options) || options.length < 2) {
    throw new Error('options must contain at least 2 entries');
  }
  try {
    const first = await callJevOnce({ state, question, options, url, model, timeoutMs });
    if (!first.choice) {
      return { status: 'NEEDS_REVIEW', reason: 'unparseable_choice', ...first };
    }

    if (swapCheck && options.length === 2) {
      const swapped = await callJevOnce({
        state,
        question,
        options: [options[1], options[0]],
        url,
        model,
        timeoutMs,
      });
      const mappedChoice = swapped.choice === 'A' ? 'B' : swapped.choice === 'B' ? 'A' : null;
      const consistent = mappedChoice === first.choice;
      const avgConf =
        first.confidence != null && swapped.confidence != null
          ? Number(((first.confidence + swapped.confidence) / 2).toFixed(4))
          : null;
      const totalMs = first.latency_ms + swapped.latency_ms;
      const idx = first.choice.charCodeAt(0) - 65;

      if (!consistent) {
        return {
          status: 'NEEDS_REVIEW',
          reason: 'swap_disagreement',
          choice: first.choice,
          swapped_mapped_choice: mappedChoice,
          confidence: avgConf,
          probs: first.probs,
          swapped_consistent: false,
          latency_ms: totalMs,
        };
      }
      if (avgConf == null || avgConf < minConfidence) {
        return {
          status: 'NEEDS_REVIEW',
          reason: avgConf == null ? 'no_logprobs' : 'low_confidence',
          choice: first.choice,
          label: options[idx],
          confidence: avgConf,
          probs: first.probs,
          swapped_consistent: true,
          latency_ms: totalMs,
        };
      }
      return {
        status: 'DECIDED',
        choice: first.choice,
        label: options[idx],
        confidence: avgConf,
        probs: first.probs,
        swapped_consistent: true,
        latency_ms: totalMs,
      };
    }

    const idx = first.choice.charCodeAt(0) - 65;
    if (first.confidence == null || first.confidence < minConfidence) {
      return {
        status: 'NEEDS_REVIEW',
        reason: first.confidence == null ? 'no_logprobs' : 'low_confidence',
        choice: first.choice,
        label: options[idx],
        confidence: first.confidence,
        probs: first.probs,
        latency_ms: first.latency_ms,
      };
    }
    return {
      status: 'DECIDED',
      choice: first.choice,
      label: options[idx],
      confidence: first.confidence,
      probs: first.probs,
      latency_ms: first.latency_ms,
    };
  } catch (err) {
    return {
      status: 'UNAVAILABLE',
      error: err instanceof Error ? err.message : String(err),
    };
  }
}

function parseCli(argv) {
  const opts = {
    state: null,
    question: null,
    options: null,
    url: process.env.EVAL_JEV_URL || 'http://100.66.149.21:1234',
    model: process.env.EVAL_JEV_MODEL || 'jev-style-qwen3.5-2b-decision-mlx',
    minConfidence: 0.75,
    swapCheck: false,
    timeoutMs: 15000,
  };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--state') opts.state = argv[++i];
    else if (a === '--question') opts.question = argv[++i];
    else if (a === '--options') opts.options = argv[++i].split('|').map((s) => s.trim()).filter(Boolean);
    else if (a === '--url') opts.url = argv[++i];
    else if (a === '--model') opts.model = argv[++i];
    else if (a === '--min-confidence') opts.minConfidence = Number(argv[++i]);
    else if (a === '--swap-check') opts.swapCheck = true;
    else if (a === '--timeout-ms') opts.timeoutMs = Number(argv[++i]);
  }
  return opts;
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const opts = parseCli(process.argv.slice(2));
  if (!opts.state || !opts.question || !opts.options) {
    console.error(
      'Usage: node jev-decide.mjs --state <text|@file> --question <q> --options "Opt A|Opt B" [--url URL] [--model ID] [--min-confidence 0.75] [--swap-check]'
    );
    process.exit(2);
  }
  const stateText = opts.state.startsWith('@')
    ? fs.readFileSync(opts.state.slice(1), 'utf8')
    : opts.state;
  const result = await decideWithJev({ ...opts, state: stateText });
  console.log(JSON.stringify(result, null, 2));
}
