#!/usr/bin/env bash
# scripts/doctor.sh — simple-wiki 馆藏与 Code Wiki 健康状态上报 (v1.0.0)
#
# 用法: scripts/doctor.sh [--detail [ingest|maintain|all]]
# 输出: 头条层 KEY=VALUE; --detail 追加名单层 KEY: value。诊断告警走 stderr。
# v1.0.0 变更:
#   - 通用 SCHEMA 内置于技能，不再要求目标仓库存在 SCHEMA.md / LLM_WIKI.md
#   - 旧仓遗留的 SCHEMA.md / LLM_WIKI.md 仅作信息提示 (LEGACY_BOILERPLATE)，绝不阻塞读写
#   - 支持可选 docs/simple-wiki/config.md 覆盖阈值（env > config.md > 默认值）
#   - Git 仓库或存在 code/INDEX.md 时自动集成 code-check.sh 摘要

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DETAIL_SCOPE=""
case "$#" in
  0) ;;
  1)
    if [[ "$1" == "--detail" ]]; then DETAIL_SCOPE="all"; else
      printf '用法: %s [--detail [ingest|maintain|all]]\n' "$(basename "$0")" >&2
      exit 1
    fi
    ;;
  2)
    if [[ "$1" == "--detail" && ( "$2" == "ingest" || "$2" == "maintain" || "$2" == "all" ) ]]; then
      DETAIL_SCOPE="$2"
    else
      printf '用法: %s [--detail [ingest|maintain|all]]\n' "$(basename "$0")" >&2
      exit 1
    fi
    ;;
  *)
    printf '用法: %s [--detail [ingest|maintain|all]]\n' "$(basename "$0")" >&2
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
    printf 'doctor: 重定向至 git toplevel %s\n' "$TOPLEVEL" >&2
    root="$TOPLEVEL/docs/simple-wiki"
  else
    local marker_found=0 m
    for m in AGENTS.md CLAUDE.md package.json pyproject.toml go.mod Cargo.toml mise.toml .mise.toml; do
      if [[ -e "$PWD/$m" ]]; then marker_found=1; break; fi
    done
    if [[ $marker_found -eq 0 ]]; then
      printf 'doctor: CWD 不像工作区根 (非 git 目录且无项目标记), 建议核对位置或显式设置 WIKI_ROOT\n' >&2
    fi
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
CONFIG_FILE="$WIKI_ROOT_RESOLVED/config.md"
PAGE_LIMIT="${WIKI_PAGE_LIMIT:-$(config_int "$CONFIG_FILE" page_limit 8)}"
INDEX_LIMIT="${WIKI_INDEX_LIMIT:-$(config_int "$CONFIG_FILE" index_limit 32)}"

# --- 最小骨架件判定 → 首位短路（不再要求 SCHEMA.md / LLM_WIKI.md） -----------
SKELETON_MISSING=0
if [[ ! -d "$WIKI_ROOT_RESOLVED" ]]; then
  SKELETON_MISSING=1
else
  for f in raw wiki LOG.md LINT.md; do
    if [[ ! -e "$WIKI_ROOT_RESOLVED/$f" ]]; then SKELETON_MISSING=1; break; fi
  done
  if [[ ! -e "$WIKI_ROOT_RESOLVED/wiki/INDEX.md" ]]; then SKELETON_MISSING=1; fi
fi

if [[ $SKELETON_MISSING -eq 1 ]]; then
  printf 'NEED_INIT=true\n'
  printf 'WIKI_ROOT=%s\n' "$WIKI_ROOT_RESOLVED"
  printf 'SKILL_SCRIPTS_DIR=%s\n' "$SCRIPT_DIR"
  exit 0
fi

