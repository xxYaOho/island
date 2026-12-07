# Coding

消费已批准计划并组织编程施工。计划生产由 `go-spec` 负责；通用分派、飞轮、待机与 MAJOR 台账规则以 `SKILL.md` 为准（本文件不重复）。

```text
已批准计划（含验收合同）
  ↓
判断薄计划 / 厚计划
  ├─ 薄计划（单连贯路径） → Orchestrator 直接实施 → 直接验证（+ 按风险/需要走独立 critic-gate）
  └─ 厚计划（多 Milestone）→ 按 `waves.json` 推进 Wave（同 Wave 内文件互斥节点可并行派 `coder`，可按需派 `leaf`）→ 持久 gate 核验
  ↓
全部节点 PASS → 边界内轻量自清理（删除/合并存疑时派 scout）→ LEARNINGS 复盘 → 交付
```

## 1. 进入施工

开工前确认：
- 计划具备目标、边界与**验收合同**（每条成功标准对应可证伪检查 + 明确比较基线；不可机械验证项已标 Human 验收），缺少则退回 `go-spec` 补齐；
- 计划作者已完成 self-review，且 Human 已授权施工；
- **施工前 `critic-strict` 阈值（强模型松绑）**：
  - **厚计划**（含 Milestone 或跨阶段依赖）：默认须经作者之外 fresh `critic-strict` 取得 `PASS`；
  - **薄计划**：仅当命中高风险信号（不可逆操作、跨层/公共契约、数据迁移、安全敏感、或验证不透明）时强制进 `critic-strict`；局部、可逆且可由自动化测试/构建直接证伪的薄计划，直接进入实施并在汇报中记录跳过理由。

施工线程只接收批准计划、PASS 凭证与未关闭的 MAJOR 台账，不继承上游讨论 transcript。

## 2. 薄计划 vs 厚计划

厚薄按结构判断（不按改动行数）：
- **薄计划**：单条连贯路径，可整体直接验收 → Orchestrator 亲自实施与直接验证，不为分派而拆任务；完工后若存在回归或隐藏正确性风险，交独立持久 `critic-gate` 核验。
- **厚计划**：含多个 Milestone → 优先按 `go-spec` 产出的 `waves.json` 分波推进：每个 Milestone 向 `coder` 派发一次（不把内部 Task 扁平直派）；**同一 Wave 内且经校验文件范围互斥的 Milestone 可并行派发多个 `coder`**（建议独立 worktree/分支或严格锁死各自 `owned_paths`），整波全部通过 gate 后再解锁下游 Wave。`coder` 默认亲做，仅在收益明确时派 `leaf` / 调查角色并负责整合与统一验证。若薄计划实则暗含多阶段依赖，停止施工并回流 `go-spec`。

## 3. 节点交接与 Git 基线（厚计划）

- 每次只向 `coder` 交付当前 Milestone 切片（目标、验收、可动文件、下游承诺、Git 策略与开工 Git 基线：`HEAD` + 既有脏改动归属），禁止塞入后续节点或历史 transcript。可动文件内既有他人改动无法可靠隔离时不得开工。
- **节点间连续性**：当前 Milestone PASS 后，在进入下一节点前做一次显式决策——默认 `fresh`（仅带已确认接口与事实开新会话）；仅当下一节点明显依赖难以压缩的运行时/宿主上下文时选 `retain`，记录理由、保留范围并重设新边界。
- **原子提交与历史冻结**：`coder` 在 Milestone 内对已自验证的逻辑单元做本地追加提交（叶子不提交，默认不 push/不改写历史）；`STATUS: DONE` 要求全部 Milestone-owned 改动已提交、工作区只保留未变化的既有外部改动。进入 gate 后受审 `HEAD` 冻结，`FAIL` 修复以追加提交进入复核。

## 4. 持久 Gate 与偏差回流

一个批准计划只建一个持久 gate reviewer，跨全部节点与修正轮复用：
- 厚计划由 `coder` 实施 → Orchestrator 可直接兼任 gate；
- 薄计划由 Orchestrator 实施 → 若需 gate，必须创建独立 `critic-gate`。

`FAIL` 交回原执行者修正后回同一 reviewer；`PASS` 仅可携带非阻断 `UNVERIFIED`，由 Orchestrator 直接补证（补证暴露矛盾或改代码则恢复 gate）。若实施暴露出目标、范围、验收、设计或 Milestone 边界必须调整，立即停止施工并回流 `go-spec` 重审，重新批准后重建 gate 生命周期。

## 5. 收尾清理、`LEARNINGS` 复盘与交付

全部实施节点通过后，只在计划收尾执行一次：
1. **边界内轻量清理**：由 Orchestrator（或最后一个 `coder`）在本次计划实际触及的文件边界内检查残留调试代码、临时兼容分支与孤立产物；**凡涉及删除、合并或改写且安全前提非显然的目标，先派 `scout` 全仓核验，只执行 `SAFE` 项**，随后重跑整体验证并收口提交。无候选则直接跳过。
2. **`LEARNINGS` 复盘（衔接 Simple Wiki）**：汇总各节点 `coder` 上报的候选 `LEARNINGS`，去重并补证，主动向 Human 做简短复盘（每条一句话结论 + 背景/证据/适用范围；无新认识也明示）。仅将 Human 确认且具长期复用价值的内容按 `yes-swiki`（`raw -> wiki`）收录。
3. **最终交付**：核对 MAJOR 台账全部关闭（`RESOLVED` 或 `ACCEPTED`，若未关项实际阻断交付则按 `SKILL.md` Strict 流程处理）；向 Human 汇报最终结果、关键偏差、直接验证证据、未验证项与需人工决策事项，不复述子代理过程日志。
