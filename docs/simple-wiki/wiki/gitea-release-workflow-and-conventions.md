---
title: Gitea 发版规范、CHANGELOG 与 mise 约定
type: decision
created: 2026-12-09
updated: 2026-12-09
sources: [raw/2026-12-09-gitea-release-workflow-and-conventions.md]
topic: 工程基线
tags: [release, gitea, actions, changelog, mise, semver]
status: current
context: 2
---

# Gitea 发版规范、CHANGELOG 与 mise 约定

依据[teatin Gitea 发版规范与自动化工作流（原始事实基线）](../raw/2026-12-09-gitea-release-workflow-and-conventions.md)，本页将 `teatin` 的已验证流程提炼为 Island 后续项目的全局发布参考。项目可以替换具体工具与命令，但应保留版本单源、打标门禁、一致性校验、正文回退、幂等发布和不可变标签。尚未实现自动化的项目不得把本页写成已具备对应能力。

## 1. 版本单源与 mise 约定

- **版本单源**：JavaScript / TypeScript 项目默认以 `package.json` 的 `version` 为唯一版本定义，格式为 `major.minor.patch`；程序展示、打标脚本与发布工作流都读取该字段。其他技术栈应选定一个等价清单文件，并明确记录，不维护多份版本号。
- **版本展示与升级权限**：面向用户展示时默认省略值为 `0` 的 patch。minor 与 patch 可由 Agent 依变更性质决定，升级 major 前须经 Human 确认。
- **mise 环境与任务**：用 `[tools]` 钉定运行时与包管理器版本；将类型检查、测试和打标分别定义为 `typecheck`、`test`、`release` 任务，固定跨设备发版入口。
- **本地打标门禁**：
  1. 检查 `git status --porcelain`，存在已修改或未跟踪文件即拒绝打标。
  2. 从版本单源读取版本，并校验匹配 `^[0-9]+\.[0-9]+\.[0-9]+$`。
  3. 在当前 `HEAD` 创建带注释标签 `v<version>`。脚本不自动推送，远端发布须由维护者显式触发。

## 2. `CHANGELOG.md` 编写与提取契约

发版前在仓库根目录 `CHANGELOG.md` 顶部新增对应版本段落，供 Gitea Actions 提取为 Release 正文：

- **固定版本头（H2）**：使用 `## v<major.minor.patch> (YYYY-MM-DD)`。工作流按 `^##\s+v?<version>(?:\s|$|\()` 定位起点，并截取至下一个 H2；版本段落内部不再使用 H2。
- **可选分组（H3）**：按需使用 `### 新增功能`、`### 体验优化`、`### 问题修复`、`### 其它`、`### 升级步骤`，无内容则省略整节。
- **ASD-STE100 写作纪律**：
  - 禁用 Emoji；
  - 每条只写一个用户可观测的变化，控制在 1–2 个短句，不写内部重构、文件名或 commit hash；
  - 用「新增 / 修改 / 修复 / 移除」等动作动词开头，升级步骤用祈使句；
  - 同一概念一词一义，命令与路径用反引号包裹，条件放在动作前，不用模糊修饰语。

## 3. Gitea Actions 自动发版工作流

项目采用自动化时，在 `.gitea/workflows/release.yml` 中定义单 Job：

- **触发器**：`on.push.tags` 匹配 `"v[0-9]+.[0-9]+.[0-9]+"`，仅稳定 semver 标签触发。
- **完整历史检出**：`actions/checkout@v4` 配置 `fetch-depth: 0`，支持读取上一版本标签与提交日志。
- **强一致性校验**：要求 `TAG_NAME === "v" + 版本单源中的 version`，不匹配即失败，防止错标或漏升版本。
- **Release 正文三级回退**：优先提取 `CHANGELOG.md` 对应版本段落；缺失时读取非空的 annotated tag 正文；仍为空则读取 `prevTag..tag` 的提交日志，过滤 `chore(release):` 并按 `feat` / `fix` / 其余分组渲染。
- **幂等创建**：使用工作流内置 token 与 API 上下文，先查询 `releases/tags/<tag>`；Release 已存在则安全跳过，否则创建正式发布，名称采用 `<project> <version>`，`draft: false`、`prerelease: false`。

## 4. 标准发版流程与事后修正规则

1. **验证基线**：运行 `mise run typecheck`、`mise run test` 与 `git diff --check`，确认检查通过且工作区干净。
2. **升版与写日志**：更新唯一版本定义，在 `CHANGELOG.md` 顶部写入对应版本段落。
3. **发版提交**：创建单次原子提交 `chore(release): v<version>`，仅含版本清单与 `CHANGELOG.md`。
4. **本地打标**：运行 `mise run release`，再核对 `git tag -n1 v<version>`。
5. **推送触发**：显式推送目标分支与 `v<version>` 到 Gitea，由 Actions 校验并创建 Release；远端名与分支名按项目实际情况替换。
6. **事后修正**：已推送的发版 tag 是不可变历史，不强推或移动。需要调整已发版本的日志措辞时，向主分支追加文档提交，并由维护者同步 Gitea Release 正文。
