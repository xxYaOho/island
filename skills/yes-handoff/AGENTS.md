# yes-handoff

共同约束见 [../AGENTS.md](../AGENTS.md)。本文件只记本技能局部信息。

- 职责：一次性、防过时的跨会话交接棒（Baton Model），与项目看板彻底解耦。
- 入口：同目录 `SKILL.md`（按需加载 `references/resume-guide.md` 与 `references/hooks.md`）。
- 核心脚本：`scripts/handoff-add.sh`、`scripts/handoff-list.sh`、`scripts/handoff-close.sh`、`scripts/handoff-hook.sh`（共享 `scripts/handoff-lib.sh`）。
- 迁入来源：https://github.com/xxYaOho/skill-handoff @ 014a5d6（v1.0.0 重构）
