---
class: material
ingested: true
integrated: true
metadata:
  date: 2026-12-08
  source: 高强度 Harness 权限配置实践调研（Boris Cherny、Simon Willison、Peter Steinberger、Armin Ronacher 与 Antigravity / Claude Code / Codex 官方文档及本机实测）
---

# 高强度 Harness 权限配置调研

## 背景与共同前提

高强度使用终端编程 Harness（并发多会话、长循环自主执行）的开发者普遍不采用「手工维护几十条命令白名单 + 高频手动点击确认」模式，核心原因有二：

1. **审批疲劳（Approval Fatigue）**：每日数百次确认会退化为机械回车，真正高危操作反而容易被放行。
2. **命令文本白名单天然可绕过**：`allow` / `deny` 文本规则仅匹配命令表层字符串，Agent 可通过临时脚本（如内联 Python / Node）或不同调用形态绕过，因此文本规则只能作为应用层护栏，不能替代 OS 级边界。

## 四类主流实践流派

### 1. OS 沙箱 + 分类器 Auto 模式（Boris Cherny 与 Anthropic 团队）

- **早期实践（2026 年初 13 条工作流帖，Tip #10、#12）**：Boris Cherny 明确表示日常不使用 `--dangerously-skip-permissions`，而是用 `/permissions` 预先放行高频安全命令并写入 `.claude/settings.json` 提交到 Git 供团队共享；同时启用 OS 沙箱（macOS Seatbelt / Linux bubblewrap，搭配 `sandbox.autoAllowBashIfSandboxed: true`），仅在沙箱隔离的后台长任务中按需使用 `--permission-mode=dontAsk`。
- **2026 演进（Auto Mode）**：随着基于分类器的 Auto Mode 落地，Boris 与团队全面转向「沙箱内自动放行 + 越界/可疑操作由独立分类器判权」，认为手工维护零散白名单已过时。纵深防线仍需保留：OS 沙箱、凭据走环境变量不硬编码、代码托管平台 secret scanning。

### 2. 外置硬隔离 + 容器内全放开（YOLO-in-a-Box）

- **代表**：Simon Willison、Armin Ronacher 及无人值守长循环用户。
- **核心威胁模型（Lethal Trifecta / 致命三要素）**：Simon Willison 指出，当 Agent 同时具备（1）访问私密数据（本地文件、`.env`、SSH 密钥）、（2）接触不可信外部输入（网页、GitHub Issue、第三方包）、（3）对外网络通信能力时，提示词注入即可导致无声数据外泄。
- **配置做法**：宿主机不裸奔全权模式，将代码执行放入 Docker / Dev Container / 一次性轻量 VM，配合本地出站代理做域名白名单过滤与占位凭据注入；容器内部放开权限（`--dangerously-skip-permissions` 或 Codex `approval_policy = "never"`），故障时直接销毁重建。

### 3. 宿主机全放开 + 高频备份恢复网（高风险速度派）

- **代表**：Peter Steinberger（`steipete`，*Claude Code is My Computer* / *Commanding Your Claude Code Army*）。
- **配置做法**：直接在主力 macOS 上运行 `--dangerously-skip-permissions` 并行多开，以 Arq 每小时自动备份、SuperDuper! 整盘克隆与频繁原子提交作为误操作兜底。
- **局限**：备份可应对误删与写坏目录，但无法防御提示词注入引发的本地凭据或敏感数据外泄，不适合作为含生产凭据机器的通用默认方案。

### 4. 极简三层规则 + 确定性 Hook（纵深精细治理）

- **评估优先级**：`PreToolUse Hook > Deny > Ask > Allow`。
- **职责切分**：
  - `deny` 锁死凭据与绝对禁区（`.env*`、`~/.ssh`、`~/.aws`、`sudo`、`rm -rf`、直接写 `.git/`）；
  - `ask` 仅拦截不可逆或具外部副作用的动作（`git push`、`git reset`、`git rebase`、包发布、生产操作）；
  - `allow` 只保留少量粗颗粒主工具，项目专属脚本进项目级配置；
  - 不可绕过的硬性合规要求落入 `PreToolUse` Hook 脚本执行确定性校验。

## 跨 Harness 配置机制与 Antigravity CLI 语法实测

### 1. Antigravity CLI（`agy`）

- **模式切换**：`Shift + Tab` 轮换（`default > accept-edits > auto > plan`）或 `--mode auto`。在 `auto` 模式下，沙箱内命令与工作区读写自动执行；越出沙箱的操作经分类器自动放行安全可逆项，高危/不可逆项暂停询问。
- **规则优先级**：严格按 `Deny > Ask > Allow` 生效，显式规则覆盖预设。
- **语法踩坑（2026-12-08 本机 `settings.json` 实测确认）**：
  - `*` 仅支持工具级通配（如 `command(*)`），**不支持**像 Claude Code `Bash(git *)` 那样作为子命令/参数的 shell glob；写入 `"command(git *)"` 不会匹配 `git diff` / `git log` / `git show`，导致每个子命令重复申请权限。
  - 放行整个 `git` 应写为 `"command(git)"`；若需匹配特定子命令或参数，使用 `regex:` 前缀（如 `"command(regex:git (status|diff|log|show|add|commit).*)"`）。
  - Antigravity 会拆分管道与 `&&` / `||` 对各子命令分别校验；但包含重定向（如 `2>/dev/null`）等 shell 语法会使前缀泛化失效，点击「始终允许」后退化为写入整串字面命令（例如 `"command(find skills/yes-crew docs -maxdepth 4 -type f 2>/dev/null)"`）。

### 2. Claude Code

- 启用 `sandbox.enabled: true` + `sandbox.autoAllowBashIfSandboxed: true` 或直接切至 Auto Mode；项目级通用规则入 `.claude/settings.json`（进 Git），个人规则入 `.claude/settings.local.json`。

### 3. OpenAI Codex CLI（`~/.codex/config.toml`）

- `sandbox_mode = "workspace-write"` 搭配 `approval_policy = "on-request"`（日常）或 `"never"`（沙箱内无人值守），避免在宿主机将 `sandbox_mode` 设为 `"danger-full-access"` 同时关闭审批。

## macOS 多 Harness 日常落地参考

- **默认组合**：流派 1 + 流派 4 轻量版——探索/规划切 `plan`，日常开发开 `auto` + OS 沙箱，全局规则只维护极简 `deny`（凭据/破坏性命令）+ `ask`（对外与不可逆 git/发布操作）+ 粗颗粒 `allow`（`git`、`pnpm`、`node`、`mise`），不堆一次性碎规则。
- **高危隔离**：跑无人值守过夜循环或接触不可信外部输入时，转入 Docker / Dev Container 内全放开。
