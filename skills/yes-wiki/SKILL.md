---
name: yes-wiki
description: >
  在项目中收录可复用研究、决策、踩坑与验证凭证，查阅项目知识库（Simple Wiki / wiki），建立或更新代码地图（Code Wiki），或维护馆藏健康时使用。
  覆盖 INGEST、READ、CODE WIKI、MAINTAIN；不用于普通文档写作、一次性日志或与项目知识库无关的检索。
argument-hint: 收录、查阅、维护项目知识库或代码 Wiki
metadata:
  version: 1.0.0
---

# Yes! Wiki

管理项目内长期可复用的知识与代码地图，使知识可回溯至不可变的 `raw/` 正文、代码认知可回溯至真实源码与 Git 快照。

```text
docs/simple-wiki/
  raw/       原始材料；正文永不修改，仅维护 frontmatter
  wiki/      编译知识页与 INDEX.md
  code/      语义模块级代码地图与 INDEX.md（Git 仓库默认启用）
  LOG.md     馆藏操作时间线
  LINT.md    馆藏健康记录与 ESCALATE
  config.md  可选：仅在项目需要覆盖默认阈值或追加局部规范时创建
```

通用规范内置于本技能（[SCHEMA](reference/SCHEMA.md)、[code-SCHEMA](reference/code-SCHEMA.md)），**不向目标仓库拷贝** `SCHEMA.md`、`code/SCHEMA.md` 或 `LLM_WIKI.md`。

## 路由与诊断

先判断当前目标，再运行 `<SKILL_SCRIPTS_DIR>/doctor.sh`（按需加 `--detail ingest|maintain|all`）：

- `INGEST`：收录可复用研究、决策、踩坑或凭证，编译并完成共享接线。
- `READ`：从现有馆藏检索、比较、综合并带溯源回答。
- `CODE WIKI`：建立、定点更新或拆分代码地图（Git 仓库默认启用，也可单独运行 `<SKILL_SCRIPTS_DIR>/code-check.sh`）。
- `MAINTAIN`：处理 LINT、矛盾、过时、孤立页、断链、INDEX 漂移与 context 健康。

doctor 只报告机器可解析事实，不派遣、不迁移也不修改文件。使用其返回的 `WIKI_ROOT` 与 `SKILL_SCRIPTS_DIR`；其他告警不得劫持已选目标。外部只读项目仅允许 `READ` 或只读诊断，禁止初始化或写入。

`NEED_INIT=true` 且项目可写时，运行 `init.sh`（仅建最小骨架与合并 4 行 `AGENTS.md`）后复跑 doctor。若老项目存在缺失 `integrated:` 字段的 `raw/` 或需提取旧版 `SCHEMA.md` 本地补充，按需运行 `bash "$SKILL_SCRIPTS_DIR/migrate.sh" "$WIKI_ROOT"`；旧版遗留的 `SCHEMA.md` / `LLM_WIKI.md` 仅作只读信息上报，不阻塞任何写入。

## INGEST

只收录独立于本次对话仍有价值的稳定研究、架构决策、踩坑经验与溯源凭证；不收录一次性施工清单、临时输出或未验证猜测。源文档原有 frontmatter 收纳进 `metadata`，`raw/` 正文永不修改。

- `class: material` 编译进知识页；`class: evidence` 仅接入相关页 `sources`，无引用归宿时保持 `ingested: false` 并上报。
- 状态机：`false/false`（待编译）→ `true/false`（待接线）→ `true/true`（完成）；`false/true` 非法。

