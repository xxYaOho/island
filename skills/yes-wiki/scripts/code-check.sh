#!/usr/bin/env bash
# scripts/code-check.sh — Code Wiki 机械漂移与体积检查（Tier 1 / Tier 2 兼容）
#
# 用法: scripts/code-check.sh [--detail]
# 输出: KEY=VALUE 摘要（exit 0 = 检查完成，非零 = 参数或运行故障）。
# 阈值优先级: 环境变量 (WIKI_CODE_INDEX_LIMIT / WIKI_CODE_SUBPAGE_LIMIT) > config.md > 默认 (16k / 8k)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DETAIL=0
case "$#" in
  0) ;;
  1)
    if [[ "$1" == "--detail" ]]; then DETAIL=1; else
      printf '用法: %s [--detail]\n' "$(basename "$0")" >&2
      exit 1
    fi
    ;;
  *)
    printf '用法: %s [--detail]\n' "$(basename "$0")" >&2
    exit 1
    ;;
esac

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

actual_k() {
  bash "$SCRIPT_DIR/calculation-token.sh" "$1" | sed -n 's/^context=//p'
}

WIKI_ROOT_RESOLVED="$(resolve_root "${WIKI_ROOT:-}")"
CONFIG_FILE="$WIKI_ROOT_RESOLVED/config.md"
CODE_INDEX_LIMIT="${WIKI_CODE_INDEX_LIMIT:-$(config_int "$CONFIG_FILE" code_index_limit 16)}"
CODE_SUBPAGE_LIMIT="${WIKI_CODE_SUBPAGE_LIMIT:-$(config_int "$CONFIG_FILE" code_subpage_limit 8)}"

# 从 WIKI_ROOT 推导目标仓库根，避免跨目录调用时误读外层仓库
WS_PROBE="$PWD"
if [[ "$WIKI_ROOT_RESOLVED" == */docs/simple-wiki ]]; then
  WS_PROBE="${WIKI_ROOT_RESOLVED%/docs/simple-wiki}"
elif [[ -d "$WIKI_ROOT_RESOLVED" ]]; then
  WS_PROBE="$WIKI_ROOT_RESOLVED"
fi
REPO_ROOT=""
if [[ -d "$WS_PROBE" ]]; then
  REPO_ROOT="$(git -C "$WS_PROBE" rev-parse --show-toplevel 2>/dev/null || true)"
  if [[ -n "$REPO_ROOT" && -d "$REPO_ROOT" ]]; then
    REPO_ROOT="$(cd "$REPO_ROOT" && pwd -P)"
  fi
fi

CODE_DIR="$WIKI_ROOT_RESOLVED/code"
CODE_INDEX="$CODE_DIR/INDEX.md"

if [[ ! -f "$CODE_INDEX" ]]; then
  printf 'CODE_WIKI=absent\n'
  printf 'WIKI_ROOT=%s\n' "$WIKI_ROOT_RESOLVED"
  printf 'REPO_ROOT=%s\n' "$REPO_ROOT"
  exit 0
fi

# --- 1. 解析 Tier 2 子页链接与孤立子页 ----------------------------------------
LINKED_SUBPAGES=()
SUBPAGE_OVERSIZED=0
DANGLING_SUBPAGE=0
DETAIL_LINES=""

raw_sub_links="$(grep -oE '\]\(([^)]+\.md)(#[^)]*)?\)' "$CODE_INDEX" 2>/dev/null | sed -E 's/^\]\(//; s/\)$//; s/#.*$//; s/^\.\///' | sort -u || true)"
while IFS= read -r sub; do
  [[ -z "$sub" ]] && continue
  # 忽略外部 URL、上级目录链接、自身与旧 SCHEMA.md
  case "$sub" in
    http://*|https://*|*/*|INDEX.md|SCHEMA.md) continue ;;
  esac
  if [[ ! -f "$CODE_DIR/$sub" ]]; then
    DANGLING_SUBPAGE=$((DANGLING_SUBPAGE + 1))
    DETAIL_LINES="${DETAIL_LINES}BROKEN_SUBPAGE_LINK: code/${sub}
