#!/bin/sh
# handoff-close.sh — retire a handoff baton by updating frontmatter status.
#
# Usage:
#   handoff-close.sh <handoff-doc> [consumed|obsolete|superseded]
#
# Only mutates the YAML frontmatter block; body text is never altered.

set -eu
PROG="handoff-close"
SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=handoff-lib.sh
. "$SCRIPT_DIR/handoff-lib.sh"

doc="${1:-}"
new_status="${2:-consumed}"

[ -n "$doc" ] || die "usage: handoff-close.sh <handoff-doc> [consumed|obsolete|superseded]"
[ -f "$doc" ] || die "file not found: $doc"

case "$new_status" in
  consumed|obsolete|superseded) ;;
  *) die "invalid status '$new_status' (expected: consumed|obsolete|superseded)" ;;
esac

closed_at=$(date +%Y-%m-%dT%H:%M:%S%z)
tmp_file=$(mktemp)
cleanup() {
  if [ -n "${tmp_file:-}" ]; then
    rm -f "$tmp_file"
  fi
}
trap cleanup EXIT

has_fm=$(awk 'NR==1 && /^---[[:space:]]*$/ { print "yes" }' "$doc")
if [ "$has_fm" = "yes" ]; then
  awk -v st="$new_status" -v ct="$closed_at" '
    NR == 1 && /^---[[:space:]]*$/ { in_fm = 1; print; next }
    in_fm && /^---[[:space:]]*$/ {
      if (!did_status) print "status: " st
      if (!did_closed) print "closed: " ct
      in_fm = 0
      print
      next
    }
    in_fm && /^status:[[:space:]]*/ {
      print "status: " st
      did_status = 1
      next
    }
    in_fm && /^closed:[[:space:]]*/ {
      print "closed: " ct
      did_closed = 1
      next
    }
    { print }
  ' "$doc" > "$tmp_file"
else
  {
    printf '%s\n' '---'
    printf 'status: %s\n' "$new_status"
    printf 'closed: %s\n' "$closed_at"
    printf '%s\n\n' '---'
    cat "$doc"
  } > "$tmp_file"
fi

mv "$tmp_file" "$doc"
tmp_file=""

printf 'HANDOFF_DOC=%s\n' "$doc"
printf 'STATUS=%s\n' "$new_status"
printf 'CLOSED=%s\n' "$closed_at"
