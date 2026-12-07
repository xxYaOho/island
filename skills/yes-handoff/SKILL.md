---
name: "yes-handoff"
description: >
  创建或恢复一次性防过时会话交接单（Baton Model），支持空参交互分流、带参定向交接/恢复、60% 上下文阈值静默交接及 compact 后精华回挂。
  Use when handing off unfinished work to a fresh session, resuming a prior handoff or external continuity note, or writing a silent checkpoint when context reaches threshold.
argument-hint: "[恢复 [路径|关键词] | 关闭 <路径> | 下一阶段工作重点]"
metadata:
  version: "1.0.0"
---

# Yes! Handoff

单一职责：**只做未完结任务的一次性跨会话接力棒**。不维护仓库根 `HANDOFF.md` 常驻看板；已完结交付的任务不需要 handoff（进展留在 `git`，长期结论沉淀进 `yes-swiki` 或 `go-spec`）。

## 1. 入口路由

| 调用方式 | 路由动作 |
|---|---|
| **`/yes-handoff`（空参数）** | 先跑只读探测 `scripts/handoff-list.sh`（**只扫 frontmatter，绝不读正文**），随后向用户发起阻塞式询问：**① 创建新交接** vs **② 恢复交接**（列出当前 `status: open` 候选，附 `focus`、`created` 及 `FRESH / STALE`；0 份时提示可指定外部路径）。用户选定前**不深读正文、不改文件、不开工**。 |
| **`/yes-handoff 恢复 [路径\|关键词]`**（或 `resume` / 指向某文件） | 先读 [references/resume-guide.md](references/resume-guide.md)，按安全只读协议发现、核验漂移并待命。 |
| **`/yes-handoff 关闭 <路径>`**（或作废/已消费） | 跑 `scripts/handoff-close.sh <file> [consumed\|obsolete]`，使其退出活跃列表。 |
| **`/yes-handoff "<下一步重点>"`** | 直接走 **Create**，把参数作为 `focus` 定向抽取最小充分上下文，不再反问。 |
| **收到 60% 上下文阈值提醒** | 静默执行 **Create**，**不打断当前推进**：优先用当前宿主支持「继承父会话历史的后台 fork 子代理」落盘 `open` 交接单（注意：不要派空白上下文子代理，也不要把 skill 设为 `context: fork`）；宿主不支持带历史 fork 时，由主会话在当前原子步骤收尾后静默写入，完成后仅一句话告知用户路径并继续手头工作。 |

## 2. Create：编写交接单

运行 `scripts/handoff-add.sh -n <ascii-slug> -f "<focus>" [-s <suffix>] [--supersede <旧路径>]`（`-n` 传 ≤5 词简洁英文 kebab-case 关键词，文档正文 H1 用中文；脚本自动解析 `.tmp/handoff/` 或非 Git 目录回退 `$TMPDIR`，自动写入含 `status: open`、`created`、`branch`、`commit`、`focus` 的 YAML frontmatter）。脚本失败时原样回报 stderr 后停止，不要自行拼路径。

**固定正文结构（紧接 frontmatter 之后，短句、结论先行、不写会话流水账）**：

1. **BLUF 三行**：`**现在：**` / `**下一步：**` / `**阻塞：**`
2. `## 否决了什么` — 方案 → 为何否（防新会话重复踩坑）
3. `## 已验证 vs 推测` — 已验证附真实证据/命令；推测显式标「未验证」
4. `## 必须由用户决定` — 未拍板且影响后续方向的选项（无则写「无」）
5. `## 现场与引用` — 关键文件路径（行号附内容片段）、commit sha、未提交范围、**可选复验命令**
6. `## 建议技能` — 只列当前环境确实存在的技能，不确定则描述能力，不编造技能名

**硬约束**：
- **定向抽取，不重复工件**：围绕 `focus` 裁剪；规格、计划、ADR、diff 已落盘的内容只写路径与一句“为何重要”，禁止整段复制。
- **敏感信息脱敏**：API 密钥、Token、密码、PII 一律替换为 `[REDACTED]`。
- **验收判据**：一个零上下文的 fresh agent 只读本文档及其引用文件，能否不再追问用户就走对下一步？不能就补齐缺口。
- **不污染仓库根**：绝不在仓库根目录新建或修改 `HANDOFF.md`。

写完后回报交接单路径，并附一句新会话恢复提示（如 `新会话执行 /yes-handoff 恢复`）。

## 3. 按需参考（仅在对应场景读取）

- **恢复交接 / 外部交接文件 / 过期漂移复验**：[references/resume-guide.md](references/resume-guide.md)
- **可选自动化 Hook（Claude Code / Codex 60% 提醒与 compact 后精华回挂）**：[references/hooks.md](references/hooks.md)（本技能核心零 hook 依赖，不在运行时擅自改动用户全局 CLI 配置）
