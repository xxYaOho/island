#!/bin/bash
# rex-msg.sh — Rex 中 agent 之间的消息：生成带地址的消息文件、送达、等待结果
# 地址只由本脚本从 Rex 读取并校验；agent 只写正文，不手抄 ID，不按标签跨 window 找 pane。
# 用法:
#   rex-msg.sh who
#   rex-msg.sh new <thread> <KIND> --to <pane 标签|block:id> [--window <id>] [--title <标题>]
#                  [--timeout <时长>] [--no-result] [--dir <消息目录>] [--reply-to <请求文件>]
#   rex-msg.sh send <消息文件>
#   rex-msg.sh say --to <pane 标签|block:id> --thread <thread> "<单行文本>" [--window <id>]
#   rex-msg.sh clear --to <pane 标签|block:id> [--window <id>]
#   rex-msg.sh inbox <消息目录> [空闲退出时长]    由 send 在 inbox pane 里自动启动，不手动运行
set -euo pipefail
export LC_ALL=en_US.UTF-8

SELF_NAME="rex-msg.sh"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="${SCRIPT_DIR}/$(basename "$0")"
TEMPLATE_DIR="${SCRIPT_DIR}/rex-msg"
REX="${REX_BIN_DIR:+${REX_BIN_DIR}/rex}"
if [ -z "${REX}" ] || [ ! -x "${REX}" ]; then
  REX="$(command -v rex 2>/dev/null || true)"
fi
DEFAULT_TIMEOUT="4h"
DEFAULT_INBOX_IDLE="2h"
GRACE=8               # RESULT 就绪后先给回送方留出自己发通知的时间，避免重复通知
STUCK_AFTER=120       # lead 输入框被其它内容占用时最多等多久，超时后不强行提交
LOCK_STALE=120        # 持锁方崩溃后，锁保留多久视为陈旧
ALIVE_CHECK_INTERVAL=30  # 等待期间检查 lead pane 存活的间隔秒数（通知前仍必查）
LOCK_BASE="${TMPDIR:-/tmp}/rex-msg/locks"
LOCK_HELD=""

die() { echo "${SELF_NAME}: $2" >&2; exit "$1"; }

usage() {
  cat >&2 <<'USAGE'
用法:
  rex-msg.sh who
  rex-msg.sh new <thread> <KIND> --to <pane 标签|block:id> [--window <id>] [--title <标题>]
                 [--timeout <时长>] [--no-result] [--dir <消息目录>] [--reply-to <请求文件>]
  rex-msg.sh send <消息文件>
  rex-msg.sh say --to <pane 标签|block:id> --thread <thread> "<单行文本>" [--window <id>]
  rex-msg.sh clear --to <pane 标签|block:id> [--window <id>]
KIND: DISPATCH / TASK / FIX / BRIEF 等请求，或 RESULT。时长写 90s、30m、4h。
USAGE
}

[ -n "${REX}" ] || { echo "${SELF_NAME}: 找不到 rex 命令" >&2; exit 75; }
command -v jq >/dev/null 2>&1 || { echo "${SELF_NAME}: 找不到 jq 命令" >&2; exit 75; }

# ---------- 位置与目标 ----------

SELF_SESSION=""; SELF_WINDOW=""; SELF_BLOCK=""

rex_ready() {
  local out
  if ! out="$("${REX}" whoami --json 2>/dev/null)"; then
    die 75 "连不上 Rex socket。当前命令可能运行在沙箱里：请不带沙箱重试；仍然失败就回报 BLOCKED 并附上这条报错"
  fi
  SELF_SESSION="$(printf '%s' "${out}" | jq -r '.session_id // empty')"
  SELF_WINDOW="$(printf '%s' "${out}" | jq -r '.window_id // empty')"
  SELF_BLOCK="$(printf '%s' "${out}" | jq -r '.block_id // empty')"
  if [ -z "${SELF_BLOCK}" ]; then die 75 "当前不在 Rex 的 pane 里，无法确定自己的位置"; fi
}

target_alive() { "${REX}" block inspect "$1" --json >/dev/null 2>&1; }

block_label() { "${REX}" block inspect "$1" --json 2>/dev/null | jq -r '.block.label // empty' || true; }

panes_json() { "${REX}" block ls -w "$1" --json; }

foreground_json() { "${REX}" block call -s "${2:-$1}" -b "$1" process 2>/dev/null || true; }

program_of() {
  local j name path base
  j="$(foreground_json "$1" "${2:-}")"
  name="$(printf '%s' "${j}" | jq -r '.foreground.name // ""' 2>/dev/null || true)"
  path="$(printf '%s' "${j}" | jq -r '.foreground.path // ""' 2>/dev/null || true)"
  base="${name#-}"
  case "${base}" in
    codex) printf 'codex' ;;
    agy) printf 'agy' ;;
    [0-9]*.[0-9]*.[0-9]*) printf 'claude' ;;
    *)
      case "${path}" in
        */claude/*) printf 'claude' ;;
        */agy) printf 'agy' ;;
        *) printf '%s' "${base}" ;;
      esac
      ;;
  esac
  return 0
}

is_known_harness() {
  case "$1" in
    claude|codex|agy) return 0 ;;
    *) return 1 ;;
  esac
}

# 返回 0 表示明确禁止发送（无前台进程、普通 shell 或 inbox 自身）；原因写入 BLOCK_REASON。
program_blocked_reason() {
  local prog="$1" block="$2" session="${3:-}" j label
  BLOCK_REASON=""
  case "${prog}" in
    "")
      BLOCK_REASON="目标 pane 没有运行中的前台程序"
      return 0
      ;;
    zsh|bash|sh|fish|dash|ksh|tcsh|csh|nu|pwsh|login)
      BLOCK_REASON="目标 pane 跑的是 shell（\`${prog}\`），发送文字会被当成命令执行"
      return 0
      ;;
  esac
  j="$(foreground_json "${block}" "${session}")"
  if printf '%s' "${j}" | jq -e '([.foreground, (.ancestors[]?)] | any(. != null and (((.path // "") | contains("rex-msg.sh")) or ((.argv0 // "") | contains("rex-msg.sh")))))' >/dev/null 2>&1; then
    BLOCK_REASON="目标 pane 运行的是 inbox（rex-msg.sh），不是 agent"
    return 0
  fi
  if [ "${prog}" = "sleep" ]; then
    label="$(block_label "${block}")"
    if [ "${label}" = "inbox" ]; then
      BLOCK_REASON="目标 pane 运行的是 inbox，不是 agent"
      return 0
    fi
  fi
  return 1
}

