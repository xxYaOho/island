---
class: material
ingested: true
integrated: true
metadata:
  date: 2026-12-08
  source: Island 技能体系重塑与 Home Repo 架构调研汇总
---

# 外部作者与工程范式参考（Agent Skill 与多仓工作流）

本文汇总 Island 在 2026-12 技能体系重塑与 Home Repo 架构梳理中实际调研并采纳的外部作者与项目核心理念，供后续 Agent 做技能设计、减脂剪枝与工作流取舍时参考。

## 1. Matt Pocock（`@mattpocockuk` / `aihero.dev` / `mattpocock/skills`）

代表实践：`writing-for-agents`、`mattpocock/skills`（`/wayfinder`、`/handoff`、`/teach`、`/retro`）、Home Repo Pattern。

核心方法论：
- **上下文经济与反指令退化（Directive Degradation）**：单个 skill 规则过多（约超过 40–50 条独立祈使条款）时，模型注意力稀释，基础硬边界退化为概率执行。
- **默认动作是删除**：用 **No-Op Test** 删掉前沿模型默认已能做到的常识说教；定期清理“踩一次坑补一条判例”留下的历史**沉积物（Sediment）**。
- **单一归属（Single Home）与渐进披露（Progressive Disclosure）**：禁止同一规则跨文件/跨章节回声；多阶段流程采用 **Split Runs**（按阶段拆分文档，处于前序阶段时模型看不到后续层模板，从结构上根治抢跑）；标题与指针本身即断言。
- **两层调用预算**：区分 Context Load（Agent 窗口预算）与 Cognitive Load（人类心智预算）；低频或人类显式触发流程可设 `disable-model-invocation: true`，常驻描述前倾触发词、每分支一个触发信号。
- **Home Repo 模式**：用单一非部署大本营仓统一存放共享 skills、文档/ADR 与指向各业务仓的 `AGENTS.md` 星图指针（仓多时按类别渐进披露），从 Home Repo 启动 Agent 获得跨仓视角与 monorepo 级协同，同时保持业务仓物理分离。
- **反向剪枝闭环**：通过 `/retro` 在实战后审计并裁剪过时规则。

## 2. Lauren Tan（`@poteto` / `pstack` / `noodle` / `brainmaxxing` / `how`）

代表实践：*All Code Is Slop*、`pstack`、`noodle`、`brainmaxxing`、`how`。

核心方法论：
- **确定性环境优于提示词说教**：用脚本、静态检查、门禁与可复现验证环境消灭 AI Slop，把模型当自主协作者而非需逐步遥控的执行器。
- **Laziness Protocol**：最小改动、倾向删除、拒绝为了“流程完整”引入新抽象与重型机制。
- **Trust First, Then Parallel（Deliberate Subagents）**：先信任主代理连贯执行，不为隔离而强行派子代理；仅在并行、上下文隔离或独立对抗视角具备明确净收益时分派。
- **清晰分层与 Unslop**：区分 Principles（判断原则）、Playbooks（阶段安排）与 Skills（具体方法）；去除空泛修辞、套话与冗余注释。
- **Skill 语义与模型调度解耦**：类似 `noodle` 思路，Skill 只表达任务意图、能力档位与权限边界，具体模型路由交给运行环境与宿主，不写死厂商模型名或单一宿主工具名。
- **持续剪枝闭环**：类似 `brainmaxxing`（`reflect` / `meditate`），在长期协作中沉淀并定期修剪规则。

## 3. AOCI（`aoci-spec/aoci-code`）

调研场景：`yes-wiki` v1.0.0 Code Wiki 设计参照。

核心启发与取舍：
- **采纳**：机械漂移检查（`aoci check` 思路）——以 Git `revision` 与受覆盖路径为锚点，自动计算落后提交数、缺失路径、变动模块与未覆盖新文件，落地为 `skills/yes-wiki/scripts/code-check.sh`。
- **不采纳**：其 `aoci.txt` 逐文件紧凑标签格式可读性差；Island 保留语义模块级 Markdown `F/R/A/S` + `覆盖路径` + Tier 1/Tier 2 分级拆分。

## 4. `pi-agent`（Mario Zechner）与 DeepSeek Harness（定位参照）

参照定位：Island 公开底座（`island-nobody`）的极简自举核标尺。

核心启发（仅记录公开定位共识，不含源码级细节）：
- 拒绝预设臃肿大一统功能集；提供极薄、可组合、自带扩展与验证闭环的最小原语内核（Starter Hut），让 Agent 与用户在其上自然生长出契合自身场景的工具与工作流。
