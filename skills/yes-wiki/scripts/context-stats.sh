#!/usr/bin/env bash
# scripts/context-stats.sh — 阅读清单预算器 (v1.0.0)
#
# 用法: scripts/context-stats.sh <page.md> [...] | --topic <主题名>
# 输出: WIKI_ROOT / READ_PAGES / READ_CONTEXT (k, ceil) / SWARM_ADVISE (token 总和 >= SWARM_LIMIT*1000)
# 阈值优先级: WIKI_SWARM_LIMIT env > docs/simple-wiki/config.md swarm_limit > 默认 64k

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOPLEVEL="$(git rev-parse --show-toplevel 2>/dev/null || true)"

resolve_root() {
  local given="${1:-}"
  local root=""
  if [[ -n "$given" ]]; then
    root="$given"
    if [[ "$root" != /* ]]; then root="$PWD/$root"; fi
    while [[ "$root" != "/" && "$root" == */ ]]; do root="${root%/}"; done
    if [[ -d "$root" ]]; then root="$(cd "$root" && pwd -P)"; fi
  elif [[ -d "$PWD/docs/simple-wiki" ]]; then
    root="$PWD/docs/simple-wiki"
  elif [[ -n "$TOPLEVEL" && "$TOPLEVEL" != "$PWD" ]]; then
    printf 'context-stats: 重定向至 git toplevel %s\n' "$TOPLEVEL" >&2
    root="$TOPLEVEL/docs/simple-wiki"
  else
    root="$PWD/docs/simple-wiki"
  fi
  printf '%s' "$root"
}

config_int() {
  local cfg="$1" key="$2" fallback="$3" val=""
  if [[ -f "$cfg" ]]; then
    val="$(awk -v k="$key" '
      NR==1 { if ($0 != "---") exit; infm=1; next }
      infm && /^---[[:space:]]*$/ { exit }
      infm && /^[[:space:]]/ { next }
      infm && index($0, ":") > 0 {
        pos = index($0, ":")
        if (substr($0, 1, pos-1) == k) {
          v = substr($0, pos+1)
          sub(/[[:space:]]+#.*$/, "", v)
          gsub(/^[[:space:]]+|[[:space:]]+$/, "", v)
          print v; exit
        }
      }
    ' "$cfg" 2>/dev/null || true)"
  fi
  if [[ "$val" =~ ^[0-9]+$ && "$val" -gt 0 ]]; then
    printf '%s' "$val"
  else
    printf '%s' "$fallback"
  fi
}

WIKI_ROOT_RESOLVED="$(resolve_root "${WIKI_ROOT:-}")"
WIKI_DIR="$WIKI_ROOT_RESOLVED/wiki"
SWARM_LIMIT="${WIKI_SWARM_LIMIT:-$(config_int "$WIKI_ROOT_RESOLVED/config.md" swarm_limit 64)}"

PAGES=()

if [[ "${1:-}" == "--topic" ]]; then
  topic="${2:-}"
  if [[ -z "$topic" || $# -gt 2 ]]; then
    printf '用法: %s <page.md> [...] | --topic <主题名>\n' "$(basename "$0")" >&2
    exit 1
  fi
  INDEX_FILE="$WIKI_DIR/INDEX.md"
  if [[ ! -f "$INDEX_FILE" ]]; then
    printf 'context-stats: INDEX.md 不存在, --topic 不可用 (%s)\n' "$INDEX_FILE" >&2
    exit 1
  fi
  # 用 grep -n -x 避开 macOS BSD awk 在 UTF-8 中文下 == 误判
  sep_line="$(grep -n -x "## $topic" "$INDEX_FILE" || true)"
  if [[ -z "$sep_line" ]]; then
    printf 'context-stats: 无精确匹配主题「%s」(INDEX: %s)\n' "$topic" "$INDEX_FILE" >&2
    exit 1
  fi
  if [[ "$(wc -l <<<"$sep_line")" -gt 1 ]]; then
    printf 'context-stats: 同名主题段多次出现, 取首个\n' >&2
  fi
  start="$(head -n 1 <<<"$sep_line" | cut -d: -f1)"
  end="$(awk -v s="$start" 'NR>s && /^## / { print NR; exit }' "$INDEX_FILE")"
  if [[ -n "$end" ]]; then range="${start},$((end-1))"; else range="${start},\$"; fi
  topic_files="$(sed -n "${range}p" "$INDEX_FILE" | grep -oE '\]\([^)]+\)' | sed 's/^](//; s/)$//; s/#.*$//; s/^\.\///' || true)"
  if [[ -z "$topic_files" ]]; then
    printf 'context-stats: 主题「%s」存在但段内无条目\n' "$topic" >&2
    exit 0
  fi
  while IFS= read -r t; do
    [[ -z "$t" ]] && continue
    PAGES+=("$t")
  done <<<"$topic_files"
else
  if [[ $# -lt 1 ]]; then
    printf '用法: %s <page.md> [...] | --topic <主题名>\n' "$(basename "$0")" >&2
    exit 1
  fi
  for p in "$@"; do
    if [[ "$p" == --topic ]]; then
      printf 'context-stats: --topic 不可与文件参数混用\n' >&2
      exit 1
    fi
    PAGES+=("$p")
  done
fi

RESOLVED=()
for p in "${PAGES[@]}"; do
  if [[ "$p" == /* ]]; then
    target="$p"
  else
    target="$WIKI_DIR/$p"
  fi
  if [[ ! -f "$target" ]]; then
    printf 'context-stats: 页不存在: %s (解析为 %s)\n' "$p" "$target" >&2
    exit 1
  fi
  RESOLVED+=("$target")
done

TOKEN_TOTAL=0
for f in "${RESOLVED[@]}"; do
  t="$(bash "$SCRIPT_DIR/calculation-token.sh" "$f" | sed -n 's/^tokens=//p')"
  TOKEN_TOTAL=$((TOKEN_TOTAL + t))
done

K_DISPLAY=$(( (TOKEN_TOTAL + 999) / 1000 ))
THRESHOLD_TOKEN=$(( SWARM_LIMIT * 1000 ))
ADVISE=false
if (( TOKEN_TOTAL >= THRESHOLD_TOKEN )); then ADVISE=true; fi

printf 'WIKI_ROOT=%s\n' "$WIKI_ROOT_RESOLVED"
printf 'READ_PAGES=%d\n' "${#RESOLVED[@]}"
printf 'READ_CONTEXT=%d\n' "$K_DISPLAY"
printf 'SWARM_ADVISE=%s\n' "$ADVISE"