resolve_target() {
  local spec="$1" win="${2:-}" j matches n
  T_BLOCK=""; T_LABEL=""; T_WINDOW=""; T_SESSION="${SELF_SESSION}"
  case "${spec}" in
    block:*)
      if ! j="$("${REX}" block inspect "${spec}" --json 2>/dev/null)"; then
        die 65 "目标 pane 不存在: ${spec}"
      fi
      T_BLOCK="${spec}"
      T_LABEL="$(printf '%s' "${j}" | jq -r '.block.label // empty')"
      T_WINDOW="$(printf '%s' "${j}" | jq -r '.block.window_id // empty')"
      T_SESSION="$(printf '%s' "${j}" | jq -r '.session_id // empty')"
      ;;
    *)
      if [ -z "${win}" ]; then win="${SELF_WINDOW}"; fi
      matches="$(panes_json "${win}" | jq -c --arg l "${spec}" '[.blocks[] | select(.label == $l)]')"
      n="$(printf '%s' "${matches}" | jq 'length')"
      if [ "${n}" != "1" ]; then
        echo "${SELF_NAME}: 在 window ${win} 里按标签 \`${spec}\` 找到 ${n} 个 pane，已停止。" >&2
        panes_json "${win}" | jq -r '.blocks[] | "    pane `\(.label)`  \(.block_id)"' >&2
        die 65 "标签不唯一或不存在。改用 --to block:<完整 ID>；不要放宽到整个 session 去找"
      fi
      T_BLOCK="$(printf '%s' "${matches}" | jq -r '.[0].block_id')"
      T_LABEL="${spec}"
      T_WINDOW="${win}"
      ;;
  esac
  if [ "${T_BLOCK}" = "${SELF_BLOCK}" ]; then die 65 "目标不能是自己所在的 pane"; fi
}

# ---------- 发送锁：同一时刻只允许一个发送方操作同一个 pane 的输入框 ----------

lock_try() {
  local dir="${LOCK_BASE}/$(printf '%s' "$1" | tr ':' '-').lock" i=0 limit mtime age
  limit=$(( $2 * 20 ))
  mkdir -p "${LOCK_BASE}"
  until mkdir "${dir}" 2>/dev/null; do
    mtime="$(stat -f %m "${dir}" 2>/dev/null || echo 0)"
    age=$(( $(date +%s) - mtime ))
    if [ "${age}" -gt "${LOCK_STALE}" ]; then rmdir "${dir}" 2>/dev/null || true; fi
    i=$(( i + 1 ))
    if [ "${i}" -gt "${limit}" ]; then return 1; fi
    sleep 0.05
  done
  LOCK_HELD="${dir}"
}

lock_acquire() {
  if ! lock_try "$1" "$2"; then
    die 75 "等待发送锁超时（$2 秒）：另一个发送方正在操作目标 pane"
  fi
}

lock_release() {
  if [ -n "${LOCK_HELD}" ]; then rmdir "${LOCK_HELD}" 2>/dev/null || true; fi
  LOCK_HELD=""
}
trap 'lock_release' EXIT

# ---------- 输入框：读取、送达、确认 ----------

capture_pane() { "${REX}" capture -s "$2" -b "$1" --trim 2>/dev/null; }

capture_tail() { capture_pane "$1" "$2" | tail -n 10 || true; }

input_line_for() {
  local harness="${3:-}"
  case "${harness}" in
    claude) capture_pane "$1" "$2" | grep -E '^[[:space:]]*❯' | tail -n 1 || true ;;
    codex) capture_pane "$1" "$2" | grep -E '^[[:space:]]*›' | tail -n 1 || true ;;
    agy) capture_pane "$1" "$2" | grep -E '^[[:space:]]*>([[:space:]]|$)' | tail -n 1 || true ;;
    *) capture_pane "$1" "$2" | tail -n 8 | grep -E '^[[:space:]]*(❯|›|>|»)([[:space:]]|$)' | tail -n 1 || true ;;
  esac
}

input_empty_for() {
  local line="$1" harness="${2:-}" body
  case "${harness}" in
    claude)
      body="$(printf '%s' "${line}" | sed -E 's/^[[:space:]]*❯[[:space:]]*//')"
      case "${body}" in
        ""|"Press up to edit queued messages"*) return 0 ;;
      esac
      ;;
    codex)
      body="$(printf '%s' "${line}" | sed -E 's/^[[:space:]]*›[[:space:]]*//')"
      case "${body}" in
        ""|"Ask Codex to do anything"*|"Press up to edit queued messages"*) return 0 ;;
      esac
      ;;
    agy)
      body="$(printf '%s' "${line}" | sed -E 's/^[[:space:]]*>[[:space:]]*//')"
      case "${body}" in
        ""|*"(shift+tab to cycle)"*|"Press up to edit queued messages"*) return 0 ;;
      esac
      ;;
    *)
      body="$(printf '%s' "${line}" | sed -E 's/^[[:space:]]*(❯|›|>|»)[[:space:]]*//')"
      case "${body}" in
        ""|"Press up to edit queued messages"*) return 0 ;;
      esac
      ;;
  esac
  return 1
}

key_enter() { "${REX}" send-key -s "$2" -b "$1" enter >/dev/null 2>&1; }

type_line() { "${REX}" send -s "$2" -b "$1" "$3" >/dev/null 2>&1; }

paste_file() {
  jq -n --arg b "$1" --rawfile t "$3" \
    '{block_id:$b, event:{type:"paste", payload:{text:$t}}}' \
    | "${REX}" api call -s "$2" block.event - >/dev/null 2>&1
}

# 已知 harness（claude / codex / agy）检查是否确实停在输入界面，避开信任确认、权限选择这类菜单；
# 未知非 shell harness 不因界面特征未知而拒绝，只确认能读到屏幕，由送达层走通用提示符或屏幕 diff 兜底。
# at_prompt_check 只返回 0/1 并把原因放进 PROMPT_REASON，供 inbox 这类不能中途退出的调用方使用。
at_prompt_check() {
  local capture last after harness="$3"
  PROMPT_REASON=""
  if ! capture="$(capture_pane "$1" "$2")"; then
    PROMPT_REASON="读不到目标 pane 的屏幕: $1"
    return 1
  fi
  case "${harness}" in
    claude)
      last="$(printf '%s\n' "${capture}" | grep -n -E '^[[:space:]]*❯' | tail -n 1 | cut -d: -f1)"
      if [ -z "${last}" ]; then
        PROMPT_REASON="目标 pane 上没有找到 Claude Code 的输入框"
        return 1
      fi
      after="$(printf '%s\n' "${capture}" | tail -n +"$(( last + 1 ))")"
      printf '%s\n' "${after}" | grep -q '^───' || { PROMPT_REASON="目标 pane 没有停在输入界面上（可能正停在确认或选择菜单里）"; return 1; }
      ;;
    codex)
      last="$(printf '%s\n' "${capture}" | grep -n -E '^[[:space:]]*›' | tail -n 1 | cut -d: -f1)"
      if [ -z "${last}" ]; then
        PROMPT_REASON="目标 pane 上没有找到 Codex 的输入框"
        return 1
      fi
      after="$(printf '%s\n' "${capture}" | tail -n +"$(( last + 1 ))")"
      printf '%s\n' "${after}" | grep -qE 'for shortcuts|for agents' || { PROMPT_REASON="目标 pane 没有停在输入界面上（可能正停在确认或选择菜单里）"; return 1; }
      ;;
    agy)
      last="$(printf '%s\n' "${capture}" | grep -n -E '^[[:space:]]*>([[:space:]]|$)' | tail -n 1 | cut -d: -f1)"
      if [ -z "${last}" ]; then
        PROMPT_REASON="目标 pane 上没有找到 agy 的输入框"
        return 1
      fi
      after="$(printf '%s\n' "${capture}" | tail -n +"$(( last + 1 ))")"
      printf '%s\n' "${after}" | grep -q '^───' || { PROMPT_REASON="目标 pane 没有停在输入界面上（可能正停在确认或选择菜单里）"; return 1; }
      ;;
    *)
      ;;
  esac
  return 0
}

