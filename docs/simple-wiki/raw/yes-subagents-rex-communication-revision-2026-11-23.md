---
class: material
ingested: true
integrated: true
metadata:
  title: Rex workflow 通讯规则修订
  created: 2026-11-23
  source_path: skills/yes-subagents/workflow/rex.md
---

# Rex workflow 通讯规则修订（2026-11-23）

## 修订

Rex workflow 的重点收窄为 Rex app 中的 Agent 通讯准备与注意事项。session、window、block 只保留定位所需的最小说明，命令细节交给 `$rex` skill。

短句直接发送。长句、富文本、长日志和多段结果写入当前工作区根目录的 `.tmp/rex-message/`，消息只发送绝对路径。SSH 远程项目无法读取本机路径时，先用 `scp` 将文件传到对方项目，再发送远程绝对路径。

Rex 消息沿用 subagent 既有协议，通过 `STATUS: DONE | BLOCKED` 或 Reviewer 的 `PASS | FAIL | BLOCKED` 快速回报，并附摘要、相关文档和下一步。`rex send` 与 `rex send-key enter` 视为一个动作。`/clear` 可获取 fresh subagent，发送 `ctrl+c` 后重开 harness 也可建立 fresh 上下文。
