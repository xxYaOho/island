---
class: material
ingested: true
integrated: true
metadata:
  title: Rex 消息协议决策补记：inbox 的输入界面检查
  created: 2026-11-26
  source_path: docs/island/plans/2026-11-26-rex-message-protocol.md
---

# Rex 消息协议决策补记：inbox 的输入界面检查（2026-11-26）

## 决策

inbox 在替发件 pane 按回车或输入通知之前，先检查它运行的是 Claude Code 或 Codex，并且停在输入界面上。不满足时 inbox 不操作它：先等一会儿再试，超过两分钟放弃并留下记录。运行其它程序的 pane 直接放弃。

## 理由

在信任确认、权限选择这类菜单上，回车等于替人做选择；在普通 shell 里，输入的文字会被当作命令执行。发送路径已经有同样的检查，inbox 是第二条通向同一个输入框的路径，需要同样的约束。

## 验证

- 在真实 pane 上把一条等待指向普通 shell pane：inbox 记录「lead pane 跑的是 zsh」，放弃该等待，没有向它输入任何内容。
- 加入这项检查之后重跑没有回送时的代达路径，发件 pane 仍被正常叫醒。
