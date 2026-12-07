# 可选自动化 Hook 指南（60% 提醒 + Compact 后精华回挂）

`yes-handoff` 核心能力零 hook 依赖；本文件为可选增强，供在支持的宿主 CLI 中手动挂载 `scripts/handoff-hook.sh`（**本技能绝不自动改写你的全局配置**）。

## 脚本接口

`scripts/handoff-hook.sh` 提供两个子命令（零外部依赖，仅需系统自带 `sh` 与 `node`）：

1. **`check-context [--threshold 60] [--cooldown-min 15] [--context-window 200000]`**
   - 从 `stdin` 读取宿主 hook JSON（兼容 `token_count`、`usage.total_tokens`，无数值时自动按 `transcript_path` 字节数估算）。
   - 当估算使用率 ≥ `threshold` 且冷却期内未提醒、且近期未刚写过 `FRESH` `open` 交接单时，输出 `hookSpecificOutput.additionalContext`，提醒 Agent 在不打断推进的前提下（优先继承父历史的后台 fork 子代理，不支持则主会话步骤收尾静默）写入一份 `open` 交接单；否则静默退出 0。
2. **`post-compact [--event SessionStart|PostCompact]`**
   - 自动检索**当前分支**最新一条 `status: open` 交接单；若不存在（如任务已 `consumed`），**静默零输出**退出 0。
   - 若存在，输出 `hookSpecificOutput.additionalContext`（~15–25 行上限约 1500 字符）：包含路径、`FRESH/STALE`、BLUF 三行、`否决了什么`、`必须由用户决定`，并指示 Agent 按需读取全文路径获取完整引用与复验命令。

---

## 1. Claude Code（`.claude/settings.json` 或 `~/.claude/settings.json`）

将 `<SKILL_DIR>` 替换为 `yes-handoff` 的绝对路径（例如 `~/.agents/skills/yes-handoff`）：

```json
{
  "hooks": {
    "Stop": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "<SKILL_DIR>/scripts/handoff-hook.sh check-context --threshold 60 --event Stop",
            "timeout": 5
          }
        ]
      }
    ],
    "SessionStart": [
      {
        "matcher": "compact",
        "hooks": [
          {
            "type": "command",
            "command": "<SKILL_DIR>/scripts/handoff-hook.sh post-compact --event SessionStart",
            "timeout": 5
          }
        ]
      }
    ]
  }
}
```

> 提示：Claude Code 支持带父会话历史的后台 Forked Subagent，可在收到 60% 提醒后后台静默写交接单且复用 prompt cache；请勿把 `SKILL.md` 设为 `context: fork`（那会开空白上下文）。

---

## 2. Codex CLI（`.codex/hooks.json` 或 `$CODEX_HOME/hooks.json`）

Codex CLI 原生支持同构 `hooks.json` 与 `hookSpecificOutput.additionalContext`（新增项目 hook 需在 CLI 中经 `/hooks` 信任）：

```json
{
  "hooks": {
    "Stop": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "<SKILL_DIR>/scripts/handoff-hook.sh check-context --threshold 60 --event Stop",
            "timeout": 5
          }
        ]
      }
    ],
    "SessionStart": [
      {
        "matcher": "compact",
        "hooks": [
          {
            "type": "command",
            "command": "<SKILL_DIR>/scripts/handoff-hook.sh post-compact --event SessionStart",
            "timeout": 5
          }
        ]
      }
    ]
  }
}
```

> 如使用 Codex 的 `PostCompact` 事件，可将 `--event SessionStart` 改为 `--event PostCompact` 挂在 `PostCompact` 节点下。

---

## 3. 其他宿主参考（Kimi Code / Antigravity / DeepSeek Harness）

- **Kimi Code**：`~/.kimi-code/config.toml` 支持 `PreCompact` 等事件并经 `stdin` 传 `token_count`，但对 `additionalContext` 文本注入支持因版本而异；可参考上述 `check-context` / `post-compact` 接口做日志触发，日常建议在底栏看到 `context: 60%` 时直接 `/yes-handoff` 换班。
- **Antigravity / DeepSeek Harness**：当前不走 `.claude/settings.json` / `.codex/hooks.json`；直接使用 `/yes-handoff`（空参分流）与 `/yes-handoff "<重点>"` 即可完整享受防过时接力能力（Antigravity 在 `/swarm` 下支持 `fork: "coordinator"`，常规会话由主会话静默写入）。