# --- 工具函数 ----------------------------------------------------------------
fm_top_value() {
  awk -v k="$2" '
    NR==1 { if ($0 != "---") exit; infm=1; next }
    infm && /^---[[:space:]]*$/ { exit }
    infm && /^[[:space:]]/ { next }
    infm && index($0, ":") > 0 {
      pos = index($0, ":")
      if (substr($0, 1, pos-1) == k) {
        val = substr($0, pos+1)
        c = index(val, " #")
        if (c > 0) val = substr(val, 1, c-1)
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", val)
        print val
        exit
      }
    }
  ' "$1" 2>/dev/null || true
}

has_fm_block() {
  awk 'NR==1 { if ($0 != "---") exit 1; next } /^---[[:space:]]*$/ { found=1; exit 0 } END { if (!found) exit 1 }' "$1" 2>/dev/null
}

actual_k() {
  local out t k
  out="$(bash "$SCRIPT_DIR/calculation-token.sh" "$1")"
  t="$(printf '%s\n' "$out" | sed -n 's/^tokens=//p')"
  k="$(printf '%s\n' "$out" | sed -n 's/^context=//p')"
  printf '%s\t%s' "$k" "$t"
}

LOCAL_CONFIG="absent"
if [[ -f "$CONFIG_FILE" ]]; then LOCAL_CONFIG="present"; fi

LEGACY_ITEMS=()
for lf in SCHEMA.md LLM_WIKI.md code/SCHEMA.md; do
  if [[ -f "$WIKI_ROOT_RESOLVED/$lf" ]]; then LEGACY_ITEMS+=("$lf"); fi
