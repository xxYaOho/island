#!/bin/sh
# handoff-add.sh — create an ephemeral handoff baton with YAML frontmatter.
#
# Usage:
#   handoff-add.sh -n <ascii-title> [-f <focus>] [-s <suffix>] [--supersede <old-doc>]
#
# Output (stdout, KEY=VALUE per line):
#   HANDOFF_DOC=<abs path>
#   HANDOFF_DIR=<abs path>
#   WORKSPACE_ROOT=<abs path>
#   BRANCH=<branch|none>
#   COMMIT=<short-sha|none>
#   SUPERSEDED=<path|none>

set -eu
PROG="handoff-add"
SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=handoff-lib.sh
. "$SCRIPT_DIR/handoff-lib.sh"

title=""
focus=""
suffix=""
supersede=""

while [ $# -gt 0 ]; do
  case "$1" in
    -n|--name) shift; title="${1:-}" ;;
    -f|--focus) shift; focus="${1:-}" ;;
    -s|--suffix) shift; suffix="${1:-}" ;;
    --supersede) shift; supersede="${1:-}" ;;
    *) die "unknown argument: $1" ;;
  esac
  shift || true
done

[ -n "$title" ] || die "usage: handoff-add.sh -n <ascii-title> [-f <focus>] [-s <suffix>] [--supersede <old-doc>]"

# Slugify: lowercase ASCII kebab-case, max 5 words (POSIX portable)
slug=$(printf '%s' "$title" \
  | tr 'A-Z' 'a-z' \
  | sed -e 's/[^a-z0-9][^a-z0-9]*/-/g' -e 's/^-*//' -e 's/-*$//')
[ -n "$slug" ] || die "title has no usable ASCII characters (pass short English keywords to -n): $title"

words=$(printf '%s' "$slug" | awk -F- '{print NF}')
[ "$words" -le 5 ] || die "title has $words words after slugification (max 5): $slug"

if [ -n "$suffix" ]; then
  clean_suffix=$(printf '%s' "$suffix" | tr -cd 'A-Za-z0-9')
  [ -n "$clean_suffix" ] || die "suffix has no usable alphanumeric characters: $suffix"
  slug="$slug-$clean_suffix"
fi

resolve_handoff_env true

doc="$HANDOFF_DIR/$(date +%y%m%d%H%M%S)-$slug.md"
if [ -e "$doc" ]; then
  die "document already exists (same second, same title): $doc"
fi

created=$(date +%Y-%m-%dT%H:%M:%S%z)
safe_focus=$(printf '%s' "${focus:-$title}" | tr '\r\n' '  ' | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g')

cat > "$doc" <<EOF
---
status: open
created: ${created}
branch: ${CURRENT_BRANCH}
commit: ${CURRENT_HEAD}
focus: "${safe_focus}"
---

EOF

superseded_out="none"
if [ -n "$supersede" ]; then
  if [ -f "$supersede" ]; then
    sh "$SCRIPT_DIR/handoff-close.sh" "$supersede" superseded >/dev/null
    superseded_out="$supersede"
  else
    warn "supersede target not found, skipping: $supersede"
  fi
fi

printf 'HANDOFF_DOC=%s\n' "$doc"
printf 'HANDOFF_DIR=%s\n' "$HANDOFF_DIR"
printf 'WORKSPACE_ROOT=%s\n' "$WORKSPACE_ROOT"
printf 'BRANCH=%s\n' "$CURRENT_BRANCH"
printf 'COMMIT=%s\n' "$CURRENT_HEAD"
printf 'SUPERSEDED=%s\n' "$superseded_out"
