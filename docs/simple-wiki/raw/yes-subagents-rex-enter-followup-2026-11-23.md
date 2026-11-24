---
class: material
ingested: true
integrated: true
metadata:
  title: Rex Codex prompt 回车复核
  created: 2026-11-23
  source_path: skills/yes-subagents/workflow/rex.md
---

# Rex Codex prompt 回车复核（2026-11-23）

## 观察

在同一 Rex window 的两个 Codex block 中，`rex send` 与紧随其后的 `rex send-key enter` 有时会让消息停留在 prompt 输入行。capture 可以确认消息是否已经被 harness 消费。

## 规则

发送后立即 capture。若原文仍停留在输入行，保持原消息不变，单独再发送一次 Enter，再次 capture。不要重复发送整段消息，避免重复任务。该规则已写入 `skills/yes-subagents/workflow/rex.md`。
