---
title: 高强度 Harness 权限配置范式与实践
type: concept
created: 2026-12-08
updated: 2026-12-08
sources: [raw/2026-12-08-harness-power-user-permissions.md]
topic: Island 方向
tags: [harness, permissions, sandbox, auto-mode, antigravity, claude-code, codex]
status: current
context: 2
---

# 高强度 Harness 权限配置范式与实践

来源：[高强度 Harness 权限配置调研](../raw/2026-12-08-harness-power-user-permissions.md)。

本页整理高强度终端 Harness 使用者的权限配置范式、跨工具机制对照以及 Antigravity CLI 语法实测要点，供本机与多仓协作配置参考。相关外部工程理念见[外部作者与工程范式参考（Agent Skill 与多仓工作流）](agent-skill-design-references.md)。

## 底层共识

重度使用者普遍放弃「手写数十条 `allow` 碎规则 + 人工高频点确认」：

- **审批疲劳使人工防线失效**：每日数百次弹窗会退化为机械回车，反而漏放真正危险的操作。
- **命令文本规则不构成硬隔离**：`allow` / `deny` 仅检查调用文本，易被内联脚本或替代命令绕过，必须与 OS 沙箱或容器边界叠加使用。

## 四类实践流派对比

| 流派 | 代表 | 核心机制 | 适用场景与边界 |
|---|---|---|---|
| **OS 沙箱 + 分类器 Auto 模式** | Boris Cherny（Claude Code 创始人）及 Anthropic 团队 | 早期以 `.claude/settings.json` 团队共享白名单 + OS 沙箱为主；2026 转向 Auto Mode（沙箱内自动放行 + 越界操作由分类器判权）+ 纵深卫生 | 日常高强度主力开发的推荐基线；仍需配合凭据隔离与 secret scanning |
| **容器硬隔离 + 内部全放开（YOLO-in-a-Box）** | Simon Willison、Armin Ronacher | 基于「致命三要素（私密数据 + 不可信外部输入 + 外网通信）」威胁模型，在 Docker / Dev Container / 轻量 VM 内放开全部权限，外加出站代理白名单与占位凭据 | 无人值守长循环、接触未知仓库或外部网页内容时首选 |
| **宿主机全放开 + 强备份网** | Peter Steinberger（`steipete`） | 主力机直接 `--dangerously-skip-permissions` 并行多开，靠每小时 Arq 备份、SuperDuper! 整盘克隆与小步提交兜底 | 仅防误删，**无法防提示词注入导致的数据/凭据外泄**，不建议作为含生产凭据机器的默认方案 |
| **极简三层规则 + 确定性 Hook** | Anthropic 安全工程实践 | 严守 `PreToolUse Hook > Deny > Ask > Allow`：`deny` 锁凭据与高危命令，`ask` 只卡不可逆/对外副作用，`allow` 仅留粗颗粒主工具，铁律进 Hook 脚本 | 与流派一叠加构成日常轻量治理骨架 |

## 多 Harness 机制与 Antigravity CLI 语法要点

### 1. 主流 CLI 模式对照

- **Antigravity CLI（`agy`）**：`Shift + Tab` 切换 `plan / default / accept-edits / auto`（或 `--mode auto`）。`auto` 模式下沙箱内命令与工作区读写自动放行，越界操作交分类器评估安全项、拦高危项；规则优先级严格为 `Deny > Ask > Allow`。
- **Claude Code**：启用 `sandbox.enabled: true` + `sandbox.autoAllowBashIfSandboxed: true` 或 Auto Mode；团队共用规则进 `.claude/settings.json`，个人规则进 `.claude/settings.local.json`。
- **OpenAI Codex CLI**：`~/.codex/config.toml` 配置 `sandbox_mode = "workspace-write"` + `approval_policy = "on-request"`（或沙箱内 `"never"`）；宿主机避免 `danger-full-access` 叠加无审批。

### 2. Antigravity CLI 权限规则实测踩坑（2026-12-08）

- **`*` 不作参数通配**：`*` 仅支持工具级通配（`command(*)`），不能沿用 Claude Code 的 `Bash(git *)` 写法。写成 `"command(git *)"` 不会命中 `git diff` / `git log` / `git show`，正确写法为 **`"command(git)"`**，或使用 `regex:` 前缀（如 `"command(regex:git (status|diff|log|show|add|commit).*)"`）。
- **重定向阻断前缀泛化**：Antigravity 会按管道与 `&&` / `||` 拆分子命令分别校验，但命令行包含重定向（如 `2>/dev/null`）时会禁用前缀泛化，批准后会在 `settings.json` 写入整串字面命令。Agent 执行命令时应避免无谓重定向与混拼。

## 推荐本机轻量配置骨架（流派一 + 流派四）

- **按任务动态切档**：调研/规划用 `plan`（只读）；日常开发用 `auto` + OS 沙箱；过夜或高风险外部输入任务转入 Dev Container / Docker 内全放开。
- **极简三层规则（Antigravity `settings.json` 示例）**：
  - `deny`：`read_file(~/.ssh)`、`read_file(~/.aws)`、`read_file(.env)`、`command(sudo)`、`command(rm -rf)`
  - `ask`：`command(git push)`、`command(git reset)`、`command(git rebase)`、`command(pnpm publish)`（只拦不可逆与对外副作用）
  - `allow`：仅放粗颗粒高频主工具（`command(git)`、`command(pnpm)`、`command(node)`、`command(mise)`），项目专属脚本放项目级配置，避免全局配置堆积一次性碎条目。
