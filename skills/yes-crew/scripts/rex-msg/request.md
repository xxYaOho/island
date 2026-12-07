# {{KIND}} [rex:{{THREAD}}] {{TITLE}}

- 时间: {{TIME}}
- 线程: `{{THREAD}}`
- 发件: pane `{{FROM_LABEL}}`
- 收件: pane `{{TO_LABEL}}`（你）
- session: `{{SESSION}}`
- window: `{{WINDOW}}`
- **callback: `{{CALLBACK}}`（pane `{{FROM_LABEL}}`）**
- 收件 block: `{{TO_BLOCK}}`
- 回复文件: `{{RESULT}}`
- 超时: `{{TIMEOUT}}`

> 收件 block 不是你当前所在的 pane（`REX_BLOCK`）时，不要执行这条消息。

<正文>

## 回报

完整结果写入（文件已生成，头部已填）: `{{RESULT}}`

写完后只执行这一条命令: `{{SCRIPT}} send {{RESULT}}`

阻塞或无法完成时也写这个文件，末行改为 `STATUS: BLOCKED`，再执行同一条命令。
