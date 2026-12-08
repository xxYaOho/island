#!/usr/bin/env bash
# promote.sh — 向已有计划追加下一层骨架（只追加、不覆盖正文）
# 用法: promote.sh <plan.md> draft|implement
# draft     → 追加 ## Draft Plan；frontmatter state → 草案
# implement → 追加 ## Implement Plan + ## Milestone-1 样板；frontmatter state → 已对齐
# 幂等：目标层已存在则拒绝。
set -euo pipefail

plan="${1:-}"
layer="${2:-}"
if [ -z "$plan" ] || [ -z "$layer" ]; then
  echo "promote.sh: 用法: promote.sh <plan.md> draft|implement" >&2
  exit 64
fi
[ -f "$plan" ] || { echo "promote.sh: 文件不存在: $plan" >&2; exit 66; }

scripts="$(cd "$(dirname "$0")" && pwd)"
tmp_state=""
cleanup() {
  if [ -n "$tmp_state" ]; then
    rm -f "$tmp_state"
  fi
}
trap cleanup EXIT

set_state() {
  local s="$1"
  tmp_state="$(mktemp)"
  local updated
  updated="$(awk -v newstate="$s" '
    NR == 1 && /^---[[:space:]]*$/ { in_fm = 1; print; next }
    in_fm && /^---[[:space:]]*$/ { in_fm = 0; print; next }
    in_fm && !done && /^state:[[:space:]]*/ {
      print "state: " newstate
      done = 1
      next
    }
    { print }
    END { if (done) print "UPDATED" > "/dev/stderr" }
  ' "$plan" 2>&1 > "$tmp_state")"
  if [ "$updated" = "UPDATED" ]; then
    mv "$tmp_state" "$plan"
    tmp_state=""
  else
    rm -f "$tmp_state"
    tmp_state=""
    echo "promote.sh: 警告：未在 YAML frontmatter 内找到 state 字段，跳过状态更新" >&2
  fi
}

append_fragment() {
  local frag="$1"
  [ -f "$frag" ] || { echo "promote.sh: 层片段缺失: $frag" >&2; exit 66; }
  if [ -s "$plan" ] && [ "$(tail -c 1 "$plan" | wc -l)" -eq 0 ]; then
    printf '\n' >> "$plan"
  fi
  cat "$frag" >> "$plan"
}

case "$layer" in
  draft)
    if grep -qE '^## Draft Plan[[:space:]]*$' "$plan"; then
      echo "promote.sh: 拒绝：已存在 ## Draft Plan，不重复追加: $plan" >&2
      exit 73
    fi
    append_fragment "$scripts/layers/draft.md"
    set_state "草案"
    echo "promote.sh: 已升层 draft → ${plan}（state: 草案）"
    echo "promote.sh: 如伴随扩围或新拍板，请在上方 Round-Table 节原地补齐对应决策。"
    ;;
  implement)
    if grep -qE '^## Implement Plan[[:space:]]*$' "$plan"; then
      echo "promote.sh: 拒绝：已存在 ## Implement Plan，不重复追加: $plan" >&2
      exit 73
    fi
    if ! grep -qE '^## Draft Plan[[:space:]]*$' "$plan"; then
      echo "promote.sh: 提示：尚无 ## Draft Plan（纯决策升实施时允许）。继续追加实施骨架。" >&2
    fi
    append_fragment "$scripts/layers/implement.md"
    set_state "已对齐"
    echo "promote.sh: 已升层 implement → ${plan}（state: 已对齐）"
    ;;
  *)
    echo "promote.sh: 未知层: ${layer}（仅支持 draft|implement）" >&2
    exit 64
    ;;
esac