**执行分流（按工作量最小化开销）**：
- **轻量直通（1–2 份 raw 且触及 ≤ 2 个 wiki 页）**：主代理直接完成——保留原始 `raw/` 正文与 frontmatter → 编译/更新 `wiki/` 页并用 `calculation-token.sh` 实算 `context` → 翻转 `ingested: true` → 更新 `wiki/INDEX.md` 与 `LOG.md` → 用 `mark-integrated.sh` 提交 `integrated: true` → 复跑 `doctor.sh` 确认零未闭环项。
- **批量分派（≥ 3 份 raw 或存在多页重叠）**：按 [librarian](agents/librarian.md) 协议执行。多 librarian 先按粗主题并行 `PLAN`，协调互斥 `PAGE_PLAN` 白名单后再 `INGEST`（重叠计划合并串行）；librarian 只写白名单页、raw `ingested` 与必要 `ESCALATE`，不写 `INDEX.md` / `LOG.md`。全部完成后由主代理统一更新 `INDEX.md`、`LOG.md`，调用 `mark-integrated.sh` 并复跑 doctor。

## READ

先查 `wiki/INDEX.md` 选出候选页，再运行 `<SKILL_SCRIPTS_DIR>/context-stats.sh <候选页...>` 或 `--topic <主题>`：
- `SWARM_ADVISE=false`（< 64k）：主代理直接阅读并带溯源回答。
- `SWARM_ADVISE=true`（≥ 64k）：将显式、互斥的页面清单分派给 [swarm-reader](agents/swarm-reader.md)，由主代理汇总。

遇到矛盾或 `contested` 页面必须如实呈现各方论断与来源，不静默站队。**READ 严禁直接修改 `LINT.md` 或任何馆藏文件**；发现存疑先向 Human 反馈，经明确确认后再写入 `LINT.md`。

## CODE WIKI

Git 仓库默认支持 `docs/simple-wiki/code/`，按 [code-SCHEMA](reference/code-SCHEMA.md) 组织语义模块（`F/R/A/S` + 真实 `覆盖路径` + Git `revision` / `working-tree` 新鲜度快照），绝不逐文件罗列，也不修改源码或共享 `wiki/`。

- **漂移与膨胀检查**：运行 `bash "$SKILL_SCRIPTS_DIR/code-check.sh" --detail`，核对 `CODE_STALE_COMMITS`、`CODE_MISSING_PATHS`、`CODE_CHANGED_MODULES` 与 `CODE_INDEX_OVERSIZED`。
- **分级容量控制**：默认单文件 `code/INDEX.md`（Tier 1，≤ 16k）；仅当 `CODE_INDEX_OVERSIZED=true` 且用户/编排器显式安排拆分时，按最大顶层 `## <group>` 拆出 `code/<group>.md`（Tier 2，单页 ≤ 8k，主索引保留 3 行摘要），绝不劫持日常定点更新。
- **执行分流**：单模块定点同步或轻量建库（≤ 3 个顶层包/模块）由主代理直接核对源码、更新 `code/INDEX.md` 并跑 `code-check.sh --detail` 复验；中大型仓库建库（≥ 4 个顶层包/模块）、跨多模块重构或 Tier 2 拆分派 [code-administrator](agents/code-administrator.md) 执行。

## MAINTAIN 与 Compound Interest

- **MAINTAIN**：根据 `doctor.sh --detail maintain` 与 `LINT.md` 判断范围，派 [curator](agents/curator.md) 执行 `scope: targeted`（边界清晰问题）或经用户确认后的 `scope: full`。
- **Compound Interest**：维护中沉淀出跨页可复用洞见时，写入 `raw/` 编译为 `synthesis` 页并走正常 `INGEST` 闭环；涉及争议、配置变更或扩大范围时先确认。

## 角色调度与可选 Hook

- `agents/*.md` 遵循跨宿主 Role Schema：调度时将 `metadata.model / effort / capabilities` 映射为当前宿主能力，宿主不支持某档位时优雅回退。
- 如需会话启动与 compact 后自动注入 `≤ 1.5 KB` 的只读 Wiki 雷达（解决 Agent 忘记先查索引），参见可选增强 [hooks](reference/hooks.md) 与 `scripts/wiki-hook.sh`。
