#!/usr/bin/env bash
# split.sh — 将计划真源物化为切片，并对含 Milestone 的计划执行 Wave DAG 与文件冲突机械校验
# 用法: split.sh <plan.md>   →   <root>/.tmp/plans-<name>/
# 识别规则（结构化层切换，自定义 Round-Table 节名不会误落入 Implement.md）：
#   ## Draft Plan / ## Implement Plan / ## Milestone-<n> 之前的所有 H2 → Decision.md
#   ## Draft Plan                                                      → Draft.md
#   ## Implement Plan（及其后到首个 Milestone 之间的概览节）            → Implement.md
#   ## Milestone-<n>                                                   → Milestone-<n>.md（含其下全部 Task）
#   若存在 Milestone：自动调用 plan-graph.mjs 生成并校验 waves.json（循环/缺字段/同 Wave 冲突则失败拦截）
# 更新语义：全量覆盖；已消失节的旧片与过期 waves.json 自动移除。
set -euo pipefail

plan="${1:?用法: split.sh <plan.md>}"
[ -f "$plan" ] || { echo "split.sh: 文件不存在: $plan" >&2; exit 1; }

scripts_dir="$(cd "$(dirname "$0")" && pwd)"
base="$(basename "$plan")"; base="${base%.md}"
# 切片落位绑定计划文件所在仓库的根（worktree 感知），不绑定 cwd——产物与计划不分离
plan_dir="$(cd "$(dirname "$plan")" && pwd)"
if root="$(git -C "$plan_dir" rev-parse --show-toplevel 2>/dev/null)"; then :; else root="$plan_dir"; fi
out="$root/.tmp/plans-$base"
mkdir -p "$out"

manifest="$(awk -v OUT="$out" '
BEGIN{
  fence=0; phase="dec"; kind=""; buf=""; hdr=""; mnum=""; has_ms=0
}
function flush(){
  if(kind=="dec") DEC=DEC buf
  else if(kind=="draft") DRFT=DRFT buf
  else if(kind=="ms"){ MS[mnum]=MS[mnum] buf; seen[mnum]=1; has_ms=1 }
  else if(kind=="imp") IMP=IMP buf
  kind=""; buf=""
}
/^```/{ fence=!fence; buf=buf $0 ORS; next }
!fence && /^## /{
  t=$0; sub(/^##[ \t]+/,"",t); sub(/[ \t]+$/,"",t)
  if(kind==""){ hdr=buf; buf="" } else { flush() }

  if(t=="Draft Plan"){
    phase="draft"; kind="draft"
  } else if(t=="Implement Plan"){
    phase="imp"; kind="imp"
  } else if(t ~ /^Milestone-[0-9]+$/){
    phase="ms"; kind="ms"; mnum=t; sub(/^Milestone-/,"",mnum)
  } else if(phase=="dec"){
    kind="dec"
  } else if(phase=="draft"){
    kind="draft"
  } else {
    kind="imp"
  }
  buf=$0 ORS
  next
}
{ buf=buf $0 ORS }
END{
  if(kind==""){ hdr=buf } else { flush() }
  printf "%s%s", hdr, DEC > (OUT "/Decision.md")
  print "Decision.md"
  if(length(DRFT) > 0){
    printf "%s", DRFT > (OUT "/Draft.md")
    print "Draft.md"
  }
  if(length(IMP) > 0){
    printf "%s", IMP > (OUT "/Implement.md")
    print "Implement.md"
  }
  for(n in seen){ printf "%s", MS[n] > (OUT "/Milestone-" n ".md"); print "Milestone-" n ".md" }
}' "$plan")"

# 移除已消失节的旧片（仅限本目录的 .md）
for f in "$out"/*.md; do
  [ -e "$f" ] || continue
  name="$(basename "$f")"
  if ! printf '%s\n' "$manifest" | grep -qx "$name"; then
    rm -f "$f"
  fi
done

# 若存在 Milestone 切片，则机械校验 DAG 依赖与同 Wave 文件范围冲突并输出 waves.json
if printf '%s\n' "$manifest" | grep -qE '^Milestone-[0-9]+\.md$'; then
  if ! command -v node >/dev/null 2>&1; then
    echo "split.sh: 找不到 node，无法运行 plan-graph.mjs 校验 Wave DAG" >&2
    exit 127
  fi
  node "$scripts_dir/plan-graph.mjs" "$plan" --out "$out/waves.json"
else
  rm -f "$out/waves.json"
fi

echo "split.sh: 切片已物化至 $out"
