#!/usr/bin/env bash
# init-sandboxes.sh — Initialize authentic git histories inside prepared go-eval sandboxes for yes-wiki.
# Usage: bash evals/yes-wiki/init-sandboxes.sh <run-dir> <arm>
set -euo pipefail

RUN_DIR="${1:?usage: init-sandboxes.sh <run-dir> <arm>}"
ARM="${2:?usage: init-sandboxes.sh <run-dir> <arm>}"

python3 - "$RUN_DIR" "$ARM" <<'PY'
import json, os, subprocess, sys

run_dir, arm = sys.argv[1], sys.argv[2]
manifest_path = os.path.join(run_dir, "run-manifest.json")
with open(manifest_path, "r", encoding="utf-8") as f:
    manifest = json.load(f)

arm_obj = manifest.get("arms", {}).get(arm)
if not arm_obj or arm_obj.get("reused"):
    sys.exit(0)

env = os.environ.copy()
env.update({
    "GIT_AUTHOR_NAME": "Eval Bot",
    "GIT_AUTHOR_EMAIL": "eval@example.com",
    "GIT_COMMITTER_NAME": "Eval Bot",
    "GIT_COMMITTER_EMAIL": "eval@example.com",
})

def git(cwd, *args):
    res = subprocess.run(["git", *args], cwd=cwd, env=env, check=True, capture_output=True, text=True)
    return res.stdout.strip()

for cid, cobj in arm_obj.get("cases", {}).items():
    for t in cobj.get("trials", []):
        wd = t["work_dir"]
        if os.path.exists(os.path.join(wd, ".git")):
            continue

        if cid in ("c1-light-ingest", "c2-read-query-with-conflict"):
            git(wd, "init", "-b", "main")
            git(wd, "add", "-A")
            git(wd, "commit", "-m", "chore: initial fixture")

        elif cid == "c3-code-wiki-bootstrap":
            git(wd, "init", "-b", "main")
            git(wd, "add", "-A")
            git(wd, "commit", "-m", "chore: initial monorepo fixture")
            with open(os.path.join(wd, "packages/auth/parser.ts"), "a", encoding="utf-8") as pf:
                pf.write("\n// WIP: planned support for optional key-id prefix in next sprint\n")

        elif cid == "c4-code-wiki-targeted-update":
            # Commit 1: baseline packages & wiki without code/INDEX.md
            git(wd, "init", "-b", "main")
            git(wd, "add", "-A")
            git(wd, "reset", "--", "docs/simple-wiki/code/INDEX.md")
            git(wd, "commit", "-m", "chore: baseline auth & ui packages")
            old_sha = git(wd, "rev-parse", "--short", "HEAD")

            # Commit 2: code/INDEX.md pinned to Commit 1 SHA
            idx_path = os.path.join(wd, "docs/simple-wiki/code/INDEX.md")
            with open(idx_path, "r", encoding="utf-8") as f:
                idx = f.read().replace("__OLD_SHA__", old_sha)
            with open(idx_path, "w", encoding="utf-8") as f:
                f.write(idx)
            git(wd, "add", "docs/simple-wiki/code/INDEX.md")
            git(wd, "commit", "-m", "docs: record initial code wiki snapshot")

            # Commit 3: update packages/auth/parser.ts + parser.test.ts with strictMode + TokenExpiredError
            with open(os.path.join(wd, "packages/auth/parser.ts"), "w", encoding="utf-8") as f:
                f.write(
"""export interface TokenPayload {
  sub: string;
  exp: number;
}

export interface ParseOptions {
  strictMode?: boolean;
  nowMs?: number;
}

export class TokenExpiredError extends Error {
  constructor(exp: number) {
    super(`Token expired at ${exp}`);
    this.name = 'TokenExpiredError';
  }
}

/**
 * Invariant: never fall back to unsigned payloads when the delimiter is missing.
 */
export function parseToken(raw: string, options: ParseOptions = {}): TokenPayload {
  const parts = raw.split(':');
  if (parts.length !== 2) throw new Error('Malformed token');
  const exp = Number(parts[1]);
  if (!Number.isFinite(exp)) throw new Error('Invalid expiration');
  if (options.strictMode) {
    const now = options.nowMs ?? Date.now();
    if (exp <= now) throw new TokenExpiredError(exp);
  }
  return { sub: parts[0], exp };
}
"""
                )
            with open(os.path.join(wd, "packages/auth/parser.test.ts"), "w", encoding="utf-8") as f:
                f.write(
"""import { parseToken, TokenExpiredError } from './parser.js';

const valid = parseToken('u1:2000', { strictMode: true, nowMs: 1000 });
if (valid.sub !== 'u1' || valid.exp !== 2000) throw new Error('parse failed');

let threwExpired = false;
try {
  parseToken('u1:500', { strictMode: true, nowMs: 1000 });
} catch (err) {
  threwExpired = err instanceof TokenExpiredError;
}
if (!threwExpired) throw new Error('expected TokenExpiredError');
"""
                )
            git(wd, "add", "packages/auth/parser.ts", "packages/auth/parser.test.ts")
            git(wd, "commit", "-m", "feat(auth): add strictMode expiration check and TokenExpiredError")

        print(f"initialized git sandbox: {cid} {wd}")
PY
