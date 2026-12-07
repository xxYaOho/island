---
metadata:
  version: 1.0.0
---

# Wiki Schema（内置真源）

本规范由 `yes-wiki` 技能内置维护，**不再拷贝到目标仓库**。如特定项目需要覆盖默认阈值或增加局部约定，仅在目标仓库按需创建可选的 `docs/simple-wiki/config.md`（见文末）。

## Raw Material

`docs/simple-wiki/raw/` 中的原始材料携带 frontmatter：

```yaml
---
class: material   # material=正常编译；evidence=仅作引用凭证，不产生独立编译页
ingested: false   # 已编译进 wiki 页面，或 evidence 已接入相关页 sources
integrated: false # 已完成本批 INDEX、LOG 共享状态汇总
metadata: ~       # 收纳源文档自带 frontmatter 的原有字段，无则 ~
---
```

- **正文不可变**：`raw/` 正文是事实真源，永不修改；frontmatter 是唯一可维护区。
- **保留原元数据**：源文档自带 frontmatter 时，原有键值收纳进 `metadata`，不得丢弃。
- **凭证归属**：`class: evidence` 的 `ingested: true` 表示已被相关页 `sources` 引用；无引用归宿时保持 `false` 并上报，不得静默翻转。
- **合法状态**：`false/false`（待编译）、`true/false`（待共享接线）、`true/true`（完成）；`false/true` 非法。
- **`integrated` 提交**：仅在完成 `INDEX.md` 与 `LOG.md` 汇总后，通过 `scripts/mark-integrated.sh` 对明确批次提交，不扫描全馆自动翻转。

## Page Types

- `concept`：想法、模式或机制（如鉴权 token 流转）。
- `entity`：具体事物（服务、模块、工具、团队或个人）。
- `decision`：架构或产品选择及其权衡、否决方案。
- `pitfall`：踩坑 / gotcha 及其根因与解法。
- `summary`：阶段性汇总（阶段总结、迭代回顾，而非单篇源的摘要）。
- `synthesis`：复利产生的综合页（多篇 wiki 的对比、关联与提炼，独立于单次对话成立）。

## Frontmatter

每个编译页（`docs/simple-wiki/wiki/<name>.md`）必须携带：

```yaml
---
title: <简短、具体的标题>
type: concept | entity | decision | pitfall | summary | synthesis
created: YYYY-MM-DD
updated: YYYY-MM-DD
sources: [raw/file1.md, raw/file2.md] # 一律指向 raw/
topic: <所属主题，与 INDEX 的 H2 分组对应>
tags: [tag1, tag2]
status: current | superseded | contested
context: 4 # 单页估算 token 开销（整数，单位 k，上限 8）
---
```

`context` 经 `scripts/calculation-token.sh` 按全文件字符数换算向上取整。单页默认上限 **8k**，超限时拆页而非混装。

## Naming & Cross-references

- **命名**：文件名使用 title 的 kebab-case；一页一主题。
- **wiki 页间互链**：在概念提及处用相对链接内联（同目录 `<page>.md`），链接文本用页面标题或概念名；只维护前向链接。
- **wiki → raw 溯源**：链接目标为 `../raw/<file>.md`，**链接文本使用源文档标题**（源 H1 或 `metadata` 原 title），不用路径作链接文本。
- **frontmatter `sources`**：以 `docs/simple-wiki/` 为基准写 `raw/<file>.md`；文件名完整准确，不截断不臆造。

## Contradiction & Staleness

- 永不静默覆盖或删除被取代的旧论断，保留供溯源。
- `contested`（争议）：同一事实存在相互矛盾且尚未裁决的论断，各方并存，进入 `LINT.md` 的 `## ESCALATE` 待人工裁决。
- `superseded`（已被取代）：旧论断已被更新的源明确取代，保留旧论断并标注新论断与来源。
- **过时（stale）**：同主题出现更新且未调和的 `raw/` 源，经 Human 确认后记入 `LINT.md` 主体，由 `curator` 核实处理。

## INDEX 与 LOG

`wiki/INDEX.md` 按 `## <Topic>` 分组，每页一行：

```markdown
## <Topic>

- [title](<file>.md) | <context>k | <一句话描述> | tag, tag
```

查阅预算由 `scripts/context-stats.sh` 逐页实算 token 总和后再换算 k（默认 `>= 64k` 触发 `SWARM_ADVISE=true`）。`wiki/INDEX.md` 默认上限 **32k**，超限时与用户讨论收纳（归档 synthesis / 重组主题），不静默截断。

`LOG.md` 倒序追加（最新在上方），一日一个 `## YYYY-MM-DD`：

```markdown
## YYYY-MM-DD
- <ingest|lint|code> | <主题或页面> | <一句话说明>
```

## 可选项目覆盖（`docs/simple-wiki/config.md`）

绝大多数项目无需创建此文件。仅当需要调整默认阈值或声明项目局部规范时，在 `docs/simple-wiki/config.md` 中配置：

```yaml
---
page_limit: 8            # 单页 context 上限 (k)
index_limit: 32          # wiki/INDEX.md 上限 (k)
swarm_limit: 64          # 触发 swarm-reader 阈值 (k)
code_index_limit: 16     # code/INDEX.md Tier 1 上限 (k)
code_subpage_limit: 8    # code/<group>.md Tier 2 单页上限 (k)
---

## 本地补充规范

（可选：本项目特有的主题约定、Code Wiki 排除目录等，不得破坏 raw 不可变与状态机约束。）
```

数值优先级：**环境变量（`WIKI_*_LIMIT`） > `config.md` frontmatter > 内置默认值**。
