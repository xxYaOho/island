---
title: Rex 终端消息通道行为
type: concept
created: 2026-11-26
updated: 2026-11-27
sources: [raw/yes-subagents-rex-channel-verification-2026-11-26.md]
topic: yes-subagents 工作流程与严格回合
tags: [rex, terminal, paste, concurrency, channel]
status: current
context: 2
---

# Rex 终端消息通道行为

Rex 消息协议依赖的终端通道实测行为。环境：本机 Rex server 0.1.0-preview.23（api_revision 19）、Rex app 0.1.0-preview.34，harness 为 Claude Code 2.1.292 与 Codex 0.172.0，均在真实 pane 上测得。协议如何使用这些行为见[Rex workflow：消息协议与 inbox 接收](rex-workflow.md)。（[Rex 终端消息通道实测记录](../raw/yes-subagents-rex-channel-verification-2026-11-26.md)）

## 位置与标签

- 环境变量只有 `REX_BLOCK`、`REX_SERVER`、`REX_BIN_DIR`，没有 `REX_SESSION`。
- `rex whoami --json` 给出 session_id、window_id、block_id，不给标签；标签要用 `rex block inspect <block> --json` 读取。`rex block ls` 不带 `-w` 时列出整个 session 的所有 pane。
- 标签在 window、session 之间大量重名，同一个 window 内也可以重名：实测 window 里四个 pane 标签全是默认的 `shell`，分别运行 Claude Code、Codex、Claude Code 和 zsh；另一个 window 里标着 `strict` 的 pane 实际运行的是 Claude Code。远程主机 `My Mini` 上，`coder-plus`、`strict` 是 session 名，不是 pane 标签。

## paste 事件

- `block.event` 支持 `{"type":"paste","payload":{"text":…}}`。调用必须用 `-s` 指定 session（传 pane ID 也可以）；把 pane ID 当作 `session_id` 写进参数体会被拒绝。
- 多行文本整块进入输入框，不回车不提交；回车后作为一条消息提交。22.6KB、401 行的内容，行数、首行、末行都与原文一致。paste 保留末尾换行不会触发提交，Claude Code 与 Codex 均已验证。
- Claude Code 把多行 paste 折叠显示为 `[Pasted text #N +N lines]`，Codex 对大体积内容显示 `[Pasted Content N chars]`；`rex send` 输入的文字在 Claude Code 里不折叠，多行内容逐行显示在输入框里。

## 回车与并发

- 发送方漏发回车时，消息停留在接收方输入框，harness 不会处理；把粘贴和回车拆成两条命令是漏发回车的主要来源。
- 接收方是 Claude Code 且正忙时，新提交的消息被 harness 排队，当前轮结束后处理；排队的消息在会话记录里以 `queue-operation` 入队，再作为 `attachment` 挂入当前轮。
- 两个发送方同时 paste 并回车、不加锁：3 轮（含 2 轮每条 22KB）都被合并成一条用户消息，内容没有丢、行没有穿插，但首条的末行与次条的开头粘成一行。用目录创建作为文件锁把 paste 与回车串行化后，2 轮都是各自独立的消息。

## 输入界面识别

- Claude Code 在空闲和忙碌时，输入框下方都有一条横线；目录信任确认菜单没有这条横线。
- Codex 在空闲和忙碌时，输入框下方都有快捷键提示（`for agents`、`for shortcuts`），忙碌时上报状态为 `working`。
- Antigravity CLI（实测 `agy` 1.5.18）：`foreground.name` 为 `agy`，输入框以 `>` 开头且上下各有 `───` 分隔线；空闲时输入行内带模式占位提示（如 `Auto mode: edits & safe commands auto-approved (shift+tab to cycle)`），忙碌时为裸 `>`。实测未提交草稿可被识别并拦截，空闲占位识别后可正常送达并确认消费。
- 未知非 shell TUI harness：不能假设固定提示符或占位文案；先在屏幕底部 8 行探测 `❯`/`›`/`>`/`»` 提示符行变化，无匹配时退化为对比发送/回车前后屏幕末尾 10 行快照 diff，已在带自定义占位符提示符和无提示符盒框 TUI 两种真实 pane 上通过验证。
- Claude Code 会在运行中裁掉较早的终端回滚，事后抓屏拿不到完整对话；会话自身的记录文件保存了模型实际收到的原文。

## 程序状态

- Codex 通过 OSC 7501 向 Rex 上报状态，观察到 `idle`、`working` 和 `done`（完成一轮之后）；Claude Code 不上报状态，`program_status` 返回空记录。

## 其它

- 非交互方式启动的 Claude Code 拿不到模型配置，显示 Not logged in，不调用模型；用户从登录 shell 启动的 pane 则可以。配置的具体来源没有定位到。
- 系统自带的 bash 3.2 会把紧跟变量名的中文标点并进变量名，报「未绑定的变量」；带花括号的写法不受影响。
- 等待窗原型和脚本内置的 inbox 都在真实 pane 上验证了三条路径：对方漏发回车时替它回车、没有回送时代发通知、超时通知；inbox 空闲后自行退出，pane 随之关闭。