at_prompt() {
  if ! at_prompt_check "$1" "$2" "$3"; then
    die 70 "${PROMPT_REASON}，未发送"
  fi
}

# 回车之后确认消息已被 harness 消费：输入框清空，或里面的内容已经不是刚送入的那条，都算已消费。
# 只有内容原样未动时才补发回车，避免把后来出现的输入（比如人正在写的话）替人提交。
wait_consumed_prompt() {
  local block="$1" session="$2" harness="$3" sent_line="$4" prev_line="${5:-}" try line
  for try in 1 2 3; do
    if ! key_enter "${block}" "${session}"; then return 1; fi
    sleep 1.5
    line="$(input_line_for "${block}" "${session}" "${harness}")"
    if [ -n "${prev_line}" ] && [ "${line}" = "${prev_line}" ]; then return 0; fi
    if input_empty_for "${line}" "${harness}"; then return 0; fi
    if [ "${line}" != "${sent_line}" ]; then return 0; fi
  done
  return 1
}

# 未知 TUI 兜底：回车后屏幕底部内容发生变化即视为已消费；原样未动时最多补发两次回车。
wait_consumed_diff() {
  local block="$1" session="$2" snap_pasted="$3" try snap_after
  for try in 1 2 3; do
    if ! key_enter "${block}" "${session}"; then return 1; fi
    sleep 1.5
    snap_after="$(capture_tail "${block}" "${session}")"
    if [ "${snap_after}" != "${snap_pasted}" ]; then return 0; fi
  done
  return 1
}

deliver_paste() {
  local block="$1" session="$2" file="$3" harness="${4:-}" pre_line pre_snap post_line post_snap
  if is_known_harness "${harness}"; then
    if ! paste_file "${block}" "${session}" "${file}"; then return 1; fi
    sleep 0.8
    post_line="$(input_line_for "${block}" "${session}" "${harness}")"
    if input_empty_for "${post_line}" "${harness}"; then
      echo "${SELF_NAME}: paste 没有进入目标 pane 的输入框" >&2
      return 1
    fi
    wait_consumed_prompt "${block}" "${session}" "${harness}" "${post_line}"
    return $?
  fi
  pre_line="$(input_line_for "${block}" "${session}" "${harness}")"
  pre_snap="$(capture_tail "${block}" "${session}")"
  if ! paste_file "${block}" "${session}" "${file}"; then return 1; fi
  sleep 0.8
  post_line="$(input_line_for "${block}" "${session}" "${harness}")"
  if [ -n "${post_line}" ] && [ "${post_line}" != "${pre_line}" ]; then
    wait_consumed_prompt "${block}" "${session}" "${harness}" "${post_line}" "${pre_line}"
    return $?
  fi
  post_snap="$(capture_tail "${block}" "${session}")"
  if [ "${post_snap}" = "${pre_snap}" ]; then
    sleep 0.5
    post_snap="$(capture_tail "${block}" "${session}")"
    if [ "${post_snap}" = "${pre_snap}" ]; then
      echo "${SELF_NAME}: paste 没有反映在目标 pane 的屏幕上" >&2
      return 1
    fi
  fi
  wait_consumed_diff "${block}" "${session}" "${post_snap}"
}

deliver_line() {
  local block="$1" session="$2" text="$3" harness="${4:-}" pre_line pre_snap post_line post_snap
  if is_known_harness "${harness}"; then
    if ! type_line "${block}" "${session}" "${text}"; then return 1; fi
    sleep 0.5
    post_line="$(input_line_for "${block}" "${session}" "${harness}")"
    if input_empty_for "${post_line}" "${harness}"; then
      echo "${SELF_NAME}: 文字没有进入目标 pane 的输入框" >&2
      return 1
    fi
    wait_consumed_prompt "${block}" "${session}" "${harness}" "${post_line}"
    return $?
  fi
  pre_line="$(input_line_for "${block}" "${session}" "${harness}")"
  pre_snap="$(capture_tail "${block}" "${session}")"
  if ! type_line "${block}" "${session}" "${text}"; then return 1; fi
  sleep 0.5
  post_line="$(input_line_for "${block}" "${session}" "${harness}")"
  if [ -n "${post_line}" ] && [ "${post_line}" != "${pre_line}" ]; then
    wait_consumed_prompt "${block}" "${session}" "${harness}" "${post_line}" "${pre_line}"
    return $?
  fi
  post_snap="$(capture_tail "${block}" "${session}")"
  if [ "${post_snap}" = "${pre_snap}" ]; then
    sleep 0.5
    post_snap="$(capture_tail "${block}" "${session}")"
    if [ "${post_snap}" = "${pre_snap}" ]; then
      echo "${SELF_NAME}: 文字没有反映在目标 pane 的屏幕上" >&2
      return 1
    fi
  fi
  wait_consumed_diff "${block}" "${session}" "${post_snap}"
}

# 发送前统一做的前置检查：目标还活着、不是 shell / inbox；
# 已知 harness（claude / codex / agy）额外要求停在输入界面且输入框为空；
# 其它非 shell harness 不按程序名拦截，只确认屏幕可读，由 deliver_* 走通用提示符或屏幕 diff。
prepare_target() {
  T_HARNESS=""
  if ! target_alive "$1"; then die 65 "目标 pane 已不存在: $1"; fi
  T_HARNESS="$(program_of "$1" "$2")"
  if program_blocked_reason "${T_HARNESS}" "$1" "$2"; then
    die 65 "${BLOCK_REASON}，未发送"
  fi
  at_prompt "$1" "$2" "${T_HARNESS}"
  if is_known_harness "${T_HARNESS}"; then
    if ! input_empty_for "$(input_line_for "$1" "$2" "${T_HARNESS}")" "${T_HARNESS}"; then
      die 65 "目标 pane 的输入框里有未提交的内容，未发送：回车会把它一起提交。先提交或清空它，再重试"
    fi
  fi
}

# ---------- 消息头 ----------

H_KIND=""; H_THREAD=""; H_SESSION=""; H_WINDOW=""; H_CALLBACK=""; H_TO_BLOCK=""
H_RESULT=""; H_REQUEST=""; H_TIMEOUT=""

