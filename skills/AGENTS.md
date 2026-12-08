# Skills

本目录是 Island 上所有可安装 skill 的真源。改任何一个 skill 之前先读本文，再读该技能目录里的 `AGENTS.md` 与 `SKILL.md`。

共同约束只写在这里。各技能目录的 `AGENTS.md` 只补充局部约定，并指向本文，不重复展开共同层。

## Layout

- 一个 skill 一个目录：`skills/<skill-id>/`
- 目录名必须与该目录 `SKILL.md` frontmatter 的 `name` 一致
- 可安装入口是含 `SKILL.md` 的目录本身，不是仓库根，也不是上一级 `skills/`
- 每个技能目录放一份 `AGENTS.md`（局部约定 + 指回本文）

## 安装

用户级挂载：

```bash
ln -s <本技能目录的绝对路径> ~/.agents/skills/<skill-id>
```

- 链接名必须等于 `name`
- 宿主扫描 `~/.agents/skills/`（Claude Code、Kimi Code、Codex、DeepSeek Harness 等也会读各自专用目录，但以这份约定为准）
- 项目级如需覆盖，放到该仓库的技能扫描目录，规则相同

## 共同约束

- 正式文案用语见 `docs/vocabulary.md`。对话可用俚语；本文与各 `SKILL.md` 用 `skill`、`agent` / `subagent`、`create`、`role spec` 等工程用语。
- 创建或修订可派遣 agent role，走 `skills/yes-crew/references/role-schema.md`（顶层固定 `model: inherit`，以 `metadata.model`、`metadata.effort`、`metadata.capabilities` 声明跨宿主能力强度与最小权限）。不要在业务 skill 里另起一套 role 合同方言；存量 skill 内已有 agents 逐步收敛。
- 项目侧选用角色，不改 role spec 正文。
- 共享能力以本目录对应 skill 为真源，其它 skill 引用、不要再复制一份（例如知识库合同以 `yes-wiki` 为准，交接协议以 `yes-handoff` 为准）。
- 不要把未就绪能力写成已可用承诺。
- 不要把 skill 放到本目录以外。
- 不要把个人昵称写进目录名或 skill id。
- 可执行脚本规范：`scripts/` 下的入口脚本须具备可执行权限（`chmod +x`）与可移植 shebang（`#!/usr/bin/env bash`、`#!/usr/bin/env node` 或 POSIX `#!/bin/sh`）；`SKILL.md` 与文档一律直接调用脚本路径，避免以 `bash` / `node` 包装调用而导致宿主权限检查退化为拦截通用解释器。
- 维持精简与防腐：单个 `SKILL.md` 原则上不超过 120 行（按阶段或分支拆至 `references/`），禁止把单一项目的一次性判例法直接写死进通用 skill；新增或修订后须经 `skills/go-eval/scripts/lint-skill.mjs` 检查通过（`0 errors, 0 warns`）。

## 清单

| skill | 职责 |
|---|---|
| `island` | `/island` 入口与路由 |
| `yes-crew` | 强模型上的薄型班组治理、角色设计与跨宿主分派 |
| `yes-wiki` | 项目内 Simple Wiki 知识库与 Code Wiki 代码地图（含机械漂移检查与可选雷达 hook） |
| `yes-handoff` | 将未完结会话浓缩为一次性、防过时的跨会话交接 |
| `yes-designer` | 在已有前端上继承骨架并落地设计 |
| `go-spec` | 把讨论与快速决策沉淀为可升层、可校验 Wave 并行编排与切片的计划 |
| `go-trail` | 沉思对话（不求解、不代做决定） |
| `go-eval` | 跨宿主、跨模型的 skill 评估与消融验证 |