done
LEGACY_BOILERPLATE="none"
if [[ ${#LEGACY_ITEMS[@]} -gt 0 ]]; then
  LEGACY_BOILERPLATE=""
  for lf in "${LEGACY_ITEMS[@]}"; do
    LEGACY_BOILERPLATE="${LEGACY_BOILERPLATE:+${LEGACY_BOILERPLATE},}${lf}"
  done
  if [[ -f "$WIKI_ROOT_RESOLVED/SCHEMA.md" ]]; then
    has_local_ext="$(awk '
      /^<!-- YES_SWIKI_LOCAL_EXTENSIONS:START -->$/ { on=1; next }
      /^<!-- YES_SWIKI_LOCAL_EXTENSIONS:END -->$/ { exit }
      on && /[^[:space:]]/ { print "yes"; exit }
    ' "$WIKI_ROOT_RESOLVED/SCHEMA.md" 2>/dev/null || true)"
    if [[ "$has_local_ext" == "yes" && "$LOCAL_CONFIG" == "absent" ]]; then
      printf 'doctor: 旧 SCHEMA.md 含有本地补充内容，可运行 migrate.sh 迁移至 config.md\n' >&2
    fi
  fi
fi

RAW_COUNT=0; RAW_PENDING=0; RAW_PENDING_EVID=0; RAW_UNINTEGRATED=0; RAW_INGEST_ORPHAN=0
RAW_INVALID_FM=0; RAW_INVALID_STATE=0
PAGE_COUNT=0; PAGE_OVERSIZED=0; CONTEXT_DRIFT=0; XLINK_DANGLING=0; XLINK_RAW=0
INDEX_ROWS=0; INDEX_UNLISTED=0; INDEX_DANGLING=0; INDEX_CONTEXT=0
LINT_BODY=0; LINT_ESCALATE=0; LINT_PARSE="ok"; PAGE_CONTESTED_UNLINTED=0
D_P=""; D_PE=""; D_NF=""; D_UI=""; D_UR=""; D_IS=""; D_CU=""; D_IFM=""; D_OS=""; D_DR=""; D_XD=""; D_XR=""; D_IU=""; D_ID=""; D_LU=""; D_LS=""
INGESTED_RAW=()
UNINTEGRATED_RAW=()
CONTESTED_PAGES=()

# --- raw/ 检查 ---------------------------------------------------------------
RAW_COUNT="$(find "$WIKI_ROOT_RESOLVED/raw" -maxdepth 1 -type f 2>/dev/null | wc -l | tr -d ' ')"

while IFS= read -r f; do
  [[ -z "$f" ]] && continue
  name="$(basename "$f")"
  if [[ "$name" != *.md ]]; then continue; fi
  if ! head -n 1 "$f" | grep -q '^---$'; then
    RAW_INVALID_FM=$((RAW_INVALID_FM+1))
    D_IFM="${D_IFM}NO_FRONTMATTER: raw/${name}
"
    continue
  fi
  if ! has_fm_block "$f"; then
    RAW_INVALID_FM=$((RAW_INVALID_FM+1))
    D_IFM="${D_IFM}INVALID_FM: raw/${name} (unclosed block)
"
    continue
  fi
  cls="$(fm_top_value "$f" class)"
  ing="$(fm_top_value "$f" ingested)"
  integrated="$(fm_top_value "$f" integrated)"
  bad=""
  if [[ -z "$cls" ]]; then bad="missing class key"; fi
  if [[ -z "$ing" ]]; then bad="${bad:+$bad; }missing ingested key"; fi
  if [[ -z "$integrated" ]]; then bad="${bad:+$bad; }missing integrated key"; fi
  if [[ -n "$cls" && "$cls" != "material" && "$cls" != "evidence" ]]; then bad="${bad:+$bad; }class not in enum"; fi
  if [[ -n "$ing" && "$ing" != "true" && "$ing" != "false" ]]; then bad="${bad:+$bad; }ingested not bool"; fi
  if [[ -n "$integrated" && "$integrated" != "true" && "$integrated" != "false" ]]; then bad="${bad:+$bad; }integrated not bool"; fi
  if [[ -n "$bad" ]]; then
    RAW_INVALID_FM=$((RAW_INVALID_FM+1))
    D_IFM="${D_IFM}INVALID_FM: raw/${name} (${bad})
"
    continue
  fi
  if [[ "$ing" == "false" && "$integrated" == "true" ]]; then
    RAW_INVALID_STATE=$((RAW_INVALID_STATE+1))
    D_IS="${D_IS}INVALID_STATE: raw/${name} (ingested=false, integrated=true)
"
    continue
  fi
  if [[ "$ing" == "false" ]]; then
    if [[ "$cls" == "material" ]]; then
      RAW_PENDING=$((RAW_PENDING+1))
      D_P="${D_P}PENDING: raw/${name}
"
    else
      RAW_PENDING_EVID=$((RAW_PENDING_EVID+1))
      D_PE="${D_PE}PENDING_EVIDENCE: raw/${name}
"
    fi
  else
    INGESTED_RAW+=("raw/${name}")
    if [[ "$integrated" == "false" ]]; then
      RAW_UNINTEGRATED=$((RAW_UNINTEGRATED+1))
      UNINTEGRATED_RAW+=("raw/${name}")
      D_UI="${D_UI}UNINTEGRATED: raw/${name}
"
    fi
  fi
done < <(find "$WIKI_ROOT_RESOLVED/raw" -maxdepth 1 -type f -name '*.md' 2>/dev/null | sort)

# --- wiki/ 页检查 ------------------------------------------------------------
shopt -s nullglob
WIKI_FILES=()
for f in "$WIKI_ROOT_RESOLVED/wiki"/*.md; do
  name="$(basename "$f")"
  if [[ "$name" == "INDEX.md" ]]; then continue; fi
  WIKI_FILES+=("$f")
done
shopt -u nullglob
PAGE_COUNT=${#WIKI_FILES[@]}

scan_page_links() {
  local f="$1" src="$2"
  grep -oE '\[[^]]*\]\([^)]+\)' "$f" 2>/dev/null | sed 's/^\[[^]]*\](//; s/)$//' | while IFS= read -r target; do
    target="${target%%[[:space:]]*}"
    target="${target%%#*}"
    case "$target" in
      http://*|https://*|mailto:*|'') continue ;;
    esac
    target="${target#./}"
    case "$target" in
      ../raw/*.md)
        if [[ ! -f "$WIKI_ROOT_RESOLVED/raw/$(basename "$target")" ]]; then
          printf 'XRAW\twiki/%s\traw/%s\n' "$src" "$(basename "$target")"
        fi
        ;;
      *.md)
        if [[ "$target" == */* ]]; then continue; fi
        if [[ ! -f "$WIKI_ROOT_RESOLVED/wiki/$target" ]]; then
          printf 'XD\twiki/%s\twiki/%s\n' "$src" "$target"
        fi
        ;;
    esac
  done
}