"
  else
    LINKED_SUBPAGES+=("$sub")
    sk="$(actual_k "$CODE_DIR/$sub")"
    if (( sk > CODE_SUBPAGE_LIMIT )); then
      SUBPAGE_OVERSIZED=$((SUBPAGE_OVERSIZED + 1))
      DETAIL_LINES="${DETAIL_LINES}OVERSIZED_SUBPAGE: code/${sub} (${sk}k > ${CODE_SUBPAGE_LIMIT}k)
"
    fi
  fi
done <<<"$raw_sub_links"

# 检查 code/*.md 未挂接总录的孤立子页（排除 INDEX.md 与历史 SCHEMA.md）
shopt -s nullglob
for f in "$CODE_DIR"/*.md; do
  base="$(basename "$f")"
  if [[ "$base" == "INDEX.md" || "$base" == "SCHEMA.md" ]]; then continue; fi
  linked=0
  if [[ ${#LINKED_SUBPAGES[@]} -gt 0 ]]; then
    for s in "${LINKED_SUBPAGES[@]}"; do
      if [[ "$s" == "$base" ]]; then linked=1; break; fi
    done
  fi
  if [[ $linked -eq 0 ]]; then
    DANGLING_SUBPAGE=$((DANGLING_SUBPAGE + 1))
    DETAIL_LINES="${DETAIL_LINES}DANGLING_SUBPAGE: code/${base}
"
  fi
done
shopt -u nullglob

CODE_SUBPAGE_COUNT=${#LINKED_SUBPAGES[@]}
CODE_TIER=1
if (( CODE_SUBPAGE_COUNT > 0 )); then CODE_TIER=2; fi

CODE_INDEX_CONTEXT="$(actual_k "$CODE_INDEX")"
CODE_INDEX_OVERSIZED=false
if (( CODE_INDEX_CONTEXT > CODE_INDEX_LIMIT )); then CODE_INDEX_OVERSIZED=true; fi

# --- 2. 提取验证快照 revision 与 Git 漂移 -------------------------------------
CODE_REVISION="missing"
CODE_HEAD=""
CODE_WORKING_TREE="unknown"
CODE_STALE_COMMITS="unknown"
CHANGED_FILES=()

if [[ -n "$REPO_ROOT" ]]; then
  CODE_HEAD="$(git -C "$REPO_ROOT" rev-parse --short HEAD 2>/dev/null || true)"
  # 工作树状态：排除 docs/simple-wiki/ 自身更新
  wt_status="$(git -C "$REPO_ROOT" status --porcelain -- . ':!docs/simple-wiki' 2>/dev/null || true)"
  if [[ -n "$wt_status" ]]; then
    CODE_WORKING_TREE="dirty"
  else
    CODE_WORKING_TREE="clean"
  fi
fi

cand_revs="$(head -n 25 "$CODE_INDEX" | grep -iE '(revision|commit|快照|基线|sha)' | grep -oE '[0-9a-f]{7,40}' || true)"
first_hex=""
while IFS= read -r cand; do
  [[ -z "$cand" ]] && continue
  if [[ -z "$first_hex" && "$cand" =~ [a-f] ]]; then first_hex="$cand"; fi
  if [[ -n "$REPO_ROOT" ]] && git -C "$REPO_ROOT" rev-parse --verify --quiet "${cand}^{commit}" >/dev/null 2>&1; then
    CODE_REVISION="$cand"
    break
  fi
done <<<"$cand_revs"

if [[ "$CODE_REVISION" == "missing" && -n "$first_hex" ]]; then
  CODE_REVISION="invalid:${first_hex}"
fi

if [[ -n "$REPO_ROOT" && "$CODE_REVISION" != "missing" && "$CODE_REVISION" != invalid:* ]]; then
  CODE_STALE_COMMITS="$(git -C "$REPO_ROOT" rev-list --count "${CODE_REVISION}..HEAD" 2>/dev/null || printf 'unknown')"
  raw_changed="$(
    {
      git -C "$REPO_ROOT" diff --name-only "${CODE_REVISION}..HEAD" 2>/dev/null || true
      git -C "$REPO_ROOT" diff --name-only 2>/dev/null || true
      git -C "$REPO_ROOT" diff --cached --name-only 2>/dev/null || true
      git -C "$REPO_ROOT" ls-files --others --exclude-standard 2>/dev/null || true
    } | sort -u
  )"
  while IFS= read -r cf; do
    [[ -z "$cf" ]] && continue
    case "$cf" in
      docs/simple-wiki/*) continue ;;
    esac
    CHANGED_FILES+=("$cf")
  done <<<"$raw_changed"
fi

# --- 3. 扫描模块与覆盖路径（INDEX.md + 所有已链接子页） -----------------------
SCAN_FILES=("$CODE_INDEX")
if [[ ${#LINKED_SUBPAGES[@]} -gt 0 ]]; then
  for s in "${LINKED_SUBPAGES[@]}"; do
    SCAN_FILES+=("$CODE_DIR/$s")
  done
fi

extract_module_paths() {
  awk '
    /^## / {
      grp = $0; sub(/^##[[:space:]]+/, "", grp); gsub(/[[:space:]]+$/, "", grp)
      in_cov = 0
      next
    }
    /^### / {
      mod = $0; sub(/^###[[:space:]]+/, "", mod); gsub(/[[:space:]]+$/, "", mod)
      in_cov = 0
      print "MOD\t" mod
      next
    }
    /覆盖路径|[Cc]overed[[:space:]_-]*[Pp]aths|路径[：:]/ {
      in_cov = 1
      emit_backticks($0, mod != "" ? mod : grp)
      next
    }
    in_cov && /^[[:space:]]+-[[:space:]]+/ {
      emit_backticks($0, mod != "" ? mod : grp)
      next
    }
    in_cov { in_cov = 0 }

    function emit_backticks(line, owner,  rest, s, e, tok) {
      rest = line
      while (index(rest, "`") > 0) {
        s = index(rest, "`")
        rest = substr(rest, s + 1)
        e = index(rest, "`")
        if (e == 0) break
        tok = substr(rest, 1, e - 1)
        rest = substr(rest, e + 1)
        sub(/^\.\//, "", tok)
        sub(/:[0-9]+(-[0-9]+)?$/, "", tok)
        if (tok == "" || tok ~ /[[:space:]]/) continue
        if (tok ~ /\// || tok ~ /\.(ts|tsx|js|jsx|mjs|cjs|json|md|sh|css|scss|html|py|go|rs|toml|yaml|yml|lock)$/ || tok == "Makefile" || tok == "Dockerfile") {
          if (owner == "") owner = "root"
          print "PATH\t" owner "\t" tok
        }
      }
    }
  ' "$1"
}

MODULES=()
MOD_PAIRS_MOD=()
MOD_PAIRS_PATH=()
MISSING_PATHS=0

add_unique_module() {
  local m="$1"
  if [[ ${#MODULES[@]} -gt 0 ]]; then
    local x
    for x in "${MODULES[@]}"; do
      if [[ "$x" == "$m" ]]; then return 0; fi
    done
  fi
  MODULES+=("$m")
}

path_exists_in_repo() {
  local base="$1" p="$2"
  if [[ "$p" == *"*"* || "$p" == *"?"* ]]; then
    local matches=()
    shopt -s nullglob
    # shellcheck disable=SC2206
    matches=( "$base"/$p )
    shopt -u nullglob
    if [[ ${#matches[@]} -gt 0 ]]; then return 0; else return 1; fi
  elif [[ "$p" == */ ]]; then
    [[ -d "$base/${p%/}" ]]
  else
    [[ -e "$base/$p" ]]
  fi
}