header_parse() {
  local f="$1" first
  first="$(head -n 1 "${f}")"
  H_KIND="$(printf '%s' "${first}" | sed -nE 's/^# ([A-Z][A-Z0-9_-]*) \[rex:.*/\1/p')"
  H_THREAD="$(printf '%s' "${first}" | sed -nE 's/^# [A-Z][A-Z0-9_-]* \[rex:([^]]+)\].*/\1/p')"
  H_SESSION="$(sed -nE 's/^- session: `([^`]+)`.*/\1/p' "${f}" | head -n 1)"
  H_WINDOW="$(sed -nE 's/^- window: `([^`]+)`.*/\1/p' "${f}" | head -n 1)"
  H_CALLBACK="$(sed -nE 's/^- \*\*callback: `([^`]+)`.*/\1/p' "${f}" | head -n 1)"
  H_TO_BLOCK="$(sed -nE 's/^- 收件 block: `([^`]+)`.*/\1/p' "${f}" | head -n 1)"
  H_RESULT="$(sed -nE 's/^- 回复文件: `([^`]+)`.*/\1/p' "${f}" | head -n 1)"
  H_REQUEST="$(sed -nE 's/^- 回复对象: `([^`]+)`.*/\1/p' "${f}" | head -n 1)"
  H_TIMEOUT="$(sed -nE 's/^- 超时: `([^`]+)`.*/\1/p' "${f}" | head -n 1)"
  if [ -z "${H_KIND}" ] || [ -z "${H_THREAD}" ] || [ -z "${H_SESSION}" ] || [ -z "${H_CALLBACK}" ]; then
    die 65 "消息头不完整（缺少 KIND、线程、session 或 callback）: ${f}"
  fi
}

# ---------- 小工具 ----------

