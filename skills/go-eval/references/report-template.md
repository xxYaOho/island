# Report & Brief Contract

`report.mjs` 默认只产出两层纯 Markdown 结果，不生成重型 HTML Viewer。

## 1. 终端 BLUF 简报（stdout，目标 ≤ 35 行）

用于快速决策，必须包含：

1. **判词与一句话结论**：
   - `KEEP`：Candidate 结果显著优于 Baseline，或结果持平但显著降低 token / 耗时（减法消融成功）；
   - `TRIM`：结果与 Baseline 持平或更差且增加成本（说明当前规则多为 No-Op 或过度仪式）；
   - `REGRESS`：Candidate 结果较 Baseline 退化；
   - `INCONCLUSIVE`：仍有未关闭的 `NEEDS_REVIEW` 项，或复用了 `STALE` 基线且无法确证。
2. **总指标对比表**：
   - `Outcome Pass Rate`（决定有用性）
   - `pass^k`（同一用例多轮全部通过的一致性比例；单轮时等于用例级通过率）
   - `Process Obs`（独立观测列，不混入有用性）
   - `Avg Tokens / Duration` 及相对 Baseline 的 Delta
   - `Baseline Source`（`fresh` / `reused(valid)` / `reused(STALE)`）
3. **只展开需要行动的异常项**：
   - 相比 Baseline 产生胜负反转的用例；
   - Candidate 仍失败或 `SKIPPED_UPSTREAM` 的用例；
   - `NEEDS_REVIEW` 待补判清单（含 Jev 置信度）；
   - 无区分度检查预警（两臂均 100% 通过的检查，提示是否属 No-Op）。
4. **完整报告路径指针**：指向 `.tmp/evals/<run-id>/report.md`。

## 2. 完整落盘报告（`report.md`）

供按需追溯，不搬运完整 transcript：

1. **运行指纹**：`run_id`、`model`、`harness`、`trials`、各臂 `skill_hash`、基线复用路径与 `stale` 校验明细。
2. **用例矩阵**：按用例列出各臂 `outcome`、`pass^k`、`process`、链式来源（`live` / `frozen_seed` / `independent`）与耗时/token。
3. **逐项证据明细**：仅保留检查结果、简短证据摘录、Jev 归一化概率分布（如 `A:0.91 B:0.09`）及产物文件相对路径。
