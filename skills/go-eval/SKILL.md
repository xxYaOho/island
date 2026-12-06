---
name: go-eval
description: >
  Evaluate and ablate agent skills across harnesses and models: L1 static lint,
  sandbox-isolated A/B and ablation runs, baseline reuse with fingerprint checks,
  chained stage cases, tiered grading (deterministic -> optional Jev -> blind judge),
  and terminal-first BLUF Markdown reports. Use when verifying whether a skill adds
  real outcome value, comparing revisions, or pruning No-Op rules.
disable-model-invocation: true
metadata:
  version: "0.1.0"
---

# Go! Eval

验证技能在当前模型上是否产生**真实结果增量**（而非仪式合规或 token 税），不绑定任何单一 Agent Harness。

**能力与数据分离**：本技能只包含方法与脚本；被测套件存于目标仓库 `evals/<skill-id>/`（自包含，不写死外部本机路径），单次跑批产物统一落入 `.tmp/evals/<run-id>/`，绝不写入 `skills/`。

## 硬原则

1. **结果与过程分账**：`outcome_checks`（可证伪结果探针）决定技能是否有效；`process_observations`（是否按流程调用某角色）仅作诊断观测，不计入有用性得分。
2. **先看失败再验增量**：新技能先跑无技能基线（RED）观察真实失败；改版做消融（`candidate` vs `old`），删规则后结果不降即属 No-Op，应删除而非保留。
3. **物理隔离防偷看**：所有执行臂在 `/tmp` 独立沙箱内运行，禁止对照臂访问原仓库的 `skills/` 或 `AGENTS.md`。
4. **基线可复用但必验指纹**：同 `model` + 同 `fixture_hash` 的历史臂（包括将上轮 `with_skill` 复用为本轮 `old_skill`）可直接复用，省去重复 token；指纹不匹配即标 `STALE`，不得静默伪对比。
5. **简报直出**：终端直接交付 BLUF 简报，完整证据落盘 `report.md`，不启 HTML Viewer。

## 流程

### 1. L1 静态门禁（零 token）

跑任何模型前先检查结构、体积、链接、目录污染与硬编码：

```bash
node <skill>/scripts/lint-skill.mjs <target-skill-dir>
```

出现 `ERROR` 先修再跑任务；`WARN`（如超行数预算）记入简报。

### 2. 准备隔离沙箱与执行（L2）

选择模式并准备运行目录（支持复用已有基线，避免重跑 `without_skill` 或 `old_skill`）：

```bash
node <skill>/scripts/prepare-run.mjs \
  --suite evals/<skill-id>/suite.json \
  --out .tmp/evals/<run-id> \
  --arms with_skill,without_skill \
  --skill-dir skills/<skill-id> \
  --model <current-model-id> \
  --harness <current-harness> \
  [--reuse-baseline without_skill=.tmp/evals/<prev-run>:without_skill] \
  [--reuse-baseline old_skill=.tmp/evals/<prev-run>:with_skill] \
  [--trials 1]
```

按 `run-manifest.json` 中的 `waves` 顺序执行未复用的臂：

- **默认执行（全宿主通用）**：对每个 `(arm, case, trial)` 派生当前宿主的独立干净子代理，工作目录设为清单给出的 `work_dir`；`with_skill` / `old_skill` 仅注入清单指定的目标技能路径，`without_skill` 不注入任何技能路径。完成后将产物、自报摘要写入 `output_dir`，并在 `timing.json` 记录 `total_tokens` 与 `duration_ms`（宿主未提供则填 `null`）。
- **链式用例**：当 `case` 声明了 `depends_on` 且未使用 `frozen_seed` 时，上游 `wave` 评判通过后运行 `prepare-run.mjs --seed-stage` 将上游产出注入下游沙箱；上游失败则下游自动记为 `SKIPPED_UPSTREAM`，不浪费 token。
- **跨模型 / 触发批跑**：需对比多 CLI 或批量测 `description` 触发率时，按 `references/suite-schema.md` 的可选 Adapter 与 Trigger 协议执行。

### 3. 分级评判（L3）

```bash
node <skill>/scripts/grade.mjs --run-dir .tmp/evals/<run-id> \
  [--jev-url http://100.66.149.21:1234] \
  [--jev-model jev-style-qwen3.5-2b-decision-mlx] \
  [--min-confidence 0.75] [--swap-check]
```

评判顺序：
1. **确定性断言（L1）**：命令退出码、文件存在、正则匹配，优先使用。
2. **本地 Jev 语义初判（L2，可选）**：用于高频二元语义检查。Jev 选项须写完整语义句（非孤立缩写），低置信度（`< min-confidence`）、选项交换不一致或服务不可达时自动标 `NEEDS_REVIEW`，绝不盲信。
3. **盲评 / 人工复核（L3）**：对所有 `NEEDS_REVIEW` 项，匿名隐去臂名交独立只读评审子代理或 Human 判定，写入 `<run-dir>/manual-grades.json` 后重跑 `grade.mjs` 合并。

### 4. 简报与报告

```bash
node <skill>/scripts/report.mjs --run-dir .tmp/evals/<run-id> \
  --baseline <without_skill|old_skill> --candidate with_skill
```

直接将 stdout 的 BLUF 简报呈现给用户，并附上 `<run-dir>/report.md` 路径供按需溯源。

## 参考（按需读取）

- `references/suite-schema.md`：评测包 `suite.json` 结构、链式用例、冻结种子、触发评测与跨 CLI Adapter 约定。
- `references/report-template.md`：BLUF 简报与完整 `report.md` 口径、判词标准与无区分度预警规则。