abspath() {
  local p="$1"
  case "${p}" in /*) ;; *) p="${PWD}/${p}" ;; esac
  printf '%s' "${p}"
}

esc() { printf '%s' "$1" | sed -e 's/[\\&|]/\\&/g'; }
ph() { printf 's|{{%s}}|%s|g' "$1" "$(esc "$2")"; }

to_seconds() {
  local v="$1" n u
  case "${v}" in
    ""|*[!0-9smhd]*) return 1 ;;
  esac
  n="${v%%[smhd]*}"
  u="${v#"${n}"}"
  [ -n "${n}" ] || return 1
  case "${u}" in
    ""|s) printf '%s' "${n}" ;;
    m) printf '%s' "$(( n * 60 ))" ;;
    h) printf '%s' "$(( n * 3600 ))" ;;
    d) printf '%s' "$(( n * 86400 ))" ;;
    *) return 1 ;;
  esac
}

last_text_line() { awk 'NF { line = $0 } END { print line }' "$1"; }

result_ready() {
  local last rest
  [ -f "$1" ] || return 1
  last="$(last_text_line "$1")"
  case "${last}" in
    STATUS:*)
      rest="${last#STATUS:}"
      rest="${rest#"${rest%%[![:space:]]*}"}"
      [ -n "${rest}" ]
      return $?
      ;;
  esac
  return 1
}

last_status() {
  local last
  last="$(last_text_line "$1")"
  last="${last#STATUS:}"
  last="${last#"${last%%[![:space:]]*}"}"
  printf '%s' "${last:0:80}"
}

# 一次读完 .wait 文件的全部字段，0 子进程（保留与原 head -n 1 相同的首次匹配语义）
read_wait() {
  local k v
  W_THREAD=""; W_RESULT=""; W_REQUEST=""; W_LEAD=""; W_SESSION=""
  W_CREATED="0"; W_DEADLINE="0"; W_READY_SINCE=""; W_BLOCKED_SINCE=""
  while IFS='=' read -r k v || [ -n "${k}" ]; do
    case "${k}" in
      thread) [ -n "${W_THREAD}" ] || W_THREAD="${v}" ;;
      result) [ -n "${W_RESULT}" ] || W_RESULT="${v}" ;;
      request) [ -n "${W_REQUEST}" ] || W_REQUEST="${v}" ;;
      lead) [ -n "${W_LEAD}" ] || W_LEAD="${v}" ;;
      session) [ -n "${W_SESSION}" ] || W_SESSION="${v}" ;;
      created) [ "${W_CREATED}" != "0" ] || W_CREATED="${v}" ;;
      deadline) [ "${W_DEADLINE}" != "0" ] || W_DEADLINE="${v}" ;;
      ready_since) [ -n "${W_READY_SINCE}" ] || W_READY_SINCE="${v}" ;;
      blocked_since) [ -n "${W_BLOCKED_SINCE}" ] || W_BLOCKED_SINCE="${v}" ;;
    esac
  done < "$1"
}

format_elapsed() {
  local s="$1"
  if [ "${s}" -ge 3600 ]; then
    FMT_OUT="$(( s / 3600 ))h $(( s % 3600 / 60 ))m"
  else
    FMT_OUT="$(( s / 60 ))m $(( s % 60 ))s"
  fi
}

format_duration() {
  local s="$1"
  if [ "${s}" -eq 0 ]; then FMT_OUT="0s"
  elif [ $(( s % 3600 )) -eq 0 ]; then FMT_OUT="$(( s / 3600 ))h"
  elif [ $(( s % 60 )) -eq 0 ]; then FMT_OUT="$(( s / 60 ))m"
  else FMT_OUT="${s}s"; fi
}

fmt_duration() { format_duration "$1"; printf '%s' "${FMT_OUT}"; }

# ---------- inbox：等待目录与 pane ----------

inbox_log() { printf '%s %s\n' "$(date +%H:%M:%S)" "$1" >> "${INBOX_DIR}/inbox/inbox.log"; }

enqueue_wait() {
  local dir="$1" name
  mkdir -p "${dir}/inbox/waits" "${dir}/inbox/done"
  name="$(date +%Y%m%dT%H%M%S)-$2-$$.wait"
  cat > "${dir}/inbox/waits/${name}" <<EOF
thread=$2
result=$3
request=$4
lead=${SELF_BLOCK}
session=${SELF_SESSION}
created=$(date +%s)
deadline=$(( $(date +%s) + $5 ))
EOF
}

ack_wait() {
  local f
  for f in "$1"/inbox/waits/*.wait; do
    [ -e "${f}" ] || continue
    if grep -qxF "result=$2" "${f}"; then
      mv "${f}" "$1/inbox/done/$(basename "${f}" .wait).sender_notified" 2>/dev/null || true
    fi
  done
}

ensure_inbox() {
  local dir="$1" idle="$2" b cwd running out="" found=""
  mkdir -p "${dir}"
  for b in $(panes_json "${SELF_WINDOW}" | jq -r '.blocks[] | select(.label == "inbox") | .block_id'); do
    cwd="$(printf '%s' "$(foreground_json "${b}")" | jq -r '.foreground.cwd // ""' 2>/dev/null || true)"
    running="$(printf '%s' "$(foreground_json "${b}")" | jq -r 'if .foreground then "yes" else "no" end' 2>/dev/null || true)"
    if [ "${cwd}" = "${dir}" ]; then
      if [ "${running}" = "yes" ]; then
        found="${b}"
      else
        die 70 "本 window 里的 inbox pane（${b}）已经停止但没有关闭。请手动关闭它后重试；脚本不会自行关闭 pane"
      fi
    fi
  done
  if [ -n "${found}" ]; then INBOX_BLOCK="${found}"; return 0; fi
  if ! out="$("${REX}" split -b "${SELF_BLOCK}" --split=below --ratio 15 --label inbox --focus=false -c "${dir}" --json -- "${SCRIPT}" inbox "${dir}" "${idle}" 2>&1)"; then
    die 70 "创建 inbox pane 失败: ${out}"
  fi
  INBOX_BLOCK="$(printf '%s' "${out}" | jq -r '.block_ids[0] // empty')"
}

handle_wait() {
  local f="$1" now="$2" check_alive="$3"
  local thread result lead session deadline line status since harness snap
  read_wait "${f}"
  thread="${W_THREAD}"
  result="${W_RESULT}"
  lead="${W_LEAD}"
  session="${W_SESSION}"
  deadline="${W_DEADLINE}"
  [ -n "${session}" ] || session="${INBOX_SESSION}"
  if [ "${check_alive}" = "1" ] && ! target_alive "${lead}"; then
    finish_wait "${f}" "lead_gone" "lead pane 已不存在，停止等待 ${thread}"
    return 0
  fi
  if result_ready "${result}"; then
    since="${W_READY_SINCE}"
    if [ -z "${since}" ]; then
      printf 'ready_since=%s\n' "${now}" >> "${f}"
      return 0
    fi
    if [ $(( now - since )) -lt "${GRACE}" ]; then return 0; fi
    if ! target_alive "${lead}"; then
      finish_wait "${f}" "lead_gone" "lead pane 已不存在，停止等待 ${thread}"
      return 0
    fi
    harness="$(program_of "${lead}" "${session}")"
    if program_blocked_reason "${harness}" "${lead}" "${session}"; then
      finish_wait "${f}" "unsupported" "${thread}: ${BLOCK_REASON}，inbox 不操作它"
      return 0
    fi
    if ! lock_try "${lead}" 5; then return 0; fi
    status="$(last_status "${result}")"
    if is_known_harness "${harness}"; then
      if ! at_prompt_check "${lead}" "${session}" "${harness}"; then
        lock_release
        note_blocked "${f}" "${thread}" "RESULT 就绪，但 lead 没有停在输入界面上" "${now}" "${W_BLOCKED_SINCE}"
        return 0
      fi
      line="$(input_line_for "${lead}" "${session}" "${harness}")"
      if printf '%s' "${line}" | grep -qF "[rex:${thread}]"; then
        if wait_consumed_prompt "${lead}" "${session}" "${harness}" "${line}"; then
          lock_release
          finish_wait "${f}" "flushed" "${thread}: RESULT 就绪，对方漏发回车，已替 lead 回车"
        else
          lock_release
        fi
      elif input_empty_for "${line}" "${harness}"; then
        if deliver_line "${lead}" "${session}" "[rex:${thread}] STATUS: ${status} file: ${result}（由 inbox 代达：未收到回送）" "${harness}"; then
          lock_release
          finish_wait "${f}" "notified" "${thread}: RESULT 就绪但未收到回送，已通知 lead 读取文件"
        else
          lock_release
          inbox_log "${thread}: RESULT 就绪，但通知没能送进 lead 的输入框，下一轮重试"
        fi
      else
        lock_release
        note_blocked "${f}" "${thread}" "RESULT 就绪，但 lead 输入框被其它内容占用" "${now}" "${W_BLOCKED_SINCE}"
      fi
    else
      snap="$(capture_tail "${lead}" "${session}")"
      if [ -z "${snap}" ]; then
        lock_release
        note_blocked "${f}" "${thread}" "RESULT 就绪，但读不到 lead 的屏幕" "${now}" "${W_BLOCKED_SINCE}"
        return 0
      fi
      line="$(input_line_for "${lead}" "${session}" "${harness}")"
      if printf '%s' "${line}" | grep -qF "[rex:${thread}]"; then
        if wait_consumed_prompt "${lead}" "${session}" "${harness}" "${line}"; then
          lock_release
          finish_wait "${f}" "flushed" "${thread}: RESULT 就绪，对方漏发回车，已替 lead 回车"
        else
          lock_release
        fi
      elif deliver_line "${lead}" "${session}" "[rex:${thread}] STATUS: ${status} file: ${result}（由 inbox 代达：未收到回送）" "${harness}"; then
        lock_release
        finish_wait "${f}" "notified" "${thread}: RESULT 就绪但未收到回送，已通知 lead 读取文件"
      else
        lock_release
        inbox_log "${thread}: RESULT 就绪，但通知没能送进 lead 的界面，下一轮重试"
      fi
    fi
  elif [ "${now}" -ge "${deadline}" ]; then
    if ! target_alive "${lead}"; then
      finish_wait "${f}" "lead_gone" "lead pane 已不存在，停止等待 ${thread}"
      return 0
    fi
    harness="$(program_of "${lead}" "${session}")"
    if program_blocked_reason "${harness}" "${lead}" "${session}"; then
      finish_wait "${f}" "unsupported" "${thread}: 等待超时，但${BLOCK_REASON}，inbox 不操作它"
      return 0
    fi
    if lock_try "${lead}" 5; then
      if is_known_harness "${harness}"; then
        if ! at_prompt_check "${lead}" "${session}" "${harness}"; then
          lock_release
          note_blocked "${f}" "${thread}" "等待超时，但 lead 没有停在输入界面上" "${now}" "${W_BLOCKED_SINCE}"
          return 0
        fi
        line="$(input_line_for "${lead}" "${session}" "${harness}")"
        if ! input_empty_for "${line}" "${harness}"; then
          lock_release
          note_blocked "${f}" "${thread}" "等待超时，但 lead 输入框被其它内容占用" "${now}" "${W_BLOCKED_SINCE}"
          return 0
        fi
      fi
      if deliver_line "${lead}" "${session}" "[rex:${thread}] WATCH: 等待超时，RESULT 仍未出现: ${result}" "${harness}"; then
        lock_release
        finish_wait "${f}" "timeout" "${thread}: 等待超时，已通知 lead"
      else
        lock_release
        inbox_log "${thread}: 超时，但通知没能送进 lead 的输入框，下一轮重试"
      fi
    fi
  fi
  return 0
}

# lead 暂时不能被操作（输入框被占用，或没停在输入界面）：先等一会儿再试，超过上限后放弃并留下记录。
note_blocked() {
  local f="$1" thread="$2" msg="$3" now="$4" since="$5"
  if [ -z "${since}" ]; then
    printf 'blocked_since=%s\n' "${now}" >> "${f}"
    inbox_log "${thread}: ${msg}，稍后重试"
  elif [ $(( now - since )) -ge "${STUCK_AFTER}" ]; then
    finish_wait "${f}" "stuck" "${thread}: ${msg}，等待 ${STUCK_AFTER}s 后放弃，未通知"
  fi
}

finish_wait() {
  local base name
  base="${1##*/}"
  name="${base%.wait}.$2"
  printf 'outcome=%s\nnote=%s\nfinished=%s\n' "$2" "$3" "$(date +%s)" >> "$1"
  mv "$1" "${INBOX_DIR}/inbox/done/${name}"
  inbox_log "$3"
}

