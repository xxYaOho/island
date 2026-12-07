# yes-crew

共同约束见 [../AGENTS.md](../AGENTS.md)。本文件只记本技能局部约定。

- 职责：强模型上的薄型班组治理与角色协作（替代原 `yes-subagents` + `recruit`）。
- 唯一角色规范真源：`references/role-schema.md`；修改角色输出字段、`STATUS` 或 `PRECONDITION` 时须同步检查 `SKILL.md` 与 `workflow/`。
- Single Home 纪律：飞轮状态机、分诊与 MAJOR 台账只写在 `SKILL.md`；`workflow/` 只写场景增量；`subagents/` 只写角色自身合同（禁止写 Orchestrator 调度逻辑与通用 Bash/Git 常识）。
- 评测套件：仓库根 `evals/yes-crew/`（配合 `go-eval` 验证）；修改本技能前先跑 `node skills/go-eval/scripts/lint-skill.mjs skills/yes-crew`。
