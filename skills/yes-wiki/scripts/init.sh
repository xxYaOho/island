#!/usr/bin/env bash
# scripts/init.sh — 创建 docs/simple-wiki 最小骨架 + 向工作区 AGENTS.md 合并 4 行 wiki 指引
#
# v1.0.0 变更：
#   - 通用 SCHEMA 与 code-SCHEMA 内置于技能，不再向目标仓库拷贝 SCHEMA.md / LLM_WIKI.md
#   - 仅创建：raw/、wiki/INDEX.md、LOG.md、LINT.md（Git 仓库默认建 code/ 目录）
#   - 幂等、静默（AGENTS.md 创建/追加向 stderr 报告落点）

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REF_DIR="${SCRIPT_DIR}/../reference"

TOPLEVEL="$(git rev-parse --show-toplevel 2>/dev/null || true)"

resolve_wiki_root() {
  local root=""
  if [[ -n "${WIKI_ROOT:-}" ]]; then
    root="$WIKI_ROOT"
    if [[ "$root" != /* ]]; then root="$PWD/$root"; fi
    while [[ "$root" != "/" && "$root" == */ ]]; do root="${root%/}"; done
    if [[ -d "$root" ]]; then root="$(cd "$root" && pwd -P)"; fi
  elif [[ -d "$PWD/docs/simple-wiki" ]]; then
    root="$PWD/docs/simple-wiki"
  elif [[ -n "$TOPLEVEL" && "$TOPLEVEL" != "$PWD" ]]; then
    printf 'init: 重定向至 git toplevel %s\n' "$TOPLEVEL" >&2
    root="$TOPLEVEL/docs/simple-wiki"
  else
    root="$PWD/docs/simple-wiki"
  fi
  printf '%s' "$root"
}

WIKI_ROOT_RESOLVED="$(resolve_wiki_root)"

resolve_workspace_root() {
  if [[ -n "${WORKSPACE_ROOT:-}" ]]; then
    local ws="$WORKSPACE_ROOT"
    if [[ "$ws" != /* ]]; then ws="$PWD/$ws"; fi
    printf '%s' "$ws"
    return
  fi
  local suffix="/docs/simple-wiki"
  if [[ "$WIKI_ROOT_RESOLVED" == *"$suffix" ]]; then
    local ws="${WIKI_ROOT_RESOLVED%"$suffix"}"
    if [[ -n "$ws" ]]; then
      printf '%s' "$ws"
      return
    fi
  fi
  printf '%s' "$PWD"
}

WORKSPACE_ROOT_RESOLVED="$(resolve_workspace_root)"

for tpl in AGENTS.md LINT.md; do
  if [[ ! -f "${REF_DIR}/${tpl}" ]]; then
    echo "错误: 缺失模板源 ${REF_DIR}/${tpl}" >&2
    exit 1
  fi
done

# --- 最小骨架（幂等、静默） ---------------------------------------------------
mkdir -p "${WIKI_ROOT_RESOLVED}/raw" "${WIKI_ROOT_RESOLVED}/wiki"

# Git 仓库默认创建 code/ 目录（不创建空的 code/INDEX.md）
if [[ -d "$WORKSPACE_ROOT_RESOLVED" ]] && git -C "$WORKSPACE_ROOT_RESOLVED" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  mkdir -p "${WIKI_ROOT_RESOLVED}/code"
fi

if [[ ! -f "${WIKI_ROOT_RESOLVED}/wiki/INDEX.md" ]]; then
  cat > "${WIKI_ROOT_RESOLVED}/wiki/INDEX.md" <<'EOF'
# INDEX

> [!IMPORTANT]
> Headline 2 为主题聚类, 无主题内容默认放在 Headline 1 中. 同主题条目达到 3 条时, 为它们创建独立主题.
> 每页一行, 先查阅编译后的知识, 按需查阅源材料:
> `- [title](<file>.md) | <context>k | <一句话描述> | tag, tag`

EOF
fi

if [[ ! -f "${WIKI_ROOT_RESOLVED}/LOG.md" ]]; then
  cat > "${WIKI_ROOT_RESOLVED}/LOG.md" <<'EOF'
# LOG

> [!IMPORTANT]
> 倒序添加, 最新日志在上方. Headline 2 为日期, 内部收纳多条日志.
> ~~~
> ## YYYY-MM-DD
> - <ingest|lint|code> | <主题或页面> | <一句话说明>
> ~~~

EOF
fi

if [[ ! -f "${WIKI_ROOT_RESOLVED}/LINT.md" ]]; then
  cp "${REF_DIR}/LINT.md" "${WIKI_ROOT_RESOLVED}/LINT.md"
fi

# --- AGENTS.md (工作区根) — 合并 4 行指引 ------------------------------------
AGENTS_FILE="${WORKSPACE_ROOT_RESOLVED}/AGENTS.md"
if [[ ! -f "${AGENTS_FILE}" ]]; then
  cp "${REF_DIR}/AGENTS.md" "${AGENTS_FILE}"
  printf 'create %s (from template)\n' "${AGENTS_FILE}" >&2
else
  while IFS= read -r h2; do
    [[ -z "$h2" ]] && continue
    h2_trimmed="$(printf '%s' "$h2" | sed 's/[[:space:]]*$//')"
    if ! awk -v t="$h2_trimmed" '{ cur=$0; sub(/[[:space:]]+$/, "", cur); if (cur == t) found=1 } END { exit found ? 0 : 1 }' "${AGENTS_FILE}"; then
      printf '\n' >> "${AGENTS_FILE}"
      awk -v t="$h2_trimmed" '$0==t{f=1;print;next} f&&/^##? /&&$0!=t{exit} f{print}' "${REF_DIR}/AGENTS.md" >> "${AGENTS_FILE}"
      printf 'append %s :: %s\n' "${AGENTS_FILE}" "${h2_trimmed}" >&2
    fi
  done < <(grep -oE '^## .+' "${REF_DIR}/AGENTS.md" || true)
fi