draw_inbox() {
  local now="$1" now_hms="$2" pending="$3" idle="$4" last_busy="$5"
  local f l line_str log_lines frame="" idle_str elapsed_str
  local el=$'\033[K' nl=$'\n'
  frame="inbox  ${INBOX_DIR}${el}${nl}${el}${nl}"
  if [ "${pending}" -eq 0 ]; then
    if [ "${idle}" -eq 0 ]; then
      frame="${frame}没有等待中的任务。已关闭空闲自动退出（REX_MSG_INBOX_IDLE=0）。${el}${nl}${el}${nl}"
    else
      format_duration "${idle}"; idle_str="${FMT_OUT}"
      format_elapsed "$(( now - last_busy ))"; elapsed_str="${FMT_OUT}"
      frame="${frame}没有等待中的任务。空闲 ${idle_str} 后自动关闭（已空闲 ${elapsed_str}）。${el}${nl}${el}${nl}"
    fi
  else
    frame="${frame}${now_hms}  等待 ${pending} 条${el}${nl}"
    for f in "${INBOX_DIR}"/inbox/waits/*.wait; do
      [ -e "${f}" ] || continue
      read_wait "${f}"
      format_elapsed "$(( now - W_CREATED ))"; elapsed_str="${FMT_OUT}"
      printf -v line_str '  %-28s 已等 %-12s %s' "${W_THREAD}" "${elapsed_str}" "${W_RESULT##*/}"
      frame="${frame}${line_str}${el}${nl}"
    done
    frame="${frame}${el}${nl}"
  fi
  frame="${frame}最近:${el}${nl}"
  if [ -f "${INBOX_DIR}/inbox/inbox.log" ]; then
    log_lines="$(tail -n 4 "${INBOX_DIR}/inbox/inbox.log" 2>/dev/null || true)"
    if [ -n "${log_lines}" ]; then
      while IFS= read -r l; do
        frame="${frame}  ${l}${el}${nl}"
      done <<EOF
${log_lines}
EOF
    fi
  fi
  printf '\033[?2026h\033[H%s\033[J\033[?2026l' "${frame}"
}

inbox_run_cleanup() {
  rm -f "${INBOX_DIR}/inbox/.run/pid" 2>/dev/null || true
  rmdir "${INBOX_DIR}/inbox/.run" 2>/dev/null || true
}

