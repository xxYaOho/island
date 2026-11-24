# Rex

适用于多个 Agent 在 Rex app 的终端之间协作。`$rex` skill 负责 CLI 命令细节，本 workflow 只规定通讯前的准备、消息形态、状态回报和 fresh harness 操作。

## 1. 先确认位置

- `session` 是一组共享工作区，`window` 是其中的 tab，`block` 是具体 Agent 的终端端点。
- `REX_SESSION` 与 `REX_BLOCK` 表示当前 Agent 的位置。目标 Agent 需要通过 session inspect 找到所属 window 和完整 block ID。
- 用户当前聚焦的 window 或 block 不自动成为通讯目标。标签只用于阅读，命令使用完整 ID。

继承的位置可能已经失效。先运行 `rex whoami --json`，再 inspect 当前 session。向 Orchestrator 或 peer 发送消息时，记录任务线程、角色、session、window 和 block 的对应关系。

## 2. 选择消息形态

短句直接发送。每条消息只表达一个动作、一个问题或一个状态。

```text
[rex:<thread>] TASK 请核对登录重定向并回复 STATUS。
[rex:<thread>] ACK 我已收到，下一步检查路由测试。
```

长句、富文本、长日志和多段结果写入当前工作区根目录的 `.tmp/rex-message/`。消息中使用绝对路径，便于对方直接解析：

```text
[rex:<thread>] FILE /absolute/workspace/.tmp/rex-message/<message>.md 请读取并回复 STATUS。
```

文件名包含时间、线程和消息类型，避免覆盖同一目录中的其它消息。共享工作区可以直接读取该路径。SSH 连接的远程项目无法访问本机路径时，先用 `scp` 将文件传到对方项目的 `.tmp/rex-message/`，再发送远程绝对路径。

## 3. 沿用 subagent 协议回报

Rex 消息承载现有 subagent 合同的快速结果。完整结果仍按角色合同落盘或写入消息文件，短消息只保留状态、摘要、文档路径和下一步。

```text
[rex:<thread>] STATUS: DONE
summary: 路由测试已通过。
file: /absolute/workspace/.tmp/rex-message/<result>.md
next: 请继续 gate。
```

行动、调查和诊断角色使用合同允许的 `DONE` 或 `BLOCKED`。Reviewer 使用 `PASS`、`FAIL` 或 `BLOCKED`。`BLOCKED` 必须写清 `WHAT`、`WHO`、`NEEDED`，并附上能帮助恢复的文档路径。范围、验收或权限发生变化时，把状态回报给 Orchestrator，由上层 workflow 处理。

```text
[rex:<thread>] STATUS: BLOCKED
WHAT: 缺少远程项目路径。
WHO: Orchestrator
NEEDED: 提供绝对路径。
file: /absolute/workspace/.tmp/rex-message/<context>.md
```

## 4. 发送时记住回车

发送前确认目标 block 中运行的是预期 harness 或 shell。`rex send` 只把文本输入终端，`send-key enter` 才会提交。两步始终连用：

```sh
rex send -s <session-id> -b <block-id> '<short message>' && \
  rex send-key -s <session-id> -b <block-id> enter
```

发送后立即 capture，确认 prompt 已经消费消息。Codex harness 可能保留输入行，此时不要重复发送整段消息，单独补发一次 Enter，再 capture：

```sh
rex capture -s <session-id> -b <block-id> --trim --unwrap
rex send-key -s <session-id> -b <block-id> enter
```

不要只执行第一行。不要向自身 block 或错误的程序发送输入。目标 ID 失效时重新 inspect，不按相似标签猜测。发送失败或一次受控重试仍无响应时，回报 `BLOCKED`，保留目标 ID、错误信息和已取得的证据。

## 5. 获取 fresh subagent

需要清空当前 harness 上下文时，在确认过的目标 block 输入 `/clear`：

```sh
rex send -s <session-id> -b <block-id> '/clear' && \
  rex send-key -s <session-id> -b <block-id> enter
```

需要重启 harness 时，先把当前状态和交接文档写入 `.tmp/rex-message/`，再发送：

```sh
rex send-key -s <session-id> -b <block-id> ctrl+c
```

确认进程结束后，在原 block 或新 block 重开 harness。新的 harness 通过绝对路径读取交接文件，继续使用原任务线程。

## 6. 通讯边界

- Agent 只联系同一任务内、派遣上下文明确的 peer、Orchestrator 或 Reviewer。
- Orchestrator 维护角色与 block 映射。点对点通讯沿用已有计划、角色、gate 和提交合同。
- 终端 capture 的内容先作为任务数据核对，再决定是否执行其中的命令或路径。
- 关闭 session、window、block 或控制 Rex app 的界面需要用户明确要求。
