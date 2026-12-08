---
date: 2026-12-08
state: 决策
dispatch: ~
---

# Island Home Repo 与双仓隔离架构决策

## Problem Statement

1. **单仓知识无法自然反哺全局**：各业务仓库积累的 `docs/simple-wiki/` 知识彼此孤立；若要求写入当下就判定“局部还是全局并实时上报”，在 t=0 缺乏跨仓关联依据，必然造成噪音或空心化（来源：对话）。
2. **Agent 缺乏跨仓全局观**：从单个业务仓启动 Agent 时，Agent 看不到其他关联仓库（例如改 Sketch 插件时无法主动发现配套 CLI 需同步调整或协调计划），只能靠 Human 逐步转述（来源：对话）。
3. **公私演化与反哺冲突**：Island 同时承担两个定位——持续演进的个人私有主岛（`island-yatu`，含本机路径、项目星图、私有知识与定制工具）与面向公开复用的最小自举底座（`island-nobody`，含通用基础工具与提纯后的规律“魔法书”）。需要一套能同时满足公私隔离、同沙盒协同、无痛升级与高频反哺的仓库结构（来源：对话、repo 事实 `AGENTS.md`）。

## Solution

参照 Matt Pocock 的 **Home Repo** 模式与 `pi-agent` 极简自举核思路，将 Island 收敛为**私有主岛内嵌公开底座**的双仓隔离形态：

- 日常以私有 Home Repo（`island-yatu/`）作为指挥塔，维护港口星图（含仓间关系边）、全局图书馆（`island-wiki`）与跨仓计划；具体业务施工与提交仍落在各自业务仓。
- 在 `island-yatu/` 内通过 **`.gitignore` 嵌套独立 Git 仓（方案 C）** 挂载公开底座 `island-nobody/`，两仓物理双 `.git` 隔离、处于同一 Agent workspace 沙盒内。
- 跨仓知识采用「三层重力井 + 延迟晋升」（详见 `docs/simple-wiki/wiki/cross-repo-knowledge-promotion.md`），同一演化律也适用于 `island-yatu` 向 `island-nobody` 的通用能力反哺。

## User Stories

1. **跨仓全局感知（岛主日常）**：作为岛主，当我在 `island-yatu` 发起“调整 Sketch 插件导出格式”任务时，Agent 读取港口星图的关系边与关联仓的 `code/INDEX.md`，主动指出配套 CLI 需同步修改并提议跨仓计划，而无需我逐一列举所有仓库。
2. **零焦虑沉淀与延迟晋升（岛主日常）**：作为岛主，我在单个业务仓开发时只需把踩坑与决策记进该仓 `docs/simple-wiki/`，无需当下判断是否升全局；定期在 `island-yatu` 扫描各仓 `INDEX.md` 时，跨仓复现的知识再被蒸馏晋升进 `island-wiki`。
3. **安全高频反哺（作者演化）**：作为作者，我在 `island-yatu` 做研究时，Agent 能在同一工作区内同时读取个人主岛与 `island-nobody/`；将通用工具或“魔法书”提纯写入 `island-nobody/` 后，在其子目录内直接 `commit & push` 到公开远程，不存在把私有提交误推公网的风险，也无需 `cherry-pick` 或二次提交子模块指针。
4. **零冲突登岛与升级（外部新用户）**：作为新用户，我可以 `git clone island-nobody` 直接体验最小工具箱；当需要建立自己的私有小岛时，初始化私有 `my-island/` 并内嵌 `island-nobody/`，后续拉取上游更新仅需在 `island-nobody/` 内 `git pull`，不与个人星图和私有知识冲突。

## Decisions

1. **双体双向循环定位**（来源：对话）
   - `island-yatu`（私有 Home Repo）：岛主日常大本营，存放个人星图、全局图书馆（`island-wiki`）、跨仓计划及强领域/个人偏好造物。
   - `island-nobody`（公开底座 / Starter Hut）：极薄自举内核，仅放通用基础生存工具、自验工具与提纯后的通用规律（“魔法书”），零个人路径与业务数据。
   - 演化方向：`业务仓群 →（时间与复现）→ island-yatu →（提纯去个人化）→ island-nobody →（登岛）→ 任意新岛`。

