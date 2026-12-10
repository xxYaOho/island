# To Agent

当前是 yatu 的私人岛屿 (repo home), 一边建造一边观察 nobody island 需要什么最小核心.

## First Time

- 改代码、做设计或排查非显而易见问题前，先查 `docs/simple-wiki/code/INDEX.md`（若存在）与 `docs/simple-wiki/wiki/INDEX.md`，再按需读源码或明细页。
- 创建 / 修订 agent role → 读 `skills/yes-crew/references/role-schema.md`
- 动某个 skill → 先读该目录 `AGENTS.md`，再读 `SKILL.md`
- 项目侧选用角色 → 近处说明优先；**不改** role spec 正文

## Who am i

- Yatu 的私人岛屿

## Crew 机组人员

角色设计与班组协作统一收拢至 `skills/yes-crew/`（已合并原 `recruit` 与 `yes-subagents`）。

- 唯一 Role Schema：`skills/yes-crew/references/role-schema.md`（顶层 `model: inherit`，用 `metadata.model` / `metadata.effort` / `metadata.capabilities` 跨宿主表达能力强度与最小权限）
- 角色说明书不随单次项目改版；项目差异进派遣简报
- 强模型上默认主代理连贯执行与直接验证；仅在并行、上下文隔离、独立视角或专门能力收益明确时分派


## Simple Wiki

本项目在 `docs/simple-wiki/` 维护可复用知识与代码地图（一次性日志、临时输出与未验证猜测不入库）：

- 收录长期可复用决策/调研/踩坑、大范围查阅或健康维护时，调用 `/yes-wiki`；`raw/` 正文不可修改。
- 查阅中发现矛盾或过时内容，先向 Human 确认，再写入 `docs/simple-wiki/LINT.md`（`## ESCALATE` 区块仅人工裁决后清理）。

## 版本与 CHANGELOG

- 本仓采用宽松版本模式：`patch` 标记一次发布，可含多项功能或改进；`minor` 标记值得写进标题的一批变化；`major` 升级须由 Human 确认。版本号只标记发布节奏，不承诺兼容性。
- 未发布变化记入根目录 `CHANGELOG.md` 顶部的 `## Unreleased`；发版时原地改名为 `## v<major.minor.patch> (YYYY-MM-DD)`。
- 正文按需使用 `### 新增功能`、`### 体验优化`、`### 问题修复`、`### 其它` 与 `### 升级步骤`，省略空分组。每条只写一个可观测变化，单条正文不超过 50 字，使用 1–2 个短句，以明确动词开头；禁用括号插叙与多层分号，不写内部重构、实现机制、完整参数或快捷键枚举、文件名与 commit hash，细节留给命令手册。命令与路径用反引号，不使用 Emoji。

