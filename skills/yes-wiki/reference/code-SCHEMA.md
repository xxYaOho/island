---
metadata:
  version: 1.0.0
---

# Code Wiki Schema（内置真源）

本规范由 `yes-wiki` 技能内置维护，**不向目标仓库拷贝 `code/SCHEMA.md`**。Git 仓库默认支持在 `docs/simple-wiki/code/` 维护语义模块级代码地图。

## 定位与真源边界

- **真源在源码**：仓库源码、测试、构建配置与契约文档是唯一事实真源；Code Wiki 是帮 Agent「改代码前先建立模块认知，再按需读源码」的压缩地图。
- **与知识库解耦**：`raw/` 的 `ingested/integrated` 状态机不适用于代码文件；Code Wiki 通过 Git `revision`、`working-tree` 状态与 `scripts/code-check.sh` 维护新鲜度。

## 验证快照头部（必填）

`docs/simple-wiki/code/INDEX.md` 顶部前 25 行必须记录可机读的验证快照，供 `scripts/code-check.sh` 解析：

```markdown
# Code Wiki INDEX

- 验证快照：revision `<short-sha>`（working-tree: clean | dirty）
- 更新日期：YYYY-MM-DD
- 覆盖范围：<受管目录，如 packages/, src/>（排除：<如 dist/, generated/>）
```

- 当源码工作树存在未提交改动时，**必须如实标注 `dirty`**（并说明未提交范围），不得伪称基于干净 revision 验证。

## 语义模块条目（F/R/A/S）

按 `## <group>`（包/子系统/领域）与 `### <module>`（语义模块）组织，**禁止逐文件平铺清单**。仅在入口、公共契约、共享边界或高风险不变量会影响 Agent 实现方案时独立成条目；普通叶子文件与常规单测归入所属模块。

每个 `### <module>` 条目包含：

```markdown
### <module-name>

- **覆盖路径**：`path/to/entry.ts`, `path/to/core.ts`, `path/to/core.test.ts`
- **F（职责）**：该模块解决什么问题、不负责什么。
- **R（关系）**：关键上游/下游依赖、配套测试、配置或文档关联。
- **A（动作与入口）**：对外暴露的入口函数、CLI/API 契约、关键状态流转。
- **S（约束与状态）**：容易误踩且代价高的不变量、边界条件、并发/安全/兼容风险。
```

- `覆盖路径` 中的每条路径必须使用反引号包裹、相对仓库根目录、且真实存在（支持文件、目录 `dir/` 或 glob），供 `code-check.sh` 机械校验存在性与漂移命中。
- 所有语义描述必须源自当前源码与测试证据，禁止仅凭文件名或目录名臆测。

## 防单文件失控：两级容量方案（Tier 1 / Tier 2）

通过 `scripts/code-check.sh`（底层复用 `calculation-token.sh`）持续监控体积：

| 层级 | 适用条件 | 结构与阈值 |
|---|---|---|
| **Tier 1（默认）** | `code/INDEX.md <= 16k`（可由 `config.md` 的 `code_index_limit` 覆盖） | 单文件 `docs/simple-wiki/code/INDEX.md`，所有 `## <group>` → `### <module>` 直接内联 F/R/A/S。 |
| **Tier 2（按需拆分）** | `CODE_INDEX_OVERSIZED=true`（超过 16k）且用户/编排器明确安排拆分时 | 将体积最大的顶层 `## <group>` 迁入同目录子页 `docs/simple-wiki/code/<group-kebab>.md`（单页 `<= 8k`）；`code/INDEX.md` 收敛为薄总录（目标 `<= 8k`）。 |

**Tier 2 主索引（`code/INDEX.md`）摘要格式**（每个迁出分组仅留 3 行）：

```markdown
## <group-name>

- **详情页**：[<group-kebab>.md](<group-kebab>.md)
- **覆盖根**：`packages/<group>/`
- **模块速览**：`mod-a`（一句话职责）；`mod-b`（一句话职责）
```

**拆分治理约束**：
1. 拆分动作仅在用户或编排器明确发起时执行，**绝不劫持日常单模块定点更新**（仅上报 `CODE_INDEX_OVERSIZED=true` 提醒即可）。
2. `code-check.sh` 自动沿 `code/INDEX.md` 内的本地相对链接递归校验子页，检查 `CODE_MISSING_PATHS`、`CODE_CHANGED_MODULES`、`CODE_SUBPAGE_OVERSIZED`（> 8k）与 `CODE_DANGLING_SUBPAGE`（未挂总录的孤立子页或断链）。
