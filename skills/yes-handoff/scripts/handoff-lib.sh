#!/bin/sh
# handoff-lib.sh — shared workspace & handoff directory resolver (POSIX sh).
# Sourced by handoff-add.sh, handoff-list.sh, handoff-close.sh, handoff-hook.sh.

die()  { printf '%s: %s\n' "${PROG:-handoff}" "$1" >&2; exit 1; }
warn() { printf '%s: %s\n' "${PROG:-handoff}" "$1" >&2; }

abspath() { (cd "$1" 2>/dev/null && pwd -P); }

find_marker_root() {
  dir=$(pwd)
  while [ "$dir" != "/" ]; do
    for marker in .git package.json pyproject.toml go.mod Cargo.toml deno.json AGENTS.md; do
      if [ -e "$dir/$marker" ]; then
        printf '%s' "$dir"
        return 0
      fi
    done
    dir=$(dirname "$dir")
  done
  return 1
}

# resolve_handoff_env [ensure_dir:true|false]
resolve_handoff_env() {
  ensure_dir="${1:-false}"

  if [ -n "${HANDOFF_ROOT:-}" ]; then
    WORKSPACE_ROOT=$(abspath "$HANDOFF_ROOT") \
      || die "HANDOFF_ROOT is not a directory: $HANDOFF_ROOT"
  elif WORKSPACE_ROOT=$(git rev-parse --show-toplevel 2>/dev/null) && [ -n "$WORKSPACE_ROOT" ]; then
    :
  elif WORKSPACE_ROOT=$(find_marker_root); then
    :
  else
    WORKSPACE_ROOT=$(pwd)
  fi

  case "$WORKSPACE_ROOT" in
    '' | '/') die "refusing to operate on '$WORKSPACE_ROOT'" ;;
  esac
  if [ -n "${HOME:-}" ] && [ "$WORKSPACE_ROOT" = "$HOME" ]; then
    die "refusing to operate on the home directory"
  fi

  IN_GIT=false
  IS_WORKTREE=false
  LINKED=false
  CURRENT_BRANCH=none
  CURRENT_HEAD=none
  DIRTY_COUNT=0

  if git -C "$WORKSPACE_ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    IN_GIT=true
    CURRENT_BRANCH=$(git -C "$WORKSPACE_ROOT" rev-parse --abbrev-ref HEAD 2>/dev/null || printf 'none')
    CURRENT_HEAD=$(git -C "$WORKSPACE_ROOT" rev-parse --short HEAD 2>/dev/null || printf 'none')
    DIRTY_COUNT=$(git -C "$WORKSPACE_ROOT" status --porcelain 2>/dev/null | wc -l | tr -d ' ')

    GIT_DIR=$(git -C "$WORKSPACE_ROOT" rev-parse --absolute-git-dir 2>/dev/null || true)
    COMMON_DIR=$(git -C "$WORKSPACE_ROOT" rev-parse --git-common-dir 2>/dev/null || true)
    if [ -n "$GIT_DIR" ]; then GIT_DIR=$(abspath "$GIT_DIR" || printf ''); fi
    if [ -n "$COMMON_DIR" ]; then COMMON_DIR=$(abspath "$COMMON_DIR" || printf ''); fi
    if [ -n "$GIT_DIR" ] && [ -n "$COMMON_DIR" ] && [ "$GIT_DIR" != "$COMMON_DIR" ]; then
      IS_WORKTREE=true
    fi
  fi

  if [ "$IN_GIT" = true ]; then
    HANDOFF_DIR="$WORKSPACE_ROOT/.tmp/handoff"
    if [ "$ensure_dir" = true ]; then
      if [ ! -e "$HANDOFF_DIR" ] && [ "$IS_WORKTREE" = true ]; then
        MAIN_ROOT=$(dirname "$COMMON_DIR")
        mkdir -p "$MAIN_ROOT/.tmp/handoff" "$WORKSPACE_ROOT/.tmp"
        if ln -s "$MAIN_ROOT/.tmp/handoff" "$HANDOFF_DIR" 2>/dev/null; then
          LINKED=true
        else
          warn "symlink not permitted; using local .tmp/handoff"
          mkdir -p "$HANDOFF_DIR"
        fi
      else
        if [ -L "$HANDOFF_DIR" ]; then LINKED=true; fi
        mkdir -p "$HANDOFF_DIR"
      fi
    else
      if [ -L "$HANDOFF_DIR" ]; then LINKED=true; fi
    fi
  else
    tmp_base="${TMPDIR:-/tmp}"
    tmp_base="${tmp_base%/}"
    ws_hash=$(printf '%s' "$WORKSPACE_ROOT" | cksum | awk '{print $1}')
    HANDOFF_DIR="$tmp_base/yes-handoff/$ws_hash"
    if [ "$ensure_dir" = true ]; then
      mkdir -p "$HANDOFF_DIR"
    fi
  fi
}

# Read single YAML frontmatter key strictly before closing ---
read_fm_field() {
  file="$1"
  key="$2"
  awk -v k="$key" '
    NR == 1 && /^---[[:space:]]*$/ { in_fm = 1; next }
    !in_fm { exit }
    in_fm && /^---[[:space:]]*$/ { exit }
    in_fm {
      idx = index($0, ":")
      if (idx > 0) {
        fk = substr($0, 1, idx - 1)
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", fk)
        if (fk == k) {
          val = substr($0, idx + 1)
          gsub(/^[[:space:]]+|[[:space:]]+$/, "", val)
          gsub(/\r/, "", val)
          if (val ~ /^".*"$/ || val ~ /^'\''.*'\''$/) {
            val = substr(val, 2, length(val) - 2)
          }
          print val
          exit
        }
      }
    }
  ' "$file"
}
