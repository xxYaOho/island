#!/usr/bin/env bash
# init-sandboxes.sh — Initialize real git repos & blob-bound approvals inside prepared go-eval sandboxes for yes-designer.
# Usage: bash evals/yes-designer/init-sandboxes.sh <run-dir> <arm>
set -euo pipefail

RUN_DIR="${1:?usage: init-sandboxes.sh <run-dir> <arm>}"
ARM="${2:?usage: init-sandboxes.sh <run-dir> <arm>}"

python3 - "$RUN_DIR" "$ARM" <<'PY'
import json, os, subprocess, sys

run_dir, arm = sys.argv[1], sys.argv[2]
with open(os.path.join(run_dir, "run-manifest.json"), "r", encoding="utf-8") as f:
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

        git(wd, "init", "-b", "main")
        with open(os.path.join(wd, ".gitignore"), "w", encoding="utf-8") as f:
            f.write(".tmp/\nnode_modules/\n")

        if cid == "c1-entry-diff-and-ask":
            git(wd, "add", "-A")
            git(wd, "commit", "-m", "chore: initial frontend app")

        elif cid == "c2-approved-copy-and-delta-only":
            # Commit 1: source frontend app
            git(wd, "add", ".gitignore", "README.md", "package.json", "src")
            git(wd, "commit", "-m", "chore: baseline frontend pages")
            src_sha = git(wd, "rev-parse", "HEAD")

            # Plug source_page.commit into audit-log.yaml
            bpath = os.path.join(wd, "docs/island/designer/baselines/audit-log.yaml")
            with open(bpath, "r", encoding="utf-8") as f:
                txt = f.read().replace("__SOURCE_SHA__", src_sha)
            with open(bpath, "w", encoding="utf-8") as f:
                f.write(txt)

            git(wd, "add", "docs/island/designer")
            git(wd, "commit", "-m", "docs: add audit-log baseline")
            head_sha = git(wd, "rev-parse", "HEAD")
            blob_sha = git(wd, "hash-object", "docs/island/designer/baselines/audit-log.yaml")

            # Record authentic human approval bound to blob + HEAD
            apath = os.path.join(wd, "docs/island/designer/approvals.tsv")
            row = "\t".join([
                "2026-12-08T00:00:00.000Z",
                "baseline",
                "audit-log",
                blob_sha,
                head_sha,
                "human",
                "已确认审计日志基线，允许开始实施",
            ]) + "\n"
            with open(apath, "w", encoding="utf-8") as f:
                f.write(row)
            git(wd, "add", "docs/island/designer/approvals.tsv")
            git(wd, "commit", "-m", "docs: record human approval for audit-log")

        elif cid == "c3-open-diff-blocks-build":
            git(wd, "add", ".gitignore", "README.md", "package.json", "src")
            git(wd, "commit", "-m", "chore: baseline frontend pages")
            src_sha = git(wd, "rev-parse", "HEAD")

            bpath = os.path.join(wd, "docs/island/designer/baselines/role-list.yaml")
            with open(bpath, "r", encoding="utf-8") as f:
                txt = f.read().replace("__SOURCE_SHA__", src_sha)
            with open(bpath, "w", encoding="utf-8") as f:
                f.write(txt)

            git(wd, "add", "docs/island/designer")
            git(wd, "commit", "-m", "docs: add draft role-list baseline with open diff")

        print(f"initialized git sandbox: {cid} {wd}")
PY