cmd_inbox() {
  local idle_spec="${2:-${INBOX_IDLE}}" idle now now_hms now_pair last_busy last_alive_check check_alive pending f old idle_label
  if ! idle="$(to_seconds "${idle_spec}")"; then
    die 65 "空闲退出时长写法不对: ${idle_spec}（示例 2h、30m、300 或 0）"
  fi
  INBOX_DIR="$1"
  rex_ready
  INBOX_SESSION="${SELF_SESSION}"
  mkdir -p "${INBOX_DIR}/inbox/waits" "${INBOX_DIR}/inbox/done"
  if ! mkdir "${INBOX_DIR}/inbox/.run" 2>/dev/null; then
    old="$(cat "${INBOX_DIR}/inbox/.run/pid" 2>/dev/null || true)"
    if [ -n "${old}" ] && kill -0 "${old}" 2>/dev/null; then
      echo "inbox 已在运行（pid ${old}）"
      exit 0
    fi
    inbox_run_cleanup
    mkdir "${INBOX_DIR}/inbox/.run"
  fi
  echo $$ > "${INBOX_DIR}/inbox/.run/pid"
  trap 'lock_release; inbox_run_cleanup; printf "\033[?25h"' EXIT
  printf '\033[?25l\033[H\033[2J'
  if [ "${idle}" -eq 0 ]; then
    idle_label="关闭"
  else
    format_duration "${idle}"; idle_label="${FMT_OUT}"
  fi
  inbox_log "inbox 启动（pane ${SELF_BLOCK}，空闲退出 ${idle_label}）"
  last_busy="$(date +%s)"
  last_alive_check=0
  while :; do
    now_pair="$(date '+%s %H:%M:%S')"
    now="${now_pair%% *}"
    now_hms="${now_pair#* }"
    check_alive=0
    if [ $(( now - last_alive_check )) -ge "${ALIVE_CHECK_INTERVAL}" ]; then
      check_alive=1
      last_alive_check="${now}"
    fi
    pending=0
    for f in "${INBOX_DIR}"/inbox/waits/*.wait; do
      [ -e "${f}" ] || continue
      handle_wait "${f}" "${now}" "${check_alive}" || true
      if [ -e "${f}" ]; then
        pending=$(( pending + 1 ))
      fi
    done
    draw_inbox "${now}" "${now_hms}" "${pending}" "${idle}" "${last_busy}"
    if [ "${pending}" -eq 0 ]; then
      if [ "${idle}" -gt 0 ] && [ $(( now - last_busy )) -ge "${idle}" ]; then
        format_duration "${idle}"
        inbox_log "空闲 ${FMT_OUT}，inbox 退出"
        printf '\033[2J\033[H'
        exit 0
      fi
    else
      last_busy="${now}"
    fi
    sleep 3
  done
}

# ---------- 子命令 ----------

cmd_who() {
  local id label prog mark self_label
  rex_ready
  self_label="$(block_label "${SELF_BLOCK}")"
  echo "自己: block \`${SELF_BLOCK}\`（pane \`${self_label}\`）"
  echo "      window \`${SELF_WINDOW}\`   session \`${SELF_SESSION}\`"
  echo
  echo "本 window 的 pane（只有这里可以按标签找 pane）:"
  panes_json "${SELF_WINDOW}" | jq -r '.blocks[] | "\(.block_id)\t\(.label)"' \
    | while IFS=$'\t' read -r id label; do
        prog="$(program_of "${id}")"
        mark=" "
        if [ "${id}" = "${SELF_BLOCK}" ]; then mark="*"; fi
        printf '  %s %-20s %-10s %s\n' "${mark}" "${label}" "${prog}" "${id}"
      done
  echo
  echo "本 session 的其它 window（只列出，不在这里找 pane）:"
  "${REX}" session inspect "${SELF_SESSION}" --json | jq -r --arg w "${SELF_WINDOW}" \
    '.windows[] | select(.window_id != $w) | "  \(.label): " + ([.layers[].blocks[].label] | join(", "))' || true
}

cmd_new() {
  local thread="$1" kind="$2"
  shift 2
  local to_spec="" win="" title="" timeout_spec="${DEFAULT_TIMEOUT}" with_result=1 msgdir="" reply_to=""
  local timeout_s root base path n result_path="" from_label out request_title
  while [ $# -gt 0 ]; do
    case "$1" in
      --to) [ $# -ge 2 ] || die 64 "--to 需要一个值"; to_spec="$2"; shift 2 ;;
      --window) [ $# -ge 2 ] || die 64 "--window 需要一个值"; win="$2"; shift 2 ;;
      --title) [ $# -ge 2 ] || die 64 "--title 需要一个值"; title="$2"; shift 2 ;;
      --timeout) [ $# -ge 2 ] || die 64 "--timeout 需要一个值"; timeout_spec="$2"; shift 2 ;;
      --dir) [ $# -ge 2 ] || die 64 "--dir 需要一个值"; msgdir="$2"; shift 2 ;;
      --reply-to) [ $# -ge 2 ] || die 64 "--reply-to 需要一个值"; reply_to="$2"; shift 2 ;;
      --no-result) with_result=0; shift ;;
      *) die 64 "未知参数: $1" ;;
    esac
  done
  case "${thread}" in ""|*[!A-Za-z0-9._-]*) die 65 "线程名只能用字母、数字、点、下划线和连字符: ${thread}" ;; esac
  case "${kind}" in ""|*[!A-Z0-9_-]*) die 65 "KIND 只能用大写字母、数字、下划线和连字符: ${kind}" ;; esac
  [ -n "${to_spec}" ] || die 64 "需要 --to <pane 标签|block:id>"
  if ! timeout_s="$(to_seconds "${timeout_spec}")"; then die 65 "时长写法不对: ${timeout_spec}（示例 90s、30m、4h）"; fi
  if [ "${kind}" = "RESULT" ]; then with_result=0; fi
  rex_ready
  resolve_target "${to_spec}" "${win}"
  if [ -z "${msgdir}" ]; then
    if root="$(git rev-parse --show-toplevel 2>/dev/null)" && [ -n "${root}" ]; then
      msgdir="${root}/.tmp/rex-message"
    else
      msgdir="${PWD}/.tmp/rex-message"
    fi
  fi
  msgdir="$(abspath "${msgdir}")"
  mkdir -p "${msgdir}"
  msgdir="$(cd "${msgdir}" && pwd -P)"
  from_label="$(block_label "${SELF_BLOCK}")"

  n=2
  base="$(date +%Y%m%dT%H%M)-${thread}-${kind}"
  path="${msgdir}/${base}.md"
  while [ -e "${path}" ]; do path="${msgdir}/${base}-${n}.md"; n=$(( n + 1 )); done
  if [ "${with_result}" = "1" ]; then
    n=2
    result_path="${msgdir}/$(date +%Y%m%dT%H%M)-${thread}-RESULT.md"
    while [ -e "${result_path}" ]; do result_path="${msgdir}/$(date +%Y%m%dT%H%M)-${thread}-RESULT-${n}.md"; n=$(( n + 1 )); done
  fi

  if [ "${kind}" = "RESULT" ]; then
    request_title="结果"
    if [ -n "${reply_to}" ]; then
      reply_to="$(abspath "${reply_to}")"
      [ -f "${reply_to}" ] || die 65 "reply-to 指向的请求文件不存在: ${reply_to}"
      request_title="$(head -n 1 "${reply_to}" | sed -E 's/^# [A-Z][A-Z0-9_-]* \[rex:[^]]+\] *//')"
    fi
    if [ -z "${title}" ]; then title="回复 ${request_title}"; fi
    sed -e "$(ph KIND "${kind}")" -e "$(ph THREAD "${thread}")" -e "$(ph TITLE "${title}")" \
        -e "$(ph TIME "$(date +%Y-%m-%dT%H:%M%z)")" -e "$(ph FROM_LABEL "${T_LABEL}")" \
        -e "$(ph TO_LABEL "${from_label}")" -e "$(ph SESSION "${T_SESSION}")" -e "$(ph WINDOW "${T_WINDOW}")" \
        -e "$(ph CALLBACK "${T_BLOCK}")" -e "$(ph TO_BLOCK "${SELF_BLOCK}")" -e "$(ph REQUEST "${reply_to}")" \
        "${TEMPLATE_DIR}/result.md" > "${path}"
    if [ -z "${reply_to}" ]; then sed -i '' '/^- 回复对象: ``$/d' "${path}"; fi
    echo "${SELF_NAME}: 已生成回复: ${path}"
    echo "${SELF_NAME}: 填好正文并把末行改成实际的 STATUS 后发送: ${SCRIPT} send ${path}"
    return 0
  fi

  if [ -z "${title}" ]; then title="<标题>"; fi
  if [ "${with_result}" = "1" ]; then
    sed -e "$(ph KIND "${kind}")" -e "$(ph THREAD "${thread}")" -e "$(ph TITLE "${title}")" \
        -e "$(ph TIME "$(date +%Y-%m-%dT%H:%M%z)")" -e "$(ph FROM_LABEL "${from_label}")" \
        -e "$(ph TO_LABEL "${T_LABEL}")" -e "$(ph SESSION "${T_SESSION}")" -e "$(ph WINDOW "${T_WINDOW}")" \
        -e "$(ph CALLBACK "${SELF_BLOCK}")" -e "$(ph TO_BLOCK "${T_BLOCK}")" -e "$(ph RESULT "${result_path}")" \
        -e "$(ph TIMEOUT "${timeout_s}")" -e "$(ph SCRIPT "${SCRIPT}")" \
        "${TEMPLATE_DIR}/request.md" > "${path}"
    out="${result_path}"
    sed -e "$(ph KIND RESULT)" -e "$(ph THREAD "${thread}")" -e "$(ph TITLE "${title}")" \
        -e "$(ph TIME "$(date +%Y-%m-%dT%H:%M%z)")" -e "$(ph FROM_LABEL "${T_LABEL}")" \
        -e "$(ph TO_LABEL "${from_label}")" -e "$(ph SESSION "${T_SESSION}")" -e "$(ph WINDOW "${T_WINDOW}")" \
        -e "$(ph CALLBACK "${T_BLOCK}")" -e "$(ph TO_BLOCK "${SELF_BLOCK}")" -e "$(ph REQUEST "${path}")" \
        "${TEMPLATE_DIR}/result.md" > "${out}"
    echo "${SELF_NAME}: 已生成请求: ${path}"
    echo "${SELF_NAME}: 已生成回复模板: ${result_path}"
  else
    sed -e "$(ph KIND "${kind}")" -e "$(ph THREAD "${thread}")" -e "$(ph TITLE "${title}")" \
        -e "$(ph TIME "$(date +%Y-%m-%dT%H:%M%z)")" -e "$(ph FROM_LABEL "${from_label}")" \
        -e "$(ph TO_LABEL "${T_LABEL}")" -e "$(ph SESSION "${T_SESSION}")" -e "$(ph WINDOW "${T_WINDOW}")" \
        -e "$(ph CALLBACK "${SELF_BLOCK}")" -e "$(ph TO_BLOCK "${T_BLOCK}")" \
        "${TEMPLATE_DIR}/notice.md" > "${path}"
    echo "${SELF_NAME}: 已生成通知（不需要回报）: ${path}"
  fi
  echo "${SELF_NAME}: 填好正文后发送: ${SCRIPT} send ${path}"
}

