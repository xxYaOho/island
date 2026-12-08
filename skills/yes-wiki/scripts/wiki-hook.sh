#!/usr/bin/env bash
# scripts/wiki-hook.sh — 可选 SessionStart Wiki 雷达 hook（零外部依赖，支持 Claude Code & Codex CLI）
#
# 用法:
#   scripts/wiki-hook.sh radar [--event SessionStart]
# 行为:
#   - 当前工作区无 docs/simple-wiki/（或无 wiki/INDEX.md 与 code/INDEX.md）时静默 exit 0
#   - 存在时输出 <= 1.5 KB 的 JSON hookSpecificOutput.additionalContext，提示先查索引再行动

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

subcmd="${1:-}"
if [[ -z "$subcmd" ]]; then
  printf 'wiki-hook: usage: wiki-hook.sh radar [--event SessionStart]\n' >&2
  exit 64
fi
shift

if [[ "$subcmd" != "radar" ]]; then
  printf 'wiki-hook: unknown subcommand: %s\n' "$subcmd" >&2
  exit 64
fi

EVENT_NAME="SessionStart"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --event)
      shift
      EVENT_NAME="${1:-SessionStart}"
      ;;
  esac
  if [[ $# -gt 0 ]]; then shift; fi
done

# 解析工作区 WIKI_ROOT（无库直接静默退出）
WIKI_ROOT_RESOLVED=""
if [[ -n "${WIKI_ROOT:-}" && -d "${WIKI_ROOT}" ]]; then
  WIKI_ROOT_RESOLVED="$(cd "$WIKI_ROOT" && pwd -P)"
elif [[ -d "$PWD/docs/simple-wiki" ]]; then
  WIKI_ROOT_RESOLVED="$(cd "$PWD/docs/simple-wiki" && pwd -P)"
else
  TOPLEVEL="$(git rev-parse --show-toplevel 2>/dev/null || true)"
  if [[ -n "$TOPLEVEL" && -d "$TOPLEVEL/docs/simple-wiki" ]]; then
    WIKI_ROOT_RESOLVED="$(cd "$TOPLEVEL/docs/simple-wiki" && pwd -P)"
  fi
fi

if [[ -z "$WIKI_ROOT_RESOLVED" ]]; then
  exit 0
fi

WIKI_INDEX="$WIKI_ROOT_RESOLVED/wiki/INDEX.md"
CODE_INDEX="$WIKI_ROOT_RESOLVED/code/INDEX.md"

if [[ ! -f "$WIKI_INDEX" && ! -f "$CODE_INDEX" ]]; then
  exit 0
fi

# 采集轻量 Code Wiki 漂移状态（仅在 code/INDEX.md 存在时）
CODE_STATUS=""
if [[ -f "$CODE_INDEX" ]]; then
  cc_out="$(WIKI_ROOT="$WIKI_ROOT_RESOLVED" bash "$SCRIPT_DIR/code-check.sh" 2>/dev/null || true)"
  c_stale="$(printf '%s\n' "$cc_out" | sed -n 's/^CODE_STALE_COMMITS=//p')"
  c_wt="$(printf '%s\n' "$cc_out" | sed -n 's/^CODE_WORKING_TREE=//p')"
  c_changed="$(printf '%s\n' "$cc_out" | sed -n 's/^CODE_CHANGED_MODULES=//p')"
  c_miss="$(printf '%s\n' "$cc_out" | sed -n 's/^CODE_MISSING_PATHS=//p')"
  c_over="$(printf '%s\n' "$cc_out" | sed -n 's/^CODE_INDEX_OVERSIZED=//p')"
  parts=()
  if [[ "$c_stale" =~ ^[0-9]+$ && "$c_stale" -gt 0 ]]; then
    parts+=("落后 ${c_stale} commits")
  fi
  if [[ -n "$c_changed" && "$c_changed" != "none" ]]; then
    parts+=("变动模块: ${c_changed}")
  fi
  if [[ "$c_wt" == "dirty" ]]; then
    parts+=("working-tree dirty")
  fi
  if [[ "$c_miss" =~ ^[0-9]+$ && "$c_miss" -gt 0 ]]; then
    parts+=("断链路径: ${c_miss}")
  fi
  if [[ "$c_over" == "true" ]]; then
    parts+=("索引超 16k")
  fi
  if [[ ${#parts[@]} -eq 0 ]]; then
    CODE_STATUS="fresh"
  else
    CODE_STATUS=""
    for p in "${parts[@]}"; do
      CODE_STATUS="${CODE_STATUS:+${CODE_STATUS}; }${p}"
    done
  fi
fi

# 使用 python3 构造精确 <= 1.5 KB UTF-8 文本与合法 JSON；若无 python3 则回退纯 awk JSON 转义
if command -v python3 >/dev/null 2>&1; then
  python3 - "$WIKI_INDEX" "$CODE_INDEX" "$CODE_STATUS" "$EVENT_NAME" <<'PY'
import json, os, re, sys

wiki_index, code_index, code_status, event_name = sys.argv[1:5]

wiki_topics = []
wiki_pages = 0
if os.path.isfile(wiki_index):
    cur_topic = "未分组"
    topic_map = {}
    order = []
    with open(wiki_index, "r", encoding="utf-8", errors="replace") as f:
        for line in f:
            s = line.strip()
            if s.startswith("## "):
                cur_topic = s[3:].strip()
            elif s.startswith("- ["):
                m = re.match(r"^- \[([^\]]+)\]\(", s)
                if m:
                    wiki_pages += 1
                    if cur_topic not in topic_map:
                        topic_map[cur_topic] = []
                        order.append(cur_topic)
                    topic_map[cur_topic].append(m.group(1).strip())
    for t in order:
        titles = topic_map[t]
        preview = "、".join(titles[:4])
        if len(titles) > 4:
            preview += f" 等{len(titles)}页"
        wiki_topics.append(f"{t}（{preview}）")

code_groups = []
code_mods = 0
if os.path.isfile(code_index):
    cur_grp = "模块"
    grp_map = {}
    order = []
    with open(code_index, "r", encoding="utf-8", errors="replace") as f:
        for line in f:
            s = line.strip()
            if s.startswith("## "):
                cur_grp = s[3:].strip()
                if cur_grp not in grp_map:
                    grp_map[cur_grp] = []
                    order.append(cur_grp)
            elif s.startswith("### "):
                code_mods += 1
                if cur_grp not in grp_map:
                    grp_map[cur_grp] = []
                    order.append(cur_grp)
                grp_map[cur_grp].append(s[4:].strip())
    for g in order:
        mods = grp_map[g]
        if mods:
            preview = "、".join(mods[:5])
            if len(mods) > 5:
                preview += f" 等{len(mods)}项"
            code_groups.append(f"{g}（{preview}）")
        else:
            code_groups.append(g)

if wiki_pages == 0 and not code_groups:
    sys.exit(0)

lines = [
    "[yes-wiki] 本项目维护 Simple Wiki（docs/simple-wiki/）。改代码、做设计决策或排查非显而易见问题前，先按索引查阅再动手："
]
if wiki_pages > 0:
    lines.append(f"- 知识库（docs/simple-wiki/wiki/INDEX.md，{wiki_pages} 页）：{'；'.join(wiki_topics)}")
if code_groups:
    st = f"，状态: {code_status}" if code_status else ""
    lines.append(f"- 代码地图（docs/simple-wiki/code/INDEX.md，{code_mods} 模块{st}）：{'；'.join(code_groups)}")

text = "\n".join(lines)
suffix = "\n...（已截断，完整目录见 docs/simple-wiki/）"
max_bytes = 1480
if len(text.encode("utf-8")) > max_bytes:
    budget = max_bytes - len(suffix.encode("utf-8"))
    out_chars = []
    used = 0
    for ch in text:
        b = len(ch.encode("utf-8"))
        if used + b > budget:
            break
        out_chars.append(ch)
        used += b
    text = "".join(out_chars).rstrip() + suffix

print(json.dumps({
    "hookSpecificOutput": {
        "hookEventName": event_name,
        "additionalContext": text,
    }
}, ensure_ascii=False))
PY
else
  # 纯 awk 兜底（无 python3 环境）
  msg="[yes-wiki] 本项目维护 Simple Wiki（docs/simple-wiki/）。改代码、做设计或排查问题前，先查 wiki/INDEX.md 与 code/INDEX.md。"
  if [[ -n "$CODE_STATUS" ]]; then
    msg="${msg} Code Wiki 状态: ${CODE_STATUS}。"
  fi
  escaped="$(printf '%s' "$msg" | awk '{ gsub(/\\/,"\\\\"); gsub(/"/,"\\\""); printf "%s", $0 }')"
  printf '{"hookSpecificOutput":{"hookEventName":"%s","additionalContext":"%s"}}\n' "$EVENT_NAME" "$escaped"
fi
