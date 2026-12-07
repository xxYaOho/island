# 可选自动化 Hook 指南（SessionStart Wiki 雷达）

`yes-wiki` 核心能力零 hook 依赖；本文件为可选增强，供在支持的宿主 CLI 中手动挂载 `scripts/wiki-hook.sh`（**本技能绝不自动改写你的全局配置**）。

## 为什么提供此 Hook

即使项目 `AGENTS.md` 写了「先查索引」，长会话启动或 compact 后 Agent 仍常忽略静态规则。挂载此 hook 后，宿主在会话开始与上下文压缩恢复时自动注入一份 **≤ 1.5 KB（约 350 tokens）的只读 Wiki 雷达**：

- 仅当当前工作区存在 `docs/simple-wiki/` 且至少包含 `wiki/INDEX.md` 或 `code/INDEX.md` 时输出；**无 wiki 的项目静默退出 0，零噪音**。
- 雷达包含：知识库主题与页面标题清单、Code Wiki 模块分组清单及漂移状态提示（`clean` / `stale: N commits` / `dirty`）。
- 零外部依赖：仅使用系统自带 `bash`、`git` 与 `python3`（若缺 `python3` 自动回退纯 `awk` JSON 转义，不依赖 `node`）。

---

## 1. Claude Code（`.claude/settings.json` 或 `~/.claude/settings.json`）

将 `<SKILL_DIR>` 替换为 `yes-wiki` 的绝对路径（如 `~/.agents/skills/yes-wiki`）：

```json
{
  "hooks": {
    "SessionStart": [
      {
        "matcher": "startup|compact",
        "hooks": [
          {
            "type": "command",
            "command": "bash <SKILL_DIR>/scripts/wiki-hook.sh radar --event SessionStart",
            "timeout": 5
          }
        ]
      }
    ]
  }
}
```

---

## 2. Codex CLI（`.codex/hooks.json` 或 `$CODEX_HOME/hooks.json`）

Codex CLI 原生支持同构 `hooks.json` 与 `hookSpecificOutput.additionalContext`（新增项目 hook 需经 `/hooks` 信任）：

```json
{
  "hooks": {
    "SessionStart": [
      {
        "matcher": "startup|compact",
        "hooks": [
          {
            "type": "command",
            "command": "bash <SKILL_DIR>/scripts/wiki-hook.sh radar --event SessionStart",
            "timeout": 5
          }
        ]
      }
    ]
  }
}
```

---

## 3. 其他宿主参考（Kimi Code / Antigravity / DeepSeek Harness）

- 暂不消费 `.claude/settings.json` / `.codex/hooks.json` 的宿主，依靠项目根 `AGENTS.md` 的 4 行 `## Simple Wiki` 行动触发规则即可生效；也可在日常任务启动前手动执行 `bash <SKILL_DIR>/scripts/code-check.sh` 快速摸底漂移。
