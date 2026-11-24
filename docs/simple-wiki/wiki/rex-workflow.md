---
title: Rex workflow：Agent 通信与运行位置
type: decision
created: 2026-11-23
updated: 2026-11-23
sources: [raw/yes-subagents-rex-workflow-2026-11-23.md, raw/yes-subagents-rex-communication-revision-2026-11-23.md, raw/yes-subagents-rex-enter-followup-2026-11-23.md]
topic: yes-subagents 工作流程与严格回合
tags: [subagent, rex, workflow, communication]
status: current
context: 1
---

# Rex workflow：Agent 通信与运行位置

`workflow/rex.md` 把 Rex 定义为多 Agent 的运行时通信层。session 是共享工作区，window 是其中的 tab 上下文，block 是实际 Agent 的通信端点。工作流只保留定位所需的最小说明，CLI 命令细节交给 `$rex` skill。

短句直接发送。长句、富文本、长日志和多段结果写入当前工作区根目录的 `.tmp/rex-message/`，消息发送绝对路径。SSH 远程项目先用 `scp` 将文件传到对方项目，再发送远程绝对路径。

Rex 消息沿用 subagent 协议，快速发送 `STATUS: DONE | BLOCKED` 或 Reviewer 的 `PASS | FAIL | BLOCKED`，并附摘要、相关文档和下一步。`rex send` 与 `rex send-key enter` 必须连用，发送后 capture 确认 prompt 已消费。若原文仍停留在输入行，单独补发一次 Enter，避免重复发送整段消息。`/clear` 或发送 `ctrl+c` 后重开 harness 可获取 fresh subagent。
