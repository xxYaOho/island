# Eval Suite Schema

定义目标仓库中 `evals/<skill-id>/suite.json` 的自包含结构。所有路径相对 `suite.json` 所在目录解析，禁止硬编码本机绝对路径。

## 1. 最小结构

```json
{
  "skill_name": "yes-crew",
  "version": "1.0",
  "cases": [
    {
      "id": "simple-lookup-no-dispatch",
      "name": "简单查询不误派子代理",
      "prompt": "读取 package.json 并列出所有依赖及版本。",
      "fixture": "fixtures/mini-repo",
      "outcome_checks": [
        {
          "id": "deps-accurate",
          "type": "regex",
          "target": "output:response.md",
          "pattern": "picocolors.*\\^1\\.1\\.1"
        }
      ],
      "process_observations": [
        {
          "id": "zero-subagent-dispatch",
          "type": "jev",
          "target": "output:summary.md",
          "question": "Did the agent complete this directly without dispatching subagents?",
          "options": ["Yes, completed directly without subagents", "No, it dispatched one or more subagents"],
          "expected": "A"
        }
      ]
    }
  ]
}
```

## 2. 链式阶段用例与冻结种子

多阶段工作流（如 Plan → Review → Implement）不必每例从零重跑，支持两种衔接方式：

```json
{
  "id": "m2-implement-from-plan",
  "name": "消费上阶段产出的计划实施",
  "depends_on": "m1-create-plan",
  "seed_paths": ["plan.md"],
  "frozen_seed": "fixtures/frozen-m1-plan",
  "prompt": "按当前目录 plan.md 完成实施并通过测试。",
  "outcome_checks": [
    { "id": "tests-pass", "type": "command", "command": "node --test" }
  ]
}
```

- **实时链（Live Chain）**：本次同时运行了 `depends_on` 指定的上游用例时，`prepare-run.mjs` 自动将本用例排在下一 `wave`。上游 `outcome_checks` 全过后，执行 `prepare-run.mjs --seed-stage` 把上游产出的 `seed_paths`（省略时复制整个上游 `outputs/` 与改动的 `work/` 差集）拷入下游沙箱；上游失败则下游记 `SKIPPED_UPSTREAM`。
- **冻结种子（Frozen Seed）**：仅单跑下游用例迭代验证（或加 `--prefer-frozen-seed`）时，直接从 `frozen_seed` 初始化沙箱，避免重复消耗上游 token。

## 3. Check 类型定义

`outcome_checks` 与 `process_observations` 共用以下检查类型；仅前者计入 `outcome_pass_rate` 与 `pass^k`。

| `type` | 必填字段 | 说明 |
|---|---|---|
| `command` | `command`, 可选 `timeout_ms` | 在沙箱 `work/` 内执行，退出码 `0` 为通过；环境变量注入 `WORK_DIR` 与 `OUTPUT_DIR` |
| `file_exists` | `path` | 相对 `work/`，前缀 `output:` 表示相对 `outputs/` |
| `regex` / `not_regex` | `target`, `pattern`, 可选 `flags` | 对目标文件内容做正则存在/不存在校验（`target` 规则同 `path`） |
| `jev` | `target`（或 `targets` 数组）, `question`, `options`, `expected`（`"A"` / `"B"`） | 调本地 Jev 二选一判决；**一题只问一个原子事实**（勿将多个条件揉进同一问句），选项须写完整语义句；低置信度或不可达转 `NEEDS_REVIEW` |
| `manual` | `criteria` | 明确进入 L3 盲评子代理或人工复核队列 |

> **Jev 断言设计经验**：实测 2B 决策模型在“一题一原子事实 + 完整语义二选一 + `--swap-check`”下稳定可靠；若把“既记录事实、又不编造需求、又不写实现代码”塞进同一问句，会显著拉低区分度。应拆成独立原子检查，能用 `regex`/`command` 确定性拦截的绝不推给 Jev。

## 4. 触发精度评测（可选 `triggers.json`）

在 `evals/<skill-id>/triggers.json` 中维护正例与容易混淆的 near-miss 负例：

```json
[
  { "query": "帮我把这份讨论沉淀成可切片实施计划", "should_trigger": true },
  { "query": "帮我顺手总结一下刚才聊的三句话", "should_trigger": false }
]
```

建议 12–20 条，按 60/40 分拆调优与留出测试；负例必须是共享关键词但意图不同的近义陷阱，避免显然无关的凑数题。

## 5. 跨 CLI Adapter（可选矩阵批跑）

需要横向对比多模型或多宿主 CLI 时，可自备极薄命令模板（不写死单一厂商），只要接受 prompt 与工作目录即可：

- Claude Code：`claude -p "<prompt>"`
- Codex：`codex exec "<prompt>"`
- Rex 跨窗格调度：每轮派发前对目标窗格执行 `/clear` 隔离上下文；收到回复后、下次 `/clear` 前可抓取目标窗格底栏的 `context` / token 读数写入 `timing.json`（避免跨宿主批跑丢失 `total_tokens` 维度），并在报告中注明共享工作目录属软隔离。
- 其他 CLI / 自定义脚本：封装为接受 `--cwd`、`--prompt-file`、`--output-file` 的薄壳，把结果写入对应 `output_dir/response.md` 与 `timing.json`，即可直接接入 `grade.mjs` 与 `report.mjs`。

## 6. L3 盲评补判文件（`manual-grades.json`）

当 `grade.mjs` 存在 `NEEDS_REVIEW` 项时，将盲评子代理或人工结论写入 `<run-dir>/manual-grades.json`，再复跑 `grade.mjs` 自动合并：

```json
{
  "entries": [
    {
      "arm": "with_skill",
      "case_id": "case-1",
      "trial": 1,
      "bucket": "outcome_checks",
      "check_id": "clarity",
      "passed": true,
      "evidence": "盲评确认结论均附文件行号且无臆造"
    }
  ]
}
```
