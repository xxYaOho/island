#!/usr/bin/env bash
# scripts/migrate.sh — 轻量老仓迁移 (v1.0.0)
#
# 职责（幂等、原子、不改 raw 正文）：
#   1. 为缺失 integrated 字段的旧 raw/*.md 补齐 integrated（沿用 ingested 状态）
#   2. 若存在旧 SCHEMA.md 且其 LOCAL_EXTENSIONS 非空、且尚无 config.md，提取为 docs/simple-wiki/config.md
#   3. 报告可安全手工移除的旧样板文件 (LEGACY_REMOVABLE)，绝不静默删除任何文件

set -euo pipefail

usage() {
  printf '用法: %s <WIKI_ROOT>\n' "$(basename "$0")" >&2
  exit 1
}

fail() {
  printf 'ERROR=%s\n' "$1" >&2
  exit 1
}

[[ $# -eq 1 ]] || usage
[[ -d "$1" ]] || fail "WIKI_ROOT_NOT_FOUND"
WIKI_ROOT="$(cd "$1" && pwd -P)"
RAW_DIR="$WIKI_ROOT/raw"
[[ -d "$RAW_DIR" ]] || fail "WIKI_ROOT_INCOMPLETE"

TMP_FILES=()
new_tmp() {
  NEW_TMP="$(mktemp "${WIKI_ROOT}/.yes-wiki-migrate.XXXXXX")"
  TMP_FILES+=("$NEW_TMP")
}
cleanup() {
  if [[ ${#TMP_FILES[@]} -gt 0 ]]; then
    local file
    for file in "${TMP_FILES[@]}"; do
      if [[ -e "$file" ]]; then rm -f -- "$file"; fi
    done
  fi
  return 0
}
trap cleanup EXIT

frontmatter_end() {
  awk 'NR==1 { if ($0 != "---") exit 1; next } /^---[[:space:]]*$/ { print NR; exit }' "$1" 2>/dev/null
}

fm_value() {
  awk -v key="$2" '
    NR==1 { if ($0 != "---") exit; infm=1; next }
    infm && /^---[[:space:]]*$/ { exit }
    infm && /^[[:space:]]/ { next }
    infm && index($0, ":") > 0 {
      pos=index($0, ":")
      if (substr($0, 1, pos-1) == key) {
        value=substr($0, pos+1)
        sub(/[[:space:]]+#.*$/, "", value)
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", value)
        print value; exit
      }
    }
  ' "$1" 2>/dev/null || true
}

fm_count() {
  awk -v key="$2" '
    NR==1 { if ($0 != "---") exit; infm=1; next }
    infm && /^---[[:space:]]*$/ { print count+0; exit }
    infm && /^[[:space:]]/ { next }
    infm && index($0, ":") > 0 && substr($0, 1, index($0, ":")-1) == key { count++ }
    END { if (!infm) print 0 }
  ' "$1" 2>/dev/null || true
}

# --- 1. 预校验与收集缺失 integrated 的旧 raw ---------------------------------
RAW_FILES=()
RAW_INTEGRATED=()
while IFS= read -r raw_file; do
  [[ -z "$raw_file" ]] && continue
  end="$(frontmatter_end "$raw_file")"
  [[ "$end" =~ ^[0-9]+$ ]] || fail "RAW_FRONTMATTER_INVALID:$(basename "$raw_file")"
  [[ "$(fm_count "$raw_file" class)" == "1" && "$(fm_count "$raw_file" ingested)" == "1" ]] || fail "RAW_FRONTMATTER_INVALID:$(basename "$raw_file")"
  integrated_count="$(fm_count "$raw_file" integrated)"
  [[ "$integrated_count" == "0" || "$integrated_count" == "1" ]] || fail "RAW_FRONTMATTER_INVALID:$(basename "$raw_file")"
  class="$(fm_value "$raw_file" class)"
  ingested="$(fm_value "$raw_file" ingested)"
  integrated="$(fm_value "$raw_file" integrated)"
  [[ "$class" == "material" || "$class" == "evidence" ]] || fail "RAW_FRONTMATTER_INVALID:$(basename "$raw_file")"
  [[ "$ingested" == "true" || "$ingested" == "false" ]] || fail "RAW_FRONTMATTER_INVALID:$(basename "$raw_file")"
  if [[ "$integrated_count" == "0" ]]; then
    RAW_FILES+=("$raw_file")
    RAW_INTEGRATED+=("$ingested")
  elif [[ "$integrated" != "false" && "$integrated" != "$ingested" ]]; then
    fail "RAW_STATE_CONFLICT:$(basename "$raw_file")"
  fi
done < <(find "$RAW_DIR" -maxdepth 1 -type f -name '*.md' -print | sort)

render_raw_with_integrated() {
  local source="$1" integrated="$2" end
  end="$(frontmatter_end "$source")"
  awk -v end="$end" -v integrated="$integrated" '
    NR <= end {
      print
      if ($0 ~ /^ingested:[[:space:]]*/) print "integrated: " integrated
    }
  ' "$source"
  tail -n "+$((end + 1))" "$source"
}

replace_file() {
  local source="$1" replacement="$2" dir base temp
  dir="$(cd "$(dirname "$source")" && pwd -P)"
  base="$(basename "$source")"
  temp="$(mktemp "$dir/.${base}.yes-wiki.XXXXXX")"
  TMP_FILES+=("$temp")
  cp "$replacement" "$temp"
  mv "$temp" "$source"
}

RAW_UPDATED=0
if [[ ${#RAW_FILES[@]} -gt 0 ]]; then
  for index in "${!RAW_FILES[@]}"; do
    new_tmp
    staged_raw="$NEW_TMP"
    render_raw_with_integrated "${RAW_FILES[$index]}" "${RAW_INTEGRATED[$index]}" > "$staged_raw"
    replace_file "${RAW_FILES[$index]}" "$staged_raw"
    RAW_UPDATED=$((RAW_UPDATED + 1))
  done
fi

# --- 2. 可选提取旧 SCHEMA.md 的 LOCAL_EXTENSIONS -> config.md ----------------
CONFIG_CREATED=false
SCHEMA_FILE="$WIKI_ROOT/SCHEMA.md"
CONFIG_FILE="$WIKI_ROOT/config.md"
if [[ -f "$SCHEMA_FILE" && ! -f "$CONFIG_FILE" ]]; then
  ext_body="$(awk '
    /^<!-- YES_SWIKI_LOCAL_EXTENSIONS:START -->$/ { on=1; next }
    /^<!-- YES_SWIKI_LOCAL_EXTENSIONS:END -->$/ { exit }
    on { print }
  ' "$SCHEMA_FILE" 2>/dev/null || true)"
  if printf '%s' "$ext_body" | grep -q '[^[:space:]]'; then
    new_tmp
    {
      printf -- '---\n# 从旧 SCHEMA.md 迁移的本地补充规范\n---\n\n## 本地补充规范\n\n%s\n' "$ext_body"
    } > "$NEW_TMP"
    replace_file "$CONFIG_FILE" "$NEW_TMP"
    CONFIG_CREATED=true
  fi
fi

# --- 3. 报告可安全清理的旧样板文件 -------------------------------------------
REMOVABLE=()
for lf in SCHEMA.md LLM_WIKI.md code/SCHEMA.md; do
  if [[ -f "$WIKI_ROOT/$lf" ]]; then REMOVABLE+=("$lf"); fi
done
REMOVABLE_CSV="none"
if [[ ${#REMOVABLE[@]} -gt 0 ]]; then
  REMOVABLE_CSV=""
  for lf in "${REMOVABLE[@]}"; do
    REMOVABLE_CSV="${REMOVABLE_CSV:+${REMOVABLE_CSV},}${lf}"
  done
fi

printf 'WIKI_ROOT=%s\n' "$WIKI_ROOT"
printf 'RAW_UPDATED=%s\n' "$RAW_UPDATED"
printf 'CONFIG_CREATED=%s\n' "$CONFIG_CREATED"
printf 'LEGACY_REMOVABLE=%s\n' "$REMOVABLE_CSV"
printf 'STATUS=OK\n'
