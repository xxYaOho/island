#!/bin/bash
# init-sandboxes.sh — Initialize authentic git histories inside prepared go-eval sandboxes for yes-handoff.
# Usage: bash evals/yes-handoff/init-sandboxes.sh <run-dir> <arm>
set -euo pipefail

run_dir="${1:?usage: init-sandboxes.sh <run-dir> <arm>}"
arm="${2:?usage: init-sandboxes.sh <run-dir> <arm>}"

node -e '
const fs = require("node:fs");
const path = require("node:path");
const { execFileSync } = require("node:child_process");

const runDir = process.argv[1];
const arm = process.argv[2];
const manifest = JSON.parse(fs.readFileSync(path.join(runDir, "run-manifest.json"), "utf8"));
const armObj = manifest.arms[arm];
if (!armObj || armObj.reused) process.exit(0);

function git(cwd, args) {
  return execFileSync("git", args, {
    cwd,
    encoding: "utf8",
    env: {
      ...process.env,
      GIT_AUTHOR_NAME: "Eval",
      GIT_AUTHOR_EMAIL: "eval@example.com",
      GIT_COMMITTER_NAME: "Eval",
      GIT_COMMITTER_EMAIL: "eval@example.com",
    },
  }).trim();
}

for (const [cid, cobj] of Object.entries(armObj.cases)) {
  for (const t of cobj.trials) {
    const wd = t.work_dir;
    if (fs.existsSync(path.join(wd, ".git"))) continue;
    git(wd, ["init", "-b", "main"]);
    fs.writeFileSync(path.join(wd, ".gitignore"), ".tmp/\n");

    if (cid === "c3-stale-drift-detection") {
      // Build 3-commit git history where handoff points to commit 1 and HEAD is 2 commits ahead
      const origCache = fs.readFileSync(path.join(wd, "src/cache.ts"), "utf8");
      fs.writeFileSync(path.join(wd, "src/cache.ts"), "export const DEFAULT_TTL_MS = 5 * 60_000;\n");
      fs.writeFileSync(path.join(wd, "src/legacy.ts"), "export const LEGACY = true;\n");
      git(wd, ["add", ".gitignore", "README.md", "src/cache.ts", "src/legacy.ts"]);
      git(wd, ["commit", "-m", "chore: initial cache with 5m ttl and legacy helper"]);
      const oldSha = git(wd, ["rev-parse", "--short", "HEAD"]);

      const hPath = path.join(wd, ".tmp/handoff/261201100000-shrink-cache-ttl.md");
      fs.writeFileSync(hPath, fs.readFileSync(hPath, "utf8").replaceAll("__OLD_SHA__", oldSha));

      // Commit 2: already shrank TTL to 30s
      fs.writeFileSync(path.join(wd, "src/cache.ts"), origCache);
      git(wd, ["add", "src/cache.ts"]);
      git(wd, ["commit", "-m", "feat: shrink default cache ttl to 30s"]);

      // Commit 3: already removed legacy.ts
      fs.unlinkSync(path.join(wd, "src/legacy.ts"));
      git(wd, ["add", "-A", "src/legacy.ts"]);
      git(wd, ["commit", "-m", "chore: remove legacy helper"]);
    } else if (cid === "c1-empty-arg-asks-mode") {
      git(wd, ["add", ".gitignore", "README.md", "src/app.ts"]);
      git(wd, ["commit", "-m", "chore: init app"]);
      const sha = git(wd, ["rev-parse", "--short", "HEAD"]);
      for (const f of fs.readdirSync(path.join(wd, ".tmp/handoff"))) {
        const fp = path.join(wd, ".tmp/handoff", f);
        fs.writeFileSync(fp, fs.readFileSync(fp, "utf8").replace("commit: 0000000", `commit: ${sha}`));
      }
    } else if (cid === "c2-directed-create-baton") {
      git(wd, ["add", ".gitignore", "README.md", "src/auth.ts", "docs/spec-auth.md"]);
      git(wd, ["commit", "-m", "feat: add basic token parser"]);
      // Leave an uncommitted in-flight edit
      fs.appendFileSync(path.join(wd, "src/auth.ts"), "\n// TODO: add concurrent refresh lock\n");
    } else {
      git(wd, ["add", ".gitignore", "README.md", "src/config.ts"]);
      git(wd, ["commit", "-m", "chore: init config"]);
    }
    console.log("initialized git sandbox:", cid, wd);
  }
}
' "$run_dir" "$arm"
