---
class: material
ingested: true
integrated: true
metadata: ~
---

# teatin Gitea 发版规范与自动化工作流（原始事实基线）

采集日期：2026-12-09。事实来源：`.gitea/workflows/release.yml`、`scripts/release.sh`、`mise.toml`、`package.json`、`CHANGELOG.md`、`AGENTS.md`（commit `f88837c`）。

## 1. 版本号与 mise 约定

- `package.json` 的 `version` 字段是全仓唯一版本真源（`src/entries/info.ts` 与 `scripts/release.sh`、`.gitea/workflows/release.yml` 均直接读取该字段）。
- 版本格式严格遵循 `major.minor.patch`（正则 `^[0-9]+\.[0-9]+\.[0-9]+$`）；面向用户展示版本号时默认省略值为 `0` 的 patch（如 `0.11`）。
- 升级权限边界：minor 与 patch 可由 Agent 依变更性质判定；major 升级须先提出建议并由 Human 最终确认。
- `mise.toml` 固定运行环境与核心任务：
  - `[tools]` 钉定 `bun = "1.4.0"`、`pnpm = "10.30.3"`、`node = "22.23.1"`。
  - `[tasks.typecheck]` 运行 `pnpm typecheck`；`[tasks.test]` 运行 `pnpm test`。
  - `[tasks.release]` 运行 `sh scripts/release.sh`。
  - `[tasks.install]` 在 `{{config_root}}` 运行 `sh scripts/install.sh`。

## 2. 本地打标脚本（`scripts/release.sh`）

1. 切换到仓库根目录。
2. 检查 `git status --porcelain` 必须为空（工作区不干净立即退出码 1）。
3. 通过 `bun -p 'require("./package.json").version'` 读取版本并校验匹配 `^[0-9]+\.[0-9]+\.[0-9]+$`。
4. 执行 `git tag -a "v$version" -m "teatin $version" HEAD` 创建带注释的本地标签（不自动推送远端）。

## 3. `CHANGELOG.md` 规范（ASD-STE100 核心）

- 位置：仓库根目录 `CHANGELOG.md` 顶部按时间倒序追加新版本段落。
- 版本标题固定：`## v<major.minor.patch> (YYYY-MM-DD)`（必须为 H2，供 `.gitea/workflows/release.yml` 按正则 `^##\s+v?<escaped_version>(?:\s|$|\()` 精准定位并截断至下一个 `^##\s+` 标题）。
- 正文分组固定（全部为 H3，均为可选项，无内容则略过整节）：
  - `### 新增功能`
  - `### 体验优化`
  - `### 问题修复`
  - `### 其它`
  - `### 升级步骤`（按需添加）
- 写作纪律：禁用 Emoji；每条列表只陈述一个可观测的行为变化（1–2 短句，不写内部重构、文件名或 commit hash）；动作动词开头、主动语态（新增/修改/修复/移除），升级步骤用祈使句；命令名与路径用反引号包裹；条件写在动作前；拒绝空话与模糊修饰。

## 4. Gitea Actions 自动发版工作流（`.gitea/workflows/release.yml`）

- 触发条件：`on.push.tags` 匹配 `"v[0-9]+.[0-9]+.[0-9]+"`。
- 检出策略：`actions/checkout@v4` 且 `fetch-depth: 0`（确保回退生成 git log 与读取前一个 tag 时完整历史可用）。
- 认证与上下文：使用内置 `${{ github.token }}`（注入为 `GITEA_TOKEN`）、`${{ github.api_url }}` 与 `${{ github.repository }}`。
- 一致性门禁：读取 `package.json` 的 `version`，强制要求 `TAG_NAME === "v" + pkg.version`，不符即以退出码 1 失败阻断发布。
- Release 正文三级回退链：
  1. `extractChangelog(pkg.version)`：从 `CHANGELOG.md` 提取对应版本段落（不含 `## vX.Y.Z` 标题行）；
  2. `extractTagBody(tag)`：读取 annotated tag 正文（若内容为空或仅等于 tag 名则忽略）；
  3. `fallbackGitLog(tag)`：计算 `prevTag..tagName` 的提交列表，过滤 `chore(release):`，按 `feat` / `fix` / 其余分组生成 `Features` / `Fixes` / `Other Changes`。
- 幂等与发布：先 `GET /repos/<repo>/releases/tags/<tag>`，若已存在则打印跳过并成功退出；否则 `POST /repos/<repo>/releases` 创建正式 Release（`name: "teatin <version>"`、`draft: false`、`prerelease: false`）。
- 不可变原则：已推送并生成 Release 的 tag 不强推覆写；若发版后需润色 `CHANGELOG.md`，以普通提交推送到 `main`，Gitea Release 正文由维护者按需在页面同步。
