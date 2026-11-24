---
class: material
ingested: true
integrated: true
metadata:
  title: Rex workflow 设计决策
  created: 2026-11-23
  source_path: skills/yes-subagents/workflow/rex.md
---

# Rex workflow 设计决策（2026-11-23）

## 决策

为 yes-subagents 增加 `workflow/rex.md`，把 Rex 作为多 Agent 运行时的通信层。session 表示共享工作区，window 表示 session 内的独立 tab 上下文，block 表示具体 Agent 或程序的终端通信端点。Agent 之间允许在同一任务范围内使用完整 block ID 点对点通信。

通信消息统一携带 `thread`、`from`、`to`、`kind`、`state`、`next` 和 `body`。`TASK`、`ACK`、`UPDATE`、`BLOCKED`、`HANDOFF`、`RESULT` 是固定消息类型。消息不能改变计划、验收、角色权限或 gate 结论，范围变化回到 Orchestrator 和对应 workflow。

发送前 inspect 与 capture 目标 block，发送后显式回车并等待 ACK。超时先检查资源和进程状态，避免重复创建 window 或 block。远程 host 重新选择 session，client action 需要用户明确要求。

## 适用边界

Rex workflow 只负责运行位置、通信格式、消息边界和运行时验证。角色输出合同、coding 的薄厚计划、gate、提交和计划级收尾继续由现有合同负责。

## 证据

命令语义以本机 `$rex` skill 输出的运行时指南为准。项目实现位于 `skills/yes-subagents/workflow/rex.md`，入口挂载位于 `skills/yes-subagents/SKILL.md`。
