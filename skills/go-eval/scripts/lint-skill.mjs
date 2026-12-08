#!/usr/bin/env node
import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';

function parseArgs(argv) {
  const opts = { target: null, maxLines: 150, json: false };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--max-lines') opts.maxLines = Number(argv[++i]);
    else if (a === '--json') opts.json = true;
    else if (!a.startsWith('-')) opts.target = a;
  }
  return opts;
}

function parseFrontmatter(text) {
  const m = text.match(/^---\r?\n([\s\S]*?)\r?\n---/);
  if (!m) return null;
  const fm = {};
  const lines = m[1].split(/\r?\n/);
  let currentKey = null;
  let inBlock = false;
  for (const line of lines) {
    if (/^\s*#/.test(line) || !line.trim()) continue;
    if (inBlock && /^\s+/.test(line)) {
      fm[currentKey] = (fm[currentKey] ? fm[currentKey] + ' ' : '') + line.trim();
      continue;
    }
    inBlock = false;
    const kv = line.match(/^([A-Za-z0-9_-]+):\s*(.*)$/);
    if (kv) {
      currentKey = kv[1];
      const val = kv[2].trim();
      if (val === '>' || val === '|') {
        fm[currentKey] = '';
        inBlock = true;
      } else {
        fm[currentKey] = val.replace(/^["']|["']$/g, '');
      }
    }
  }
  return fm;
}

function walk(dir, results = []) {
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    results.push({ full, name: entry.name, isDir: entry.isDirectory() });
    if (entry.isDirectory() && entry.name !== 'node_modules' && entry.name !== '.git') {
      walk(full, results);
    }
  }
  return results;
}

function stripFencedCode(md) {
  const out = [];
  let inFence = false;
  for (const line of md.split(/\r?\n/)) {
    if (/^\s*(`{3,}|~{3,})/.test(line)) {
      inFence = !inFence;
      out.push('');
      continue;
    }
    out.push(inFence ? '' : line);
  }
  return out.join('\n');
}

function main() {
  const opts = parseArgs(process.argv.slice(2));
  if (!opts.target) {
    console.error('Usage: node lint-skill.mjs <skill-dir> [--max-lines 150] [--json]');
    process.exit(2);
  }

  const skillDir = path.resolve(opts.target);
  const findings = [];
  const add = (severity, code, file, message) =>
    findings.push({ severity, code, file: path.relative(skillDir, file) || '.', message });

  if (!fs.existsSync(skillDir) || !fs.statSync(skillDir).isDirectory()) {
    console.error(`Not a directory: ${skillDir}`);
    process.exit(2);
  }

  const dirName = path.basename(skillDir);
  const skillMdPath = path.join(skillDir, 'SKILL.md');

  if (!fs.existsSync(skillMdPath)) {
    add('ERROR', 'MISSING_SKILL_MD', skillDir, 'SKILL.md not found');
  } else {
    const raw = fs.readFileSync(skillMdPath, 'utf8');
    const lineCount = raw.split(/\r?\n/).length;
    const fm = parseFrontmatter(raw);
    if (!fm) {
      add('ERROR', 'MISSING_FRONTMATTER', skillMdPath, 'SKILL.md missing YAML frontmatter');
    } else {
      if (!fm.name) add('ERROR', 'MISSING_NAME', skillMdPath, 'Frontmatter missing name');
      else if (fm.name !== dirName) {
        add('ERROR', 'NAME_MISMATCH', skillMdPath, `Frontmatter name "${fm.name}" != dir "${dirName}"`);
      }
      if (!fm.description) {
        add('ERROR', 'MISSING_DESCRIPTION', skillMdPath, 'Frontmatter missing description');
      }
    }
    if (lineCount > opts.maxLines) {
      add('WARN', 'LINE_BUDGET', skillMdPath, `SKILL.md has ${lineCount} lines (budget: <= ${opts.maxLines})`);
    }
  }

  const entries = walk(skillDir);
  for (const e of entries) {
    const rel = path.relative(skillDir, e.full);
    if (e.name === '.DS_Store') {
      add('WARN', 'JUNK_FILE', e.full, 'Remove macOS .DS_Store');
    }
    if (e.isDir && /-workspace$/.test(e.name)) {
      add('ERROR', 'WORKSPACE_POLLUTION', e.full, 'Eval workspace must not live inside installable skill dir');
    }
    if (e.isDir && fs.readdirSync(e.full).length === 0) {
      add('WARN', 'EMPTY_DIR', e.full, 'Empty directory inside skill');
    }

    if (!e.isDir && e.name.endsWith('.md')) {
      const content = fs.readFileSync(e.full, 'utf8');
      const cleaned = stripFencedCode(content);
      const linkRe = /(?<!!)\[[^\]]*\]\(([^)]+)\)/g;
      let m;
      while ((m = linkRe.exec(cleaned)) !== null) {
        const rawTarget = m[1].trim().split(/\s+/)[0];
        if (
          !rawTarget ||
          /^(https?:|mailto:|file:|#)/.test(rawTarget) ||
          /[<>]/.test(rawTarget)
        ) {
          continue;
        }
        const targetNoAnchor = rawTarget.split('#')[0];
        if (!targetNoAnchor) continue;
        const resolved = path.resolve(path.dirname(e.full), targetNoAnchor);
        if (!fs.existsSync(resolved)) {
          add('ERROR', 'BROKEN_LINK', e.full, `Broken relative link: ${rawTarget}`);
        }
      }

      const wrapperRe = /(?<![`\w/-])(?:bash|sh|node)[ \t]+[^\s`"'|;&]*scripts\/[^\s`"'|;&]+\.(?:sh|mjs)\b/;
      if (wrapperRe.test(content)) {
        add(
          'WARN',
          'WRAPPER_SCRIPT_INVOCATION',
          e.full,
          'Invoke executable scripts directly instead of wrapping with bash/sh/node (avoids broad interpreter permission prompts)'
        );
      }

      if (/^(subagents|agents)\//.test(rel) && e.name !== 'SCHEMA.md') {
        const fm = parseFrontmatter(content);
        if (fm) {
          if (fm.model && /^(haiku|sonnet|opus|fable)$/i.test(fm.model)) {
            add(
              'WARN',
              'VENDOR_MODEL_TOPLEVEL',
              e.full,
              `Top-level model "${fm.model}" binds host parser; prefer top-level "inherit" + metadata.model`
            );
          }
          if (fm.effort && /^xhigh$/i.test(fm.effort)) {
            add('WARN', 'NONPORTABLE_EFFORT', e.full, 'effort "xhigh" is not cross-host portable');
          }
          if (fm.model && /^haiku$/i.test(fm.model) && fm.effort && /^max$/i.test(fm.effort)) {
            add('WARN', 'CONTRADICTORY_TIER', e.full, 'haiku + max effort is contradictory/unsupported');
          }
        }
      }
    }

    if (!e.isDir && (e.name.endsWith('.sh') || e.name.endsWith('.mjs'))) {
      const content = fs.readFileSync(e.full, 'utf8');
      const firstLine = content.split(/\r?\n/, 1)[0] || '';
      const isSourcedLib = /-lib\.sh$/.test(e.name);
      if (rel.startsWith('scripts/') && !isSourcedLib) {
        if (!firstLine.startsWith('#!')) {
          add('WARN', 'MISSING_SHEBANG', e.full, 'Executable script missing shebang');
        } else if (/^#!\/bin\/bash\b/.test(firstLine)) {
          add('WARN', 'NONPORTABLE_SHEBANG', e.full, 'Use "#!/usr/bin/env bash" instead of hardcoded "#!/bin/bash"');
        }
        if ((fs.statSync(e.full).mode & 0o111) === 0) {
          add('WARN', 'SCRIPT_NOT_EXECUTABLE', e.full, 'Script under scripts/ is missing executable permission (chmod +x)');
        }
      }
      if (e.name.endsWith('.sh')) {
        const shell = /^#!.*bash/.test(content) ? 'bash' : 'sh';
        const chk = spawnSync(shell, ['-n', e.full], { encoding: 'utf8' });
        if (chk.status !== 0) {
          add('ERROR', 'SHELL_SYNTAX', e.full, `${shell} -n failed: ${(chk.stderr || '').trim()}`);
        }
        const lines = content.split(/\r?\n/);
        lines.forEach((ln, idx) => {
          if (/\bsed\b/.test(ln) && !/\bsed\s+-[a-zA-Z]*[Er]/.test(ln) && /\\\+/.test(ln)) {
            add('ERROR', 'BSD_SED_PLUS', e.full, `Line ${idx + 1}: GNU sed "\\+" fails on macOS BSD sed`);
          }
        });
      }
    }
  }

  const errors = findings.filter((f) => f.severity === 'ERROR');
  const warns = findings.filter((f) => f.severity === 'WARN');

  if (opts.json) {
    console.log(JSON.stringify({ skill: dirName, path: skillDir, errors: errors.length, warns: warns.length, findings }, null, 2));
  } else {
    const status = errors.length === 0 ? (warns.length === 0 ? 'PASS' : 'PASS_WITH_WARNS') : 'FAIL';
    console.log(`[L1 LINT] ${dirName}: ${status} (${errors.length} errors, ${warns.length} warns)`);
    for (const f of findings) {
      console.log(`  - [${f.severity}] ${f.code} (${f.file}): ${f.message}`);
    }
  }

  process.exit(errors.length > 0 ? 1 : 0);
}

main();
