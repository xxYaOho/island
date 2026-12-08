# Vocabulary

对话可用俚语；落入本仓正式文案时用工程用语。如何改写现有 `AGENTS.md` / skills、是否单独做向导类 skill，**另议**——本文只做词语对照。

## 对照

| 对话可用（俚语） | 正式用语 | 说明 |
|---|---|---|
| 岛 / 上岛 | Island / 使用本仓 skills | 产品名 Island 可保留；动作说「使用 / 加载」 |
| 门廊 | `AGENTS.md` | Agent 入口说明 |
| 门户 | entry / router（现 `skills/island`） | 用户口令仍可是 `/island` |
| 向导 / 管家 | （待规范） | 定向、解说、交棒；形态未定（skill / agent / 并入 router 等） |
| 地标 | skill | 能力模块，路径 `skills/<id>/` |
| 岛民 | agent / subagent | 可派遣角色 |
| 说明书 | role spec（如 `agents/<role-id>.md`） | |
| 招募 / 班组 | crew / role spec（`skills/yes-crew`） | 已合并原 `recruit` 与 `yes-subagents`，统一维护 `references/role-schema.md` |
| 小酒馆 / 组队 | team selection（待建 skill） | 项目侧选人；不改 role spec |
| 图书馆 | wiki / knowledge skill（`skills/yes-wiki`） | 项目内 Simple Wiki 与 Code Wiki |
| 规划台 | plan / spec skill（`skills/go-spec`） | Round-Table → Draft → Implement DAG |
| 篝火边 | contemplative skill（`skills/go-trail`） | 沉思对话 |
| 设计工作室 | design skill（`skills/yes-designer`） | 继承前端骨架落地 UI 与门禁校验 |
| 交接处 | handoff skill（`skills/yes-handoff`） | 一次性防过时跨会话接力棒 |
| 试炼场 / 评测 | skill eval（`skills/go-eval`） | 跨宿主、跨模型消融评估与静态 Lint |
| 气候 | norms（如 `docs/climate/`） | |
| 岛主 | owner / maintainer | |
| 码头 | dock（如 `/.island`，未钉死） | 宿主发现用 |

## 正式文案优先词

`skill` · `agent` / `subagent` · `create` · `plugin` · `cordis`（宿主插件语境）· `role spec` · `router`

避免把「岛民 / 招募 / 地标 / 上岛 / 酒馆」等写成结构术语。路由里的口语触发词（匹配用户说法）可以保留，那是信号，不是定义。
