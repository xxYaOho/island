---
name: go-spec
description: >
  把讨论沉淀为可逐步长厚的计划文档（Round-Table 讨论决策 → Draft 草案 → Implement 实施 DAG），并在需要分派时机械切片与校验 Wave 并行编排。
  Use when turning discussed requirements or rapid architectural decisions into a living plan that grows only as needed before implementation.
  If there is a conflict with "writing-plans", use "go-spec" first.
metadata:
  version: 1.1.0
---

# Go! SPEC

Work to SPEC 文档推进模式的起点。同一份计划随讨论**按需长厚**：厚度取决于「当前还缺什么」，绝不为流程完整而升层。

## 三层生长阶梯

```text
L1 Round-Table（讨论与决策）── state: 讨论 → 原地拍板改为 决策（极速开发可停在此层）
  ↓  〔显式升层许可 → promote.sh <plan.md> draft → 读 references/draft-guide.md〕
L2 Draft（草案设计）────────── state: 草案（结构、共享契约、文件归属、风险 → Human 评审）
  ↓  〔草案评审通过 → promote.sh <plan.md> implement → 读 references/implement-guide.md〕
L3 Implement（实施与 Wave）─── state: 已对齐（DAG Milestones → split.sh 物化切片与 waves.json）
```

## 快速命令

- 新建 L1：`scripts/create.sh <slug> [out-dir]`（默认 `<repo-root>/docs/island/plans/YYYY-MM-DD-<slug>.md`，亦支持 `GO_SPEC_PLAN_DIR`；模板真源 `scripts/SPEC_TEMPLATE.md`；已存在则拒绝覆盖）。
- 升层：`scripts/promote.sh <plan.md> draft|implement`（只追加、不覆盖；先 promote 再填内容）。
- 物化切片：`scripts/split.sh <plan.md>`（全量覆盖输出至 `<root>/.tmp/plans-<name>/`，含 Milestone 时自动跑 `scripts/plan-graph.mjs` 生成并校验 `waves.json`）。

## 升层纪律

1. **许可必须指向计划动作本身**（如「升到草案」「草案通过，写实施」「物化切片」）；参数拍板、形状选型或内容反馈不构成升层许可。无显式许可时停在当前层并询问。
2. **原地长厚不算升层**：在 Round-Table 内从 `讨论` 补全到 `决策`（记录拍板结论与排除方案）直接原地更新并改 `state: 决策`，不跑 `promote.sh`，不出现 Draft 或 Implement 节。
3. **未到的层整层不出现**：不预留空节、不写「略过」占位、不提前写实现代码。每次落盘或更新，用一句话宣告当前停在哪一层。
4. 上下文不足以继续当前层时，可借助 `grilling` 追问，或直接向用户澄清。

## L1 Round-Table：讨论与决策（默认起点）

新建即落本层，回答 **Why & What**。探查 repo 了解现状，尊重既有领域词与 ADR，**有则写、无则省略整节**，禁止无中生有：

- **薄记录（`state: 讨论`）**：
  - `## Problem Statement`：面临的问题。
  - `## Solution`：当前倾向方向（可极短）。
  - `## Further Notes`：现状事实、未决/关键参数；已有可执行小事项用 `- [ ]` 扁平挂出，不引入 Milestone。
- **决策沉淀（原地长厚，拍板后改 `state: 决策`）**：
  - `## User Stories`（**默认必写**）：从使用者（终端用户、CLI 用户或调用方）视角逐条列出核心使用路径与关键异常/边界体验，供 Human 快速评估场景理解与需求覆盖；**仅纯内部重构且无任何外部可感知行为变化时方可省略**。
  - `## Decisions`（或 `## Implementation Decisions`）：已拍板结论、**排除的替代方案及理由**、关键约束与交互原则；不写具体实现代码（极简类型/协议原型片段可内联并注明非实现代码）。
  - `## Constraints`：红线、兼容契约、既有约束；**凡可静态或机械判定的硬约束与反模式（lint、类型规则、静态校验），优先标明或纳入机械检查，不留作口头约定**。
  - `## Out of Scope`：明确排除项与暂缓条件。
  - `## Testing Decisions`（可选）：存在明确测试策略、夹具或环境边界时撰写，不硬编。

**通用约束**：
- **来源档位**：非纯对话事实须标注来源（`对话` / `repo 事实` / `我方裁量` / `全局约束`）。
- **不留空话**：禁止 TBD/TODO/「适当处理」；未决项显式写入 `Further Notes` 或风险栏。
- **停在本层交付**：保存文档并宣告停在 Round-Table（`讨论` 或 `决策`）；极速开发后仅留决策即可收工。若决策已稳且具长期复用价值，可询问是否交 `yes-wiki` 收录（默认否）。

## 升层入口（按需加载）

- 进入 **L2 Draft**：先读 [references/draft-guide.md](references/draft-guide.md)，再执行 `scripts/promote.sh <plan.md> draft` 并填写。
- 进入 **L3 Implement**：先读 [references/implement-guide.md](references/implement-guide.md)，再执行 `scripts/promote.sh <plan.md> implement`、补全 DAG Milestones，并执行 `scripts/split.sh <plan.md>` 通过机械校验。

## 冻结与边界

- **施工期冻结**：进入施工后，Round-Table 与通过评审的 Draft 冻结为基线；后续变更用追加注记记录，不覆写冻结文本。仍停在 Round-Table 时可自由更新。
- **单向切片分派**：`split.sh` 产物为派生物（真源唯一在主文档）；分派执行者时只传当前节点所需切片路径（及 `waves.json`），不传整目录。
- **零外部锁死**：本技能不绑定特定下游编排器；`grilling` 与 `yes-wiki` 均为可选增强。