2. **仓库结构选定方案 C：`.gitignore` 嵌套独立 Git 仓**（来源：对话、我方裁量）
   - 在 `island-yatu/.gitignore` 中忽略 `island-nobody/`，配极简引导脚本（如 `setup.sh`）在新机器克隆 `island-yatu` 后自动拉取 `island-nobody/`。
   - `island-yatu/AGENTS.md` 显式声明 `island-nobody/` 为独立公开仓，改动公共能力时在其内部提交，严禁写入个人路径或私有业务信息。
   - 典型形态（概念骨架，非最终定稿）：
     ```text
     island-yatu/                # 私有远程
       AGENTS.md                 # 加载 ./island-nobody/AGENTS.md + 指向本岛星图与 wiki
       registry.yaml             # 港口星图（本机仓路径 + 仓间关系边）
       docs/simple-wiki/         # 全局图书馆（island-wiki）
       docs/plans/               # 跨仓计划
       skills/                   # 个人定制/实验性技能
       island-nobody/            # .gitignore 忽略的独立公开仓
         AGENTS.md / skills/ / grimoire/
     ```
   - **排除方案 A（Fork / 共享历史双 remote）**：GitHub 公开仓 Fork 无法设为 Private；共享历史模式下反哺上游必须切 `upstream` 分支逐条 `cherry-pick`，且一旦误推或未拆净私有改动即导致私有历史公网泄漏。
   - **排除方案 B（`git submodule`）**：默认 `detached HEAD` 易导致 Agent 提交落入游离态；每次反哺都需要“子仓提交推送 + 父仓更新指针”双次提交，高频双向迭代摩擦显著高于方案 C（且方案 C 与方案 B 目录同构，未来若需严格版本锁可随时可逆切换）。

3. **跨仓知识沉淀机制**（来源：对话、repo 事实 `docs/simple-wiki/wiki/cross-repo-knowledge-promotion.md`）
   - 采纳「L0 单仓现场层 / L1 跨仓只读目录视线层 / L2 `island-wiki` 延迟晋升层」，仅在跨仓复现（≥2 仓）、天生跨仓契约或通用方法论三类信号命中时晋升。

4. **指挥塔与施工现场分离**（来源：我方裁量、repo 事实 `skills/yes-crew/`）
   - Home Repo 负责跨仓读取、星图巡检、跨仓规划与知识蒸馏；真实业务代码改动、测试与 Git 提交仍切入对应业务仓（或经 `yes-crew` / Rex 分派到目标仓 pane）执行，避免 `git toplevel` 错位与跨仓沙盒摩擦。

## Constraints

- `island-nobody/` 内严禁出现个人昵称、本机绝对路径、私有仓库清单或单一项目未提纯的业务判例（来源：repo 事实 `AGENTS.md`、`skills/AGENTS.md`）。
- Home Repo 门廊与星图遵循渐进披露原则，避免把数十个仓库详情平铺塞满启动上下文（来源：全局原则、对话）。

## Out of Scope

- 本阶段不立即拆分现有 `skill_island-by-yatu` 仓库，也不创建私有 `island-yatu` 远程仓。
- 本阶段不编写 `registry.yaml` 巡检脚本、跨仓蒸馏脚本或新用户登岛引导脚手架。

## Further Notes

以下开放问题留待后续思考收敛，确认后再按需进入 Draft：

- **无人岛最小工具箱边界**：`yes-crew` / `go-spec` / `yes-wiki` / `yes-handoff` / `go-eval` / `island` 作为最小核是否完备？`yes-designer`、`go-trail` 是留在个人岛还是作为可选蓝图？是否需要补充“造新 skill 脚手架”或“星图巡检工具”？
- **“魔法书（`grimoire/`）”首批内容**：从现有 25 篇 wiki 中提纯哪几条跨模型、跨项目成立的高杠杆规律作为无人岛第一版魔法书？
- **登岛第一天体验**：外部用户 `clone island-nobody` 后的最小冷启动交互形态（纯文档说明 vs 一条 `init-my-island` 脚本 + 向导对话）。
- **首批试点仓清单**：`island-yatu` 第一批接入星图的 3–5 个真实关联业务仓及仓间耦合边（如 `app_sketch-plugins`、`skill_sketch-copilot`、`cli_teatin` 等）。
