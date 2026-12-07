# go-spec

共同约束见 [../AGENTS.md](../AGENTS.md)。本文件只记本技能局部信息。

- 职责：把讨论与快速决策沉淀为可逐步长厚（Round-Table → Draft → Implement DAG）、可机械校验 Wave 并行编排与文件冲突、可切片分派的计划文档。
- 入口：同目录 `SKILL.md`（按需加载 `references/draft-guide.md` 与 `references/implement-guide.md`）
- 机械校验：`scripts/plan-graph.mjs`（由 `scripts/split.sh` 在含 Milestone 时自动调用，生成 `waves.json`）
- 迁入来源：https://github.com/xxYaOho/skiil-go-spec @ 05f560f（v1.0.0 重构）
