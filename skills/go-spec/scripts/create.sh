#!/usr/bin/env bash
# create.sh — 生成 Round-Table 层计划骨架（state: 讨论）
# 用法: create.sh <slug> [out-dir]
# 目录优先级: 第 2 参数 > 环境变量 GO_SPEC_PLAN_DIR > <repo-root>/docs/island/plans
# 幂等语义：文件已存在则拒绝并说明原因，绝不覆盖——计划是创作起点。
# 模板真源：skill/scripts/SPEC_TEMPLATE.md（仅 Round-Table 薄骨架；升层用 promote.sh）。
set -euo pipefail

slug="${1:-}"
out_dir="${2:-${GO_SPEC_PLAN_DIR:-}}"
if [ -z "$slug" ]; then
  echo "create.sh: 用法: create.sh <slug> [out-dir]" >&2
  exit 64
fi
case "$slug" in
  *[/*\ ]*|"."|".." )
    echo "create.sh: slug 不合法（禁止路径分隔符、空格与保留名）: $slug" >&2
    exit 64
    ;;
esac

tpl="$(cd "$(dirname "$0")" && pwd)/SPEC_TEMPLATE.md"
[ -f "$tpl" ] || { echo "create.sh: 模板缺失: $tpl" >&2; exit 66; }

if [ -n "$out_dir" ]; then
  dir="$out_dir"
else
  if root="$(git rev-parse --show-toplevel 2>/dev/null)"; then :; else root="$(pwd)"; fi
  dir="$root/docs/island/plans"
fi
path="$dir/$(date +%F)-$slug.md"

if [ -e "$path" ]; then
  echo "create.sh: 拒绝创建：文件已存在: $path" >&2
  echo "create.sh: 计划是创作起点，已存在内容不可覆盖；如需重建，请先自行移走该文件。" >&2
  exit 73
fi

mkdir -p "$dir"
sed -e "s|^# <Feature> Plan|# ${slug} Plan|" \
    -e "s|^date: YYYY-MM-DD|date: $(date +%F)|" \
    "$tpl" > "$path"

echo "create.sh: 已创建（Round-Table 层，state: 讨论）: $path"
echo "create.sh: 原地补决策直接改 state: 决策；升层请用: scripts/promote.sh <plan.md> draft|implement"
