#!/bin/sh
# handoff-list.sh — metadata-only discovery of handoff batons + mechanical git staleness check.
# Never reads document bodies; strictly scans YAML frontmatter.
#
# Usage:
#   handoff-list.sh [--all] [--same-branch] [--latest-open] [--json]
#
# Default output (plain text):
#   WORKSPACE_ROOT=...
#   HANDOFF_DIR=...
#   CURRENT_BRANCH=...
#   CURRENT_HEAD=...
#   DIRTY_COUNT=...
#   OPEN_COUNT=<n>
#   ITEM <freshness> <reason> <status> <branch> <commit> <created> <path> | <focus>

set -eu
PROG="handoff-list"
SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=handoff-lib.sh
. "$SCRIPT_DIR/handoff-lib.sh"

show_all=false
same_branch=false
latest_only=false
as_json=false

while [ $# -gt 0 ]; do
  case "$1" in
    --all) show_all=true ;;
    --same-branch) same_branch=true ;;
    --latest-open) latest_only=true ;;
    --json) as_json=true ;;
    *) die "unknown argument: $1" ;;
  esac
  shift
done

resolve_handoff_env false

# Compute freshness for a baton's (branch, commit) against current workspace git state
compute_freshness() {
  b_branch="$1"
  b_commit="$2"

  if [ "$IN_GIT" != true ] || [ -z "$b_commit" ] || [ "$b_commit" = "none" ]; then
    FRESHNESS="UNKNOWN"
    REASON="no_git_baseline"
    return
  fi

  if [ -n "$b_branch" ] && [ "$b_branch" != "none" ] && [ "$b_branch" != "$CURRENT_BRANCH" ]; then
    FRESHNESS="STALE"
    REASON="branch_changed(${b_branch}->${CURRENT_BRANCH})"
    return
  fi

  if ! git -C "$WORKSPACE_ROOT" cat-file -e "${b_commit}^{commit}" 2>/dev/null; then
    FRESHNESS="STALE"
    REASON="commit_missing(${b_commit})"
    return
  fi

  resolved_b=$(git -C "$WORKSPACE_ROOT" rev-parse --short "$b_commit" 2>/dev/null || printf '%s' "$b_commit")
  if [ "$resolved_b" = "$CURRENT_HEAD" ]; then
    FRESHNESS="FRESH"
    REASON="on_head"
    return
  fi

  ahead=$(git -C "$WORKSPACE_ROOT" rev-list --count "${b_commit}..HEAD" 2>/dev/null || printf '0')
  behind=$(git -C "$WORKSPACE_ROOT" rev-list --count "HEAD..${b_commit}" 2>/dev/null || printf '0')
  if [ "$ahead" -gt 0 ] && [ "$behind" -eq 0 ]; then
    FRESHNESS="STALE"
    REASON="behind_${ahead}_commits"
  elif [ "$ahead" -gt 0 ] && [ "$behind" -gt 0 ]; then
    FRESHNESS="STALE"
    REASON="diverged(+${ahead}/-${behind})"
  else
    FRESHNESS="STALE"
    REASON="ahead_of_head(${behind})"
  fi
}

tmp_records=$(mktemp)
cleanup() {
  if [ -n "${tmp_records:-}" ]; then
    rm -f "$tmp_records"
  fi
}
trap cleanup EXIT

count=0
if [ -d "$HANDOFF_DIR" ]; then
  # Reverse lexical order puts newest YYMMDDhhmmss timestamp first
  files=$(ls -1r "$HANDOFF_DIR"/*.md 2>/dev/null || true)
  OLD_IFS=$IFS
  IFS='
'
  for f in $files; do
    [ -f "$f" ] || continue
    st=$(read_fm_field "$f" "status")
    [ -n "$st" ] || st="open"

    if [ "$show_all" != true ] && [ "$st" != "open" ]; then
      continue
    fi

    br=$(read_fm_field "$f" "branch"); [ -n "$br" ] || br="none"
    cm=$(read_fm_field "$f" "commit"); [ -n "$cm" ] || cm="none"
    cr=$(read_fm_field "$f" "created"); [ -n "$cr" ] || cr="unknown"
    fc=$(read_fm_field "$f" "focus")
    if [ -z "$fc" ]; then
      fc=$(basename "$f" .md)
    fi

    if [ "$same_branch" = true ] && [ "$IN_GIT" = true ] && [ "$br" != "none" ] && [ "$br" != "$CURRENT_BRANCH" ]; then
      continue
    fi

    compute_freshness "$br" "$cm"
    # Tab-separated record (sanitize tabs/newlines in focus)
    clean_fc=$(printf '%s' "$fc" | tr '\t\r\n' '   ')
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
      "$FRESHNESS" "$REASON" "$st" "$br" "$cm" "$cr" "$f" "$clean_fc" >> "$tmp_records"
    count=$((count + 1))

    if [ "$latest_only" = true ]; then
      break
    fi
  done
  IFS=$OLD_IFS
fi

if [ "$as_json" = true ]; then
  if command -v node >/dev/null 2>&1; then
    node -e '
      const fs = require("node:fs");
      const lines = fs.readFileSync(process.argv[1], "utf8").split("\n").filter(Boolean);
      const items = lines.map((l) => {
        const [freshness, reason, status, branch, commit, created, file, focus] = l.split("\t");
        return { freshness, reason, status, branch, commit, created, path: file, focus };
      });
      console.log(JSON.stringify({
        workspace_root: process.argv[2],
        handoff_dir: process.argv[3],
        current_branch: process.argv[4],
        current_head: process.argv[5],
        dirty_count: Number(process.argv[6]),
        count: items.length,
        items,
      }, null, 2));
    ' "$tmp_records" "$WORKSPACE_ROOT" "$HANDOFF_DIR" "$CURRENT_BRANCH" "$CURRENT_HEAD" "$DIRTY_COUNT"
  else
    die "--json requires node in PATH"
  fi
else
  printf 'WORKSPACE_ROOT=%s\n' "$WORKSPACE_ROOT"
  printf 'HANDOFF_DIR=%s\n' "$HANDOFF_DIR"
  printf 'CURRENT_BRANCH=%s\n' "$CURRENT_BRANCH"
  printf 'CURRENT_HEAD=%s\n' "$CURRENT_HEAD"
  printf 'DIRTY_COUNT=%s\n' "$DIRTY_COUNT"
  printf 'COUNT=%s\n' "$count"
  if [ "$count" -gt 0 ]; then
    while IFS='	' read -r fr rs st br cm cr fp fc; do
      printf 'ITEM %s %s %s %s %s %s %s | %s\n' "$fr" "$rs" "$st" "$br" "$cm" "$cr" "$fp" "$fc"
    done < "$tmp_records"
  fi
fi
