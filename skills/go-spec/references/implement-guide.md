# Implement 层指南（L3 实施计划与 Wave DAG）

仅在 Draft 评审通过（或用户明确要求纯决策直接升实施）后阅读本文件。Implement 回答 **Execution & Parallelism**：为 fresh-agent 执行者提供自足的验收合同、边界与机械校验过的串行/并行 Wave 编排。

## 1. 操作顺序

1. 保持已通过评审的 Round-Table 与 Draft 文本冻结，不改写冻结内容。
2. 运行 `scripts/promote.sh <plan.md> implement`（追加 `## Implement Plan` 与 `## Milestone-1` 样板，frontmatter `state` → `已对齐`）。
3. 探查仓库测试运行器、构建与既有静态门禁（lint / typecheck / 规则脚本，标注 `repo 事实`），按下方 DAG 与自足契约编写实施总览与全部 Milestone。
4. 运行 `scripts/split.sh <plan.md>` 物化切片并执行 `scripts/plan-graph.mjs` 机械校验；若有报错，修主文档再重跑直至退出码为 `0`。

## 2. Wave / DAG 编排原则（并行发现 + 串行克制）

**自足 = 判据完整 + 边界明确 + 上下文指引，不是实现预写。**遵循 DRY、YAGNI、TDD 与原子提交。

1. **不要默认全串行**：模型惯性常把独立模块线性串联。划分 Milestone 时，问自己两个问题：
   - 哪部分是后续模块的**共享契约**（类型、API 协议、默认 mock、核心 schema）？将其独立放到 **Wave 1** 冻结。
   - 共享契约冻结后，哪些模块**互不依赖且写入文件完全不相交**（典型如：后端 API 实现轨 ∥ 前端视觉面板轨，或两个独立子模块）？将它们设为同一前置依赖，让它们自然落入**同一并行 Wave**，最后再设汇合 Milestone 完成联调与全量回归。
2. **严格串行克制（防假并行）**：若后一模块在编译或外部行为上直接消费前一模块的新签名/返回值，或两个步骤必须修改同一批文件（例如 `schema → loader → cli` 的单向迁移链），**必须如实串行**，绝不为凑并行而硬拆依赖链。
3. **机械算波，不靠口头约定**：你只需在每个 Milestone 如实写清 `依赖` 与 `可动文件范围`；具体 Wave 分层（`wave = max(deps) + 1`）、循环检测与同 Wave 文件冲突拦截，全部由 `scripts/plan-graph.mjs`（随 `split.sh` 自动执行）机械判定并输出 `waves.json`。

## 3. 文档结构与机械字段契约

### `## Implement Plan`（实施总览）

简述推进拓扑（如 `Wave 1 (M1) → Wave 2 (M2 ∥ M3) → Wave 3 (M4)` 或全串行 `M1 → M2 → M3`）、验证主题地图、工作区验证与机械门禁约定（测试、类型检查、lint 与拟新增的静态规则命令）及提交纪律。若计划引入新的硬性反模式约束，将其作为前置或同步的机械规则任务纳入 Milestone，不留作 Task 文字提醒。文件结构已住 Draft，此处只引用不复制。

### `## Milestone-<n>`（验证主题与并行边界）

节名必须裸编号 `## Milestone-<n>`（连续递增，不带名称后缀），正文首行为名称。**以下字段必须全部写在 `### Task-1` 之前**（供 `plan-graph.mjs` 解析）：

```markdown
## Milestone-2

后端偏好 API 与持久化校验

- 验证主题：后端可独立读取/更新通知偏好并拒绝非法字段，不依赖前端组件。
- 核验基线：运行 `node --test apps/api/preferences.test.ts`；退出码 0 且 `# fail 0`。
- 依赖：Milestone-1
- 可动文件范围：`apps/api/preferences.ts`, `apps/api/preferences.test.ts`
- 来源：Solution、Decisions 2
```

**字段铁律**：
- **`依赖`**：只列直接前置 Milestone 编号，无前置写 `无`，多前置用逗号分隔（如 `Milestone-2, Milestone-3`）。**禁止**在依赖行写「不依赖 Milestone-3」类否定说明（说明可放实施总览或闸门注记）。
- **`可动文件范围`**：列出本 Milestone 独占修改/新增的文件路径（或目录前缀 `apps/api/`）。**同一 Wave 内任意两个 Milestone 的路径集合必须完全不相交**；若存在交集，`split.sh` 会直接报错拦截——应把共享部分前移到前置 Wave，或加依赖边改为串行。
- **`核验基线`**：给出可复现的验证命令与通过口径；除功能测试外，同步纳入相关的类型检查、lint 或静态规则门禁命令。
- **闸门注记**：每个 Milestone 末使用通用 Wave 闸门语（`Milestone-<n> 闸门：按上方验证主题与基线核验；同 Wave 内全部 Milestone 通过后解锁下游依赖节点。`），**禁止**写死 `未通过不进入 Milestone-2` 这种阻断并行的线性句式。

### `### Task-<n>`（Milestone 内原子单元）

编号局部于所属 Milestone（`### Task-1`、`### Task-2`……）。名称行标注来源（Story 编号 / Problem 锚点 / `prefactor 理由`）：

- **验收标准**：外部可观察行为、签名契约与边界（不贴完整实现代码）。
- **可动文件范围**：须为所属 Milestone `可动文件范围` 的子集。
- **依赖**：本 Milestone 内任务先后或所消费的前置契约。
- **固有风险**：易错点与约束防线。
- `- [ ]` 步进：TDD 红 → 绿 → 基线核验 → 原子提交。

执行层不得出现决策层无源的内容；决策层不反向引用执行层（单向引用）。

## 4. 自检与切片物化

1. 运行 `scripts/split.sh <plan.md>`，确认退出码 `0` 且输出目录生成：
   - `Decision.md`、`Draft.md`（若有）、`Implement.md`、`Milestone-<n>.md`
   - `waves.json`（含 `waves`、`mode: serial|parallel|mixed`、`conflicts: []`、`errors: []`）
2. 核对：`waves.json` 的并行/串行结构与真实依赖一致？每个 Milestone 均有可复现核验基线与明确来源？无 TBD/TODO 或实现代码预支？
3. 交付时报告主文档路径、Wave 编排概要与切片目录（需要分派时只传节点切片路径与 `waves.json`，不传整目录）。