CHECK_BASE="${REPO_ROOT:-$WS_PROBE}"

for sf in "${SCAN_FILES[@]}"; do
  while IFS=$'\t' read -r kind a b; do
    [[ -z "$kind" ]] && continue
    if [[ "$kind" == "MOD" ]]; then
      add_unique_module "$a"
    elif [[ "$kind" == "PATH" ]]; then
      add_unique_module "$a"
      MOD_PAIRS_MOD+=("$a")
      MOD_PAIRS_PATH+=("$b")
      if ! path_exists_in_repo "$CHECK_BASE" "$b"; then
        MISSING_PATHS=$((MISSING_PATHS + 1))
        DETAIL_LINES="${DETAIL_LINES}MISSING_PATH: ${a} -> ${b}
"
      fi
    fi
  done < <(extract_module_paths "$sf")
done

# --- 4. 变更文件映射到受影响模块 ---------------------------------------------
CHANGED_MODULES=()
UNCOVERED_CHANGES=0

add_changed_module() {
  local m="$1"
  if [[ ${#CHANGED_MODULES[@]} -gt 0 ]]; then
    local x
    for x in "${CHANGED_MODULES[@]}"; do
      if [[ "$x" == "$m" ]]; then return 0; fi
    done
  fi
  CHANGED_MODULES+=("$m")
}

if [[ ${#CHANGED_FILES[@]} -gt 0 ]]; then
  for cf in "${CHANGED_FILES[@]}"; do
    matched=0
    if [[ ${#MOD_PAIRS_PATH[@]} -gt 0 ]]; then
      for idx in "${!MOD_PAIRS_PATH[@]}"; do
        p="${MOD_PAIRS_PATH[$idx]}"
        m="${MOD_PAIRS_MOD[$idx]}"
        p_nodir="${p%/}"
        hit=0
        if [[ "$cf" == "$p" ]]; then
          hit=1
        elif [[ "$p" == */ && "$cf" == "$p"* ]]; then
          hit=1
        elif [[ -d "$CHECK_BASE/$p_nodir" && "$cf" == "$p_nodir/"* ]]; then
          hit=1
        elif [[ "$p" == *"*"* || "$p" == *"?"* ]]; then
          # shellcheck disable=SC2053
          if [[ "$cf" == $p ]]; then hit=1; fi
        fi
        if [[ $hit -eq 1 ]]; then
          add_changed_module "$m"
          matched=1
        fi
      done
    fi
    if [[ $matched -eq 0 ]]; then
      UNCOVERED_CHANGES=$((UNCOVERED_CHANGES + 1))
      DETAIL_LINES="${DETAIL_LINES}UNCOVERED_CHANGE: ${cf}
"
    fi
  done
fi

CHANGED_MODS_CSV="none"
if [[ ${#CHANGED_MODULES[@]} -gt 0 ]]; then
  CHANGED_MODS_CSV=""
  for m in "${CHANGED_MODULES[@]}"; do
    CHANGED_MODS_CSV="${CHANGED_MODS_CSV:+${CHANGED_MODS_CSV},}${m}"
    DETAIL_LINES="CHANGED_MODULE: ${m}
${DETAIL_LINES}"
  done
fi

# --- 5. 输出摘要与明细 -------------------------------------------------------
printf 'CODE_WIKI=present\n'
printf 'WIKI_ROOT=%s\n' "$WIKI_ROOT_RESOLVED"
printf 'REPO_ROOT=%s\n' "$REPO_ROOT"
printf 'CODE_TIER=%s\n' "$CODE_TIER"
printf 'CODE_REVISION=%s\n' "$CODE_REVISION"
printf 'CODE_HEAD=%s\n' "$CODE_HEAD"
printf 'CODE_WORKING_TREE=%s\n' "$CODE_WORKING_TREE"
printf 'CODE_STALE_COMMITS=%s\n' "$CODE_STALE_COMMITS"
printf 'CODE_MODULES=%s\n' "${#MODULES[@]}"
printf 'CODE_MISSING_PATHS=%s\n' "$MISSING_PATHS"
printf 'CODE_CHANGED_MODULES=%s\n' "$CHANGED_MODS_CSV"
printf 'CODE_UNCOVERED_CHANGES=%s\n' "$UNCOVERED_CHANGES"
printf 'CODE_INDEX_CONTEXT=%s\n' "$CODE_INDEX_CONTEXT"
printf 'CODE_INDEX_OVERSIZED=%s\n' "$CODE_INDEX_OVERSIZED"
printf 'CODE_SUBPAGE_COUNT=%s\n' "$CODE_SUBPAGE_COUNT"
printf 'CODE_SUBPAGE_OVERSIZED=%s\n' "$SUBPAGE_OVERSIZED"
printf 'CODE_DANGLING_SUBPAGE=%s\n' "$DANGLING_SUBPAGE"

if [[ "$CODE_INDEX_OVERSIZED" == "true" ]]; then
  printf 'code-check: code/INDEX.md 为 %sk 超过上限 %sk，可安排 Tier 2 按顶层分组拆出 code/<group>.md\n' "$CODE_INDEX_CONTEXT" "$CODE_INDEX_LIMIT" >&2
fi

if [[ $DETAIL -eq 1 && -n "$DETAIL_LINES" ]]; then
  printf '%s' "$DETAIL_LINES"
fi
