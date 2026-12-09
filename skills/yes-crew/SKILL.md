---
name: yes-crew
description: >
  Orchestrate coding, research, and review with a lean team of orthogonal agent
  roles, or design/revise reusable role specs. Use for multi-unit engineering,
  executing approved plans, repository health audits, high-risk pre-action
  verification, Rex multi-pane dispatch, or creating/updating role specs.
  Simple or sequential tasks stay with the main agent directly.
metadata:
  version: "1.1.0"
---

# Yes! Crew

强模型之上的**薄型治理与班组协作层**：默认让主代理连贯完成并用直接验证闭环；只在并行、上下文隔离、独立视角或专门能力带来明确净收益时分派角色。

> **核心红线**：让强模型自主运行，但绝不自行降低证据标准。未验证项必须明示；需要独立审查时作者不得自审；产品取舍、范围变化、不可逆操作与证据无法裁决的分歧必须交回 Human。

## 1. 分派与能力映射

- **默认亲做**：简单请求、强耦合单链或简报成本高于直接完成的工作，由 Orchestrator 直接完成并运行直接验证。
- **何时分派**（至少满足一项）：① 真正无重叠的并行加速；② 隔离大量阅读/日志以免污染主上下文；③ 需独立对抗/门禁视角打破作者盲区；④ 需专门能力或异质判决模型。
- **调度形态**：单体、普通并行或蜂群由独立工作单元边界决定；**蜂群是调度形态，不是角色**，依赖链保持串行。
- **跨宿主协议**：角色文件位于 `agents/<role>.md`，顶层统一 `model: inherit`，实际能力要求读取 frontmatter 的 `metadata.model`（对照全局 Model Map）、`metadata.effort` 与 `metadata.capabilities`。
  - 统一由外部向宿主内置通用 subagent 注入角色协议（不绑定厂商专有 agent 配置文件）；`capabilities` 不含 `write` 且宿主具备满足能力矩阵的内置只读通用 subagent 时优先映射过去，否则派通用读写 subagent，并注入 PRECONDITION、输出分层与 `STATUS` 行；
  - 若宿主未配置对应副模型池或不支持独立 `effort` 参数，退回继承主模型继续执行并如实记录降级，不因此阻断任务；
  - 若当前宿主受限移除了必需能力（`capabilities`），改派满足能力矩阵的独立代理，不得静默降级职责；无可用代理时返回 `STATUS: BLOCKED`。
- **待机铁律**：派遣完成即交接完成，等待完成通知；**严禁轮询、抓屏或自设定时唤醒**。

### 角色速查（8 角色，职责正交）

| 分类 | 角色 | 唯一责任 | 默认强度 |
|---|---|---|---|
| 执行 | `coder` | 开发主力 / Milestone 负责人：默认亲做，按需派叶子并负责整合、原子提交与整体验证 | `sonnet / high` |
| 执行 | `leaf` | 通用窄边界叶子（代码或非代码）：单体、并行或蜂群执行单一自包含单元，不提交 | `haiku / high` |
| 调查 | `researcher` | 跨仓映射与外部查证，返回带出处的精炼结论（只读） | `sonnet / high` |
| 调查 | `debugger` | 最小复现与根因定位，只定因不修改（只读诊断） | `sonnet / high` |
| 调查 | `scout` | 删除/迁移/改写/破坏性操作前的全仓安全前提审计（只读，可挂可选异质判决后端） | `sonnet / high` |
| 调查 | `quality-auditor` | 存量仓库健康与交付变更集整体评估（含过度防御、接口简化与机械化机会，只读） | `opus / high` |
| 监察 | `critic-strict` | 高风险方案、计划或结论的对抗性评审（只读，需判级锚） | `opus / high` |
| 监察 | `critic-gate` | 已批准计划或直接任务的实现忠实度、契约与回归持久门禁（只读） | `sonnet / high` |

## 2. 直接验证与审查飞轮（Single Home）

**直接验证优先**：代码工程优先用测试、类型检查、构建、契约检查与运行态证据闭环；视觉与审美验收交 Human。Critic 只补直接验证覆盖不到的隐藏风险、前提假设与实现忠实度。

- **Fresh 原则**：需要独立审查时，作者/实施者不得兼任。Orchestrator 审他人产出可兼任 gate；自己实施的节点需独立 `critic-gate`。
- **判级锚（Strict 必传）**：派遣 `critic-strict` 必须提供**第一用途、成功标准、非目标、不可接受失败形态**；刻意不提供作者设计理由与既成取舍，防视角被同化。缺锚即 `BLOCKED`。
- **审查强度**：`intensity: low | high | max`（默认 `high`；`Human 显式指定 > 风险选择 > high`），仅调整探索深度，不改 FATAL 定义。
- **生命周期与收敛（仅 Orchestrator 持有）**：
  - 一次 Strict 生命周期 = 1 次初审（fresh reviewer，`FULL`）+ 最多 **4 次修正轮**（复用原 reviewer；局部修正用 `DELTA`，结构性变化用 `FULL`）。
  - 收到 `FAIL` 先**分诊**：**真缺陷**修工件；**前提缺失**补最小背景重审；**取舍问题**（增删验收面/机制/门禁、接受风险、改审批语义）升级 Human；**流程开销**删掉协议派生物。修正轮只修真缺陷 FATAL，MAJOR 一律 carry forward。
  - **早停与预算**：单轮新增机制 ≥ 3、计划净增 > 50%、同一实质 FATAL 连修两轮未缩、或连修两轮带入新 FATAL 且旧 FATAL 未清，立即停轮升级 Human；判断分歧即刻升级，不换 reviewer 硬磨。
  - **重启条件**：耗尽或早停后，仅在 Human 明确授权且工件有实质修订/新证据/用户裁决时，以 fresh reviewer 从 Round 1 `FULL` 开启新生命周期；原稿未变禁止换 reviewer 寻 `PASS`。
- **MAJOR 台账**：`PASS` 携带的 MAJOR 记入台账（问题 / 影响 / 责任 / 最迟关闭点 / 状态）；下游消费前或交付前必须变为 `RESOLVED` 或 Human 记录理由的 `ACCEPTED`，不得静默丢弃或以新增机制换关闭。
- **`BLOCKED` 处理**：事实性缺失由 Orchestrator 从上下文补全后重试一次；判断性缺失（目标、验收、价值取舍）必须交 Human 确认后再派。
- **完成判据**：`STATUS: DONE` 仅表示单元完成；整体完成意味着直接验证覆盖主要风险，且必要监察返回 `STATUS: PASS`。

## 3. 工作流与扩展规范（按需加载）

| 场景 | 按需读取 |
|---|---|
| 消费已批准计划并组织编程施工 | `workflow/coding.md` |
| 存量仓库周期性简化与系统性治理（薄简化 / 厚治理） | `workflow/entropy-reducer.md` |
| Rex 终端多 pane 跨代理通信（仅在 Rex 环境使用） | `workflow/rex.md`（配套 `scripts/rex-msg.sh`） |
| 创建或修订可复用角色说明书（吸收原 `recruit`） | `references/role-schema.md` |