scan_sources() {
  local f="$1" src="$2"
  awk -v src="$src" '
    NR==1 { if ($0=="---") { in_fm=1; next } else exit }
    in_fm && /^---[[:space:]]*$/ { exit }
    in_fm && /^sources:/ {
      val=$0
      sub(/^sources:[[:space:]]*/, "", val)
      if (val ~ /^\[/) {
        gsub(/^\[|\]$/, "", val)
        n=split(val, items, ",")
        for (i=1;i<=n;i++) emit(items[i])
        next
      } else if (val ~ /^-/) {
        emit(val); in_block=1; next
      } else { in_block=1; next }
    }
    in_fm && in_block && /^[-[:space:]]/ && !/^sources:/ {
      if ($0 ~ /^[[:space:]]*-/) { emit($0) } else { in_block=0 }
    }
    in_fm && !/^[-[:space:]]/ { in_block=0 }
    function emit(s) {
      sub(/^[[:space:]]*-[[:space:]]*/, "", s)
      sub(/^#.*$/, "", s); sub(/[[:space:]]#.*$/, "", s)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", s)
      if (s != "" && s !~ /\.md$/) s = s ".md"
      if (s != "" && s !~ /^raw\//) s = "raw/" s
      if (s != "") print "XSRC\twiki/" src "\t" s
    }
  ' "$f" 2>/dev/null
}

LINK_RESULTS=""
if [[ ${#WIKI_FILES[@]} -gt 0 ]]; then
  for f in "${WIKI_FILES[@]}"; do
    name="$(basename "$f")"
    read -r ak at <<<"$(actual_k "$f")"
    if (( ak > PAGE_LIMIT )); then
      PAGE_OVERSIZED=$((PAGE_OVERSIZED+1))
      D_OS="${D_OS}OVERSIZED: wiki/${name} (${ak}k)
"
    fi
    declared="$(fm_top_value "$f" context)"
    if [[ -n "$declared" && "$declared" =~ ^[0-9]+$ && "$declared" != "$ak" ]]; then
      CONTEXT_DRIFT=$((CONTEXT_DRIFT+1))
      D_DR="${D_DR}DRIFT: wiki/${name} (declared ${declared}k, actual ${ak}k)
"
    fi
    if [[ "$(fm_top_value "$f" status)" == "contested" ]]; then
      CONTESTED_PAGES+=("$name")
    fi
    LINK_RESULTS="${LINK_RESULTS}$(scan_page_links "$f" "$name")
$(scan_sources "$f" "$name")
"
  done
fi

SOURCE_REFS=""
SOURCE_PAGE_REFS=""
while IFS=$'\t' read -r kind src target; do
  [[ -z "$kind" ]] && continue
  if [[ "$kind" == "XD" ]]; then
    XLINK_DANGLING=$((XLINK_DANGLING+1))
    D_XD="${D_XD}XLINK_DANGLING: ${src} -> ${target}
"
  elif [[ "$kind" == "XRAW" ]]; then
    XLINK_RAW=$((XLINK_RAW+1))
    D_XR="${D_XR}XLINK_RAW: ${src} (link) -> ${target}
"
  elif [[ "$kind" == "XSRC" ]]; then
    SOURCE_REFS="${SOURCE_REFS}${target}
"
    SOURCE_PAGE_REFS="${SOURCE_PAGE_REFS}${target}"$'\t'"${src}"$'\n'
    if [[ ! -f "$WIKI_ROOT_RESOLVED/$target" ]]; then
      XLINK_RAW=$((XLINK_RAW+1))
      D_XR="${D_XR}XLINK_RAW: ${src} (sources) -> ${target}
"
    fi
  fi
done <<<"$LINK_RESULTS"

if [[ ${#UNINTEGRATED_RAW[@]} -gt 0 ]]; then
  for raw_path in "${UNINTEGRATED_RAW[@]}"; do
    while IFS=$'\t' read -r source_raw source_page; do
      if [[ "$source_raw" == "$raw_path" && -n "$source_page" ]]; then
        D_UR="${D_UR}UNINTEGRATED_SOURCE: ${raw_path} -> ${source_page}
"
      fi
    done <<<"$SOURCE_PAGE_REFS"
  done
fi

if [[ ${#INGESTED_RAW[@]} -gt 0 ]]; then
  for raw_path in "${INGESTED_RAW[@]}"; do
    if ! grep -Fqx "$raw_path" <<<"$SOURCE_REFS"; then
      RAW_INGEST_ORPHAN=$((RAW_INGEST_ORPHAN+1))
      D_NF="${D_NF}INGEST_ORPHAN: ${raw_path}
"
    fi
  done
fi

# --- INDEX 检查 --------------------------------------------------------------
INDEX_FILE="$WIKI_ROOT_RESOLVED/wiki/INDEX.md"
INDEX_TARGETS=""
if [[ -f "$INDEX_FILE" ]]; then
  while IFS= read -r line; do
    [[ -z "$line" ]] && continue
    INDEX_ROWS=$((INDEX_ROWS+1))
    tgt="$(printf '%s\n' "$line" | sed -n 's/.*](\([^)]*\)).*/\1/p' | sed 's/#.*$//; s/^\.\///')"
    INDEX_TARGETS="${INDEX_TARGETS}${tgt}
"
  done < <(grep -E '^- \[' "$INDEX_FILE" || true)
  read -r ik it <<<"$(actual_k "$INDEX_FILE")"
  INDEX_CONTEXT="$ik"
fi

while IFS= read -r tgt; do
  [[ -z "$tgt" ]] && continue
  if [[ ! -f "$WIKI_ROOT_RESOLVED/wiki/$tgt" ]]; then
    INDEX_DANGLING=$((INDEX_DANGLING+1))
    D_ID="${D_ID}INDEX_DANGLING: wiki/${tgt}
"
  fi
done <<<"$INDEX_TARGETS"

if [[ ${#WIKI_FILES[@]} -gt 0 ]]; then
  for f in "${WIKI_FILES[@]}"; do
    name="$(basename "$f")"
    if ! grep -qF "](${name})" "$INDEX_FILE" 2>/dev/null; then
      INDEX_UNLISTED=$((INDEX_UNLISTED+1))
      D_IU="${D_IU}INDEX_UNLISTED: wiki/${name}
"
    fi
  done
fi

# --- LINT 解析 ---------------------------------------------------------------
LINT_FILE="$WIKI_ROOT_RESOLVED/LINT.md"
SEP_COUNT="$(grep -c '^## ESCALATE$' "$LINT_FILE" 2>/dev/null || true)"
[[ -z "$SEP_COUNT" ]] && SEP_COUNT=0
LINT_TYPES_OUT=""
if [[ "$SEP_COUNT" -ne 1 ]]; then
  LINT_PARSE="dirty"
  if [[ "$SEP_COUNT" -eq 0 ]]; then
    D_LS="LINT_STRUCTURE: 分隔符缺失
"
  else
    D_LS="LINT_STRUCTURE: 分隔符出现 ${SEP_COUNT} 次
"
  fi
  LINT_BODY="$(grep -c '^- ' "$LINT_FILE" 2>/dev/null || true)"
  [[ -z "$LINT_BODY" ]] && LINT_BODY=0
else
  lint_parse_results="$(awk '
    BEGIN { sep=0; body=0; esc=0; dirty=0 }
    /^## ESCALATE$/ { sep=1; next }
    /^- / {
      n = split($0, cols, "|")
      if (n >= 3) {
        t = cols[2]; gsub(/^[[:space:]]+|[[:space:]]+$/, "", t)
        if (t=="contradiction"||t=="stale"||t=="orphan"||t=="index-drift"||t=="other") {
          if (sep==0) { body++; types[t]++ } else { esc++ }
          next
        }
      }
      dirty=1
    }
    END {
      printf "%d\t%d\t%d\t", body, esc, dirty
      first=1
      for (k in types) { if (!first) printf ","; printf "%s:%d", k, types[k]; first=0 }
      printf "\n"
    }
  ' "$LINT_FILE")"
  IFS=$'\t' read -r LINT_BODY LINT_ESCALATE LINT_DIRTY LINT_TYPES_OUT <<<"$lint_parse_results"
  if [[ "$LINT_DIRTY" == "1" ]]; then
    LINT_PARSE="dirty"
    D_LU="$(awk '
      /^## ESCALATE$/ { sep=1 }
      /^- / {
        n = split($0, cols, "|")
        ok = 0
        if (n >= 3) {
          t = cols[2]; gsub(/^[[:space:]]+|[[:space:]]+$/, "", t)
          if (t=="contradiction"||t=="stale"||t=="orphan"||t=="index-drift"||t=="other") ok=1
        }
        if (!ok) {
          line=$0; if (length(line)>80) line=substr(line,1,80) "..."
          printf "LINT_UNPARSED: %s\n", line
        }
      }
    ' "$LINT_FILE")"
  fi
fi

if [[ ${#CONTESTED_PAGES[@]} -gt 0 ]]; then
  for page_name in "${CONTESTED_PAGES[@]}"; do
    short_name="${page_name%.md}"
    if ! grep -Fq -- "- ${page_name} |" "$LINT_FILE" 2>/dev/null && \
       ! grep -Fq -- "- ${short_name} |" "$LINT_FILE" 2>/dev/null && \
       ! grep -Fq -- "- wiki/${page_name} |" "$LINT_FILE" 2>/dev/null && \
       ! grep -Fq -- "- wiki/${short_name} |" "$LINT_FILE" 2>/dev/null; then
      PAGE_CONTESTED_UNLINTED=$((PAGE_CONTESTED_UNLINTED+1))
      D_CU="${D_CU}CONTESTED_UNLINTED: wiki/${page_name}
"
    fi
  done
fi

# --- Code Wiki 联动检查（Git 仓库或已建 code/INDEX.md 时） --------------------
CODE_SUMMARY=""
CODE_DETAIL=""
WS_PROBE="$PWD"
if [[ "$WIKI_ROOT_RESOLVED" == */docs/simple-wiki ]]; then
  WS_PROBE="${WIKI_ROOT_RESOLVED%/docs/simple-wiki}"
fi
IN_GIT=0
if [[ -d "$WS_PROBE" ]] && git -C "$WS_PROBE" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  IN_GIT=1
fi
if [[ $IN_GIT -eq 1 || -f "$WIKI_ROOT_RESOLVED/code/INDEX.md" ]]; then
  cc_args=()
  if [[ "$DETAIL_SCOPE" == "maintain" || "$DETAIL_SCOPE" == "all" ]]; then
    cc_args=(--detail)
  fi
  cc_out="$(WIKI_ROOT="$WIKI_ROOT_RESOLVED" bash "$SCRIPT_DIR/code-check.sh" "${cc_args[@]}" || true)"
  while IFS= read -r line; do
    [[ -z "$line" ]] && continue
    case "$line" in
      WIKI_ROOT=*|REPO_ROOT=*) continue ;;
      CODE_*) CODE_SUMMARY="${CODE_SUMMARY}${line}
" ;;
      *) CODE_DETAIL="${CODE_DETAIL}${line}
" ;;
    esac
  done <<<"$cc_out"
fi

# --- 输出 --------------------------------------------------------------------
printf 'NEED_INIT=false\n'
printf 'WIKI_ROOT=%s\n' "$WIKI_ROOT_RESOLVED"
printf 'SKILL_SCRIPTS_DIR=%s\n' "$SCRIPT_DIR"
printf 'SCHEMA_MODE=builtin-v1.0.0\n'
printf 'LOCAL_CONFIG=%s\n' "$LOCAL_CONFIG"
printf 'LEGACY_BOILERPLATE=%s\n' "$LEGACY_BOILERPLATE"
printf 'RAW_COUNT=%s\n' "$RAW_COUNT"
printf 'RAW_PENDING=%s\n' "$RAW_PENDING"
printf 'RAW_PENDING_EVIDENCE=%s\n' "$RAW_PENDING_EVID"
printf 'RAW_UNINTEGRATED=%s\n' "$RAW_UNINTEGRATED"
printf 'RAW_INGEST_ORPHAN=%s\n' "$RAW_INGEST_ORPHAN"
printf 'RAW_INVALID_STATE=%s\n' "$RAW_INVALID_STATE"
printf 'RAW_INVALID_FM=%s\n' "$RAW_INVALID_FM"
printf 'PAGE_COUNT=%s\n' "$PAGE_COUNT"
printf 'PAGE_OVERSIZED=%s\n' "$PAGE_OVERSIZED"
printf 'CONTEXT_DRIFT=%s\n' "$CONTEXT_DRIFT"
printf 'XLINK_DANGLING=%s\n' "$XLINK_DANGLING"
printf 'XLINK_RAW=%s\n' "$XLINK_RAW"
printf 'INDEX_ROWS=%s\n' "$INDEX_ROWS"
printf 'INDEX_UNLISTED=%s\n' "$INDEX_UNLISTED"
printf 'INDEX_DANGLING=%s\n' "$INDEX_DANGLING"
printf 'INDEX_CONTEXT=%s\n' "$INDEX_CONTEXT"
printf 'LINT_BODY=%s\n' "$LINT_BODY"
printf 'LINT_ESCALATE=%s\n' "$LINT_ESCALATE"
printf 'LINT_TYPES=%s\n' "$LINT_TYPES_OUT"
printf 'LINT_PARSE=%s\n' "$LINT_PARSE"
printf 'PAGE_CONTESTED_UNLINTED=%s\n' "$PAGE_CONTESTED_UNLINTED"
if [[ -n "$CODE_SUMMARY" ]]; then
  printf '%s' "$CODE_SUMMARY"
fi
if (( INDEX_CONTEXT > INDEX_LIMIT )); then
  printf 'doctor: INDEX_CONTEXT %sk 超过上限 %sk (WIKI_INDEX_LIMIT), 建议与用户讨论收纳\n' "$INDEX_CONTEXT" "$INDEX_LIMIT" >&2
fi

case "$DETAIL_SCOPE" in
  ingest) printf '%b' "$D_P" "$D_PE" "$D_UI" "$D_UR" "$D_NF" "$D_IS" "$D_IFM" ;;
  maintain)
    printf '%b' "$D_NF" "$D_CU" "$D_IS" "$D_IFM" "$D_OS" "$D_DR" "$D_XD" "$D_XR" "$D_IU" "$D_ID" "$D_LU" "$D_LS"
    if [[ -n "$CODE_DETAIL" ]]; then printf '%s' "$CODE_DETAIL"; fi
    ;;
  all)
    printf '%b' "$D_P" "$D_PE" "$D_UI" "$D_UR" "$D_NF" "$D_IS" "$D_CU" "$D_IFM" "$D_OS" "$D_DR" "$D_XD" "$D_XR" "$D_IU" "$D_ID" "$D_LU" "$D_LS"
    if [[ -n "$CODE_DETAIL" ]]; then printf '%s' "$CODE_DETAIL"; fi
    ;;
esac
