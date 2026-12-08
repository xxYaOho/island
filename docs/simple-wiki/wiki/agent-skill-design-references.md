---
title: 外部作者与工程范式参考（Agent Skill 与多仓工作流）
type: concept
created: 2026-12-08
updated: 2026-12-08
sources: [raw/2026-12-08-agent-skill-design-references.md]
topic: Island 方向
tags: [matt-pocock, lauren-tan, aoci, pi-agent, skill-design, home-repo]
status: current
context: 2
---

# 外部作者与工程范式参考（Agent Skill 与多仓工作流）

来源：[外部作者与工程范式参考（Agent Skill 与多仓工作流）](../raw/2026-12-08-agent-skill-design-references.md)。

本页沉淀 Island 在技能体系重塑与 Home Repo 架构设计中实际调研并吸收的外部作者与项目原则，作为后续设计、重构与剪枝的通用标尺。

## 一览速查

| 作者 / 项目 | 核心命题 | Island 已落地的代表应用 |
|---|---|---|
| **Matt Pocock**（`@mattpocockuk` / `aihero.dev`） | 上下文经济、对抗指令退化（Directive Degradation）、Home Repo 多仓协作 | `go-spec` Split Runs 按层披露防抢跑；全仓 Single Home 去重与 No-Op 剪枝；Island Home Repo 双仓架构与星图渐进披露 |
| **Lauren Tan**（`@poteto` / `pstack` / `noodle` / `brainmaxxing`） | 确定性验证消灭 AI Slop、Laziness Protocol、先信任再并行、Skill 与模型解耦 | `yes-crew` 强模型主代理默认直通 + 跨宿主 Role Schema；`yes-designer` copy commit 与 S1–S6 门禁；`go-eval` 静态 Lint 与消融剪枝 |
| **AOCI**（`aoci-spec/aoci-code`） | 基于 Git 快照的机械代码地图漂移检查 | `yes-wiki/scripts/code-check.sh`（吸收机械漂移检查，保留可读语义模块 Markdown `F/R/A/S` 而非 `aoci.txt`） |
| **`pi-agent` / DeepSeek Harness** | 极薄自举内核（Starter Hut），给最小原语不替用户盖豪宅 | `island-nobody` 最小生存工具箱与“魔法书”边界定位（仅作理念定位参照） |

## 关键设计原则（可直接复用）

### 1. Matt Pocock：控制上下文预算与执行方差

- **对抗 Directive Degradation**：规则过多时模型注意力稀释，硬约束退化为概率执行；默认动作应是**删减**而非继续补丁解释。
- **No-Op Test 与清理 Sediment**：凡前沿模型不写也能稳定做到的通用常识一律删除；禁止把单次项目的踩坑判例直接堆进通用 skill。
- **Single Home + Progressive Disclosure + Split Runs**：每条规则只在一处定义，消除跨文件回声；多阶段工作流按阶段拆开加载，避免前序阶段看到后置模板而提前抢跑。
- **Home Repo 模式**：把共享 skills、通用文档与指向各业务仓的 `AGENTS.md` 星图集中在单一非部署大本营仓，在保持业务仓物理隔离的前提下获得跨仓全局观。

### 2. Lauren Tan：用确定性环境兜底，克制编排

- **脚本与门禁 > 提示词说教**：凡能用机械检查拦截的约束（文件范围、DAG 冲突、Git 漂移、结构门禁、token 预算），一律下沉到确定性脚本。
- **Laziness Protocol**：倾向最小改动与删除，不为“流程完整”发明新抽象或常驻角色。
- **Trust First, Then Parallel**：不为隔离而强行分派子代理；仅当并行、上下文隔离或独立对抗视角有明确净收益时启用（Deliberate Subagents）。
- **语义与路由解耦**：Skill 与角色声明抽象能力档位与最小权限，不硬编码单一厂商模型名或宿主专用工具名。

### 3. 演进闭环与取舍纪律

- **持续剪枝**：参照 `/retro` 与 `brainmaxxing`（`reflect` / `meditate`），模型换代或实战迭代后主动做消融裁剪，防止 skill 重新长厚。
- **借鉴机制、不照搬形态**：如对 `aoci-code` 只吸收机械漂移校验、拒绝晦涩文本格式；对 Home Repo 结合本仓公私隔离与延迟晋升需求改造为 `.gitignore` 嵌套独立仓（见[《跨仓知识分层：三层重力井与延迟晋升》](cross-repo-knowledge-promotion.md)）。