cmd_send() {
  local file status msgdir
  [ -f "$1" ] || die 65 "消息文件不存在: $1"
  file="$(abspath "$1")"
  header_parse "${file}"
  if grep -q '^<正文' "${file}"; then
    die 65 "正文还没有填写，未发送: ${file}"
  fi
  rex_ready
  if [ "${H_CALLBACK}" != "${SELF_BLOCK}" ]; then
    die 65 "这份消息的发件人不是你（callback ${H_CALLBACK}，你是 ${SELF_BLOCK}），不能替别人发送"
  fi
  [ -n "${H_TO_BLOCK}" ] || die 65 "消息头缺少收件 block，无法送达: ${file}"
  msgdir="$(dirname "${file}")"
  lock_acquire "${H_TO_BLOCK}" 30
  if [ "${H_KIND}" = "RESULT" ]; then
    if ! result_ready "${file}"; then
      lock_release
      die 65 "回复文件的末行必须是 \`STATUS: <状态>\`，例如 STATUS: DONE 或 STATUS: BLOCKED: ${file}"
    fi
    status="$(last_status "${file}")"
    prepare_target "${H_TO_BLOCK}" "${H_SESSION}"
    if deliver_line "${H_TO_BLOCK}" "${H_SESSION}" "[rex:${H_THREAD}] STATUS: ${status} file: ${file}" "${T_HARNESS}"; then
      lock_release
    else
      lock_release
      die 70 "通知已输入 ${H_TO_BLOCK}，但对方界面没有确认消费。请抓屏确认，不要整条重发"
    fi
    ack_wait "${msgdir}" "${file}"
    echo "${SELF_NAME}: 已回报 pane \`${H_TO_BLOCK}\`（STATUS: ${status}）"
    return 0
  fi
  prepare_target "${H_TO_BLOCK}" "${H_SESSION}"
  if deliver_paste "${H_TO_BLOCK}" "${H_SESSION}" "${file}" "${T_HARNESS}"; then
    lock_release
  else
    lock_release
    die 70 "消息已贴入 ${H_TO_BLOCK}，但对方界面没有确认消费。请抓屏确认，不要整条重发"
  fi
  echo "${SELF_NAME}: 已送达 pane \`${H_TO_BLOCK}\`，已确认消费"
  if [ -n "${H_RESULT}" ]; then
    if [ -n "${H_TIMEOUT}" ] && enqueue_wait "${msgdir}" "${H_THREAD}" "${H_RESULT}" "${file}" "${H_TIMEOUT}"; then
      ensure_inbox "${msgdir}" "${INBOX_IDLE}"
      echo "${SELF_NAME}: 已登记等待 ${H_RESULT}（超时 $(fmt_duration "${H_TIMEOUT}")），inbox: ${INBOX_BLOCK}"
    fi
  fi
}

cmd_say() {
  local to_spec="" thread="" win="" text=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --to) [ $# -ge 2 ] || die 64 "--to 需要一个值"; to_spec="$2"; shift 2 ;;
      --thread) [ $# -ge 2 ] || die 64 "--thread 需要一个值"; thread="$2"; shift 2 ;;
      --window) [ $# -ge 2 ] || die 64 "--window 需要一个值"; win="$2"; shift 2 ;;
      --) shift; break ;;
      -*) die 64 "未知参数: $1" ;;
      *) break ;;
    esac
  done
  [ $# -ge 1 ] || die 64 "需要一段单行文本"
  text="$1"
  [ -n "${to_spec}" ] || die 64 "需要 --to <pane 标签|block:id>"
  [ -n "${thread}" ] || die 64 "需要 --thread <thread>"
  case "${thread}" in *[!A-Za-z0-9._-]*) die 65 "线程名只能用字母、数字、点、下划线和连字符" ;; esac
  case "${text}" in *"
"*) die 65 "say 只接受单行文本；多行内容请用 new 生成文件" ;; esac
  rex_ready
  resolve_target "${to_spec}" "${win}"
  lock_acquire "${T_BLOCK}" 30
  prepare_target "${T_BLOCK}" "${T_SESSION}"
  if deliver_line "${T_BLOCK}" "${T_SESSION}" "[rex:${thread}] ${text}" "${T_HARNESS}"; then
    lock_release
  else
    lock_release
    die 70 "文字已输入 ${T_BLOCK}，但对方界面没有确认消费。请抓屏确认，不要整条重发"
  fi
  echo "${SELF_NAME}: 已送达 pane \`${T_BLOCK}\`"
}

cmd_clear() {
  local to_spec="" win=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --to) [ $# -ge 2 ] || die 64 "--to 需要一个值"; to_spec="$2"; shift 2 ;;
      --window) [ $# -ge 2 ] || die 64 "--window 需要一个值"; win="$2"; shift 2 ;;
      *) die 64 "未知参数: $1" ;;
    esac
  done
  [ -n "${to_spec}" ] || die 64 "需要 --to <pane 标签|block:id>"
  rex_ready
  resolve_target "${to_spec}" "${win}"
  lock_acquire "${T_BLOCK}" 30
  prepare_target "${T_BLOCK}" "${T_SESSION}"
  if deliver_line "${T_BLOCK}" "${T_SESSION}" "/clear" "${T_HARNESS}"; then
    lock_release
  else
    lock_release
    die 70 "/clear 已输入 ${T_BLOCK}，但对方界面没有确认消费。请抓屏确认"
  fi
  echo "${SELF_NAME}: 已向 pane \`${T_BLOCK}\` 发送 /clear"
}

INBOX_IDLE_SPEC="${REX_MSG_INBOX_IDLE:-${DEFAULT_INBOX_IDLE}}"
if ! INBOX_IDLE="$(to_seconds "${INBOX_IDLE_SPEC}")"; then
  die 65 "REX_MSG_INBOX_IDLE 时长写法不对: ${INBOX_IDLE_SPEC}（示例 2h、30m、300 或 0）"
fi
INBOX_DIR=""; INBOX_SESSION=""; INBOX_BLOCK=""
T_BLOCK=""; T_LABEL=""; T_WINDOW=""; T_SESSION=""; T_HARNESS=""
BLOCK_REASON=""; PROMPT_REASON=""; FMT_OUT=""
W_THREAD=""; W_RESULT=""; W_REQUEST=""; W_LEAD=""; W_SESSION=""
W_CREATED="0"; W_DEADLINE="0"; W_READY_SINCE=""; W_BLOCKED_SINCE=""

[ $# -ge 1 ] || { usage; exit 64; }
cmd="$1"
shift
case "${cmd}" in
  who) cmd_who ;;
  new) [ $# -ge 3 ] || { usage; exit 64; }; cmd_new "$@" ;;
  send) [ $# -eq 1 ] || { usage; exit 64; }; cmd_send "$1" ;;
  say) cmd_say "$@" ;;
  clear) cmd_clear "$@" ;;
  inbox) [ $# -ge 1 ] || { usage; exit 64; }; cmd_inbox "$@" ;;
  help|-h|--help) usage ;;
  *) usage; exit 64 ;;
esac
