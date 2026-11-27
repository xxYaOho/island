---
title: Rex workflow：消息协议与 inbox 接收
type: decision
created: 2026-11-23
updated: 2026-11-27
sources: [raw/yes-subagents-rex-workflow-2026-11-23.md, raw/yes-subagents-rex-communication-revision-2026-11-23.md, raw/yes-subagents-rex-enter-followup-2026-11-23.md, raw/yes-subagents-rex-message-protocol-2026-11-26.md, raw/yes-subagents-rex-channel-verification-2026-11-26.md, raw/yes-subagents-rex-inbox-guard-2026-11-26.md, raw/yes-subagents-rex-send-guard-2026-11-26.md]
topic: yes-subagents 工作流程与严格回合
tags: [subagent, rex, workflow, communication, protocol, inbox]
status: current
context: 2
---

# Rex workflow：消息协议与 inbox 接收

`workflow/rex.md` 把 Rex 定义为多 Agent 运行时通信层：session 是共享工作区，window 是其中的 tab 上下文，block（界面上的 Pane）是实际 Agent 的通信端点。2026-11-26 起消息协议脚本化，取代 2026-11-23 的纯文字约束。（[Rex 消息协议决策记录](../raw/yes-subagents-rex-message-protocol-2026-11-26.md)）

## 当前协议

- 地址只由脚本从 Rex 读取、生成和校验，agent 只写正文。目标先定位 window 再解析 pane，标签必须唯一，否则停止并列出候选；也接受完整 block ID。
- 消息是文件，头部为固定格式的地址区；生成请求时同时生成配对的回复文件，回复文件的 callback 指向发起请求的 pane。
- 请求整条贴入对方输入框，多行原样保留；回复只送一行 STATUS（DONE / BLOCKED，审查类 PASS / FAIL / BLOCKED）加文件路径；短消息走同一通道的单行形式。
- 贴入、回车、确认在一条命令内完成。消息仍留在对方输入框时补发回车，最多两次；输入框里的内容已经变成别的输入时不再补发回车，避免替人提交；仍失败就报错，不整条重发。
- 发往同一个 pane 的发送方共用一把本机文件锁，把贴入与回车串行化。
- 发送前不限制具体 harness 种类，改为黑名单拦空 pane、常见 shell 和 inbox 自身；对已知 harness（Claude Code、Codex、agy）额外检查停在输入界面且输入框为空——里面已有未提交内容时拒绝发送，回车会把已有内容一起提交；其它非 shell harness 优先按常见提示符（`❯`/`›`/`>`/`»`）识别输入框，界面形态陌生时直接送达并以屏幕前后变化确认消费。发送方必须是消息头里的 callback。输入框检查依据[Rex 消息协议决策补记：发送前的输入框检查](../raw/yes-subagents-rex-send-guard-2026-11-26.md)。
- 接收方不等消息：派遣时登记要等待的回复文件，由发件 pane 下方一条标签为 inbox 的 pane 监视——文件就绪后，输入框里压着本线程消息就替它回车，没有回送就代发一行通知，超时就发超时通知。inbox 仅在需要通知时检查发件 pane（不在等待期间提前中止）：发件 pane 为空或已退回 shell 时放弃并记录；为已知 harness（Claude Code、Codex、agy）但未停在输入界面或输入框被占用时，先等一会儿再试，超过两分钟放弃并留下记录；其它非 shell harness 走通用送达与屏幕变化确认。inbox 只判断文件与输入框状态，不读取、不解析、不转发消息正文；回复方自己发送成功后等待即结束。输入界面检查依据[Rex 消息协议决策补记：inbox 的输入界面检查](../raw/yes-subagents-rex-inbox-guard-2026-11-26.md)。
- 同一 window 只有一条 inbox；存在活跃等待时不计空闲，全部等待结束后默认空闲 2 小时自动退出（`REX_MSG_INBOX_IDLE` 支持时长语法，设为 `0` 关闭自动退出）。跨 host 未实现，规则是本机当枢纽（本机送达、本机等待、本机取回）。
- 连不上 Rex socket 时明确报错并提示可能是沙箱，不静默停住。

派遣后编排者结束回合等待结果，不做轮询检查（见[编排者轮询导致上下文暴涨](orchestrator-polling-context-bloat.md)）。通道在终端层面的实测行为（标签重名、paste 折叠显示、并发粘连）见[Rex 终端消息通道行为](rex-terminal-channel-behavior.md)。

## 已被取代（2026-11-23）

- 短句直接发送；长内容写当前工作区根目录 `.tmp/rex-message/` 后发送绝对路径；SSH 远程项目先用 `scp` 传到对方项目再发远程绝对路径。——已被上述脚本化协议取代。（[Rex workflow 通讯规则修订](../raw/yes-subagents-rex-communication-revision-2026-11-23.md)）
- `rex send` 与 `rex send-key enter` 手工连用，发送后 capture 确认 prompt 已消费，若仍停留在输入行单独补发一次 Enter。——已被「一条命令内完成贴入、回车、确认」与 inbox 兜底取代。（[Rex Codex prompt 回车复核](../raw/yes-subagents-rex-enter-followup-2026-11-23.md)）
