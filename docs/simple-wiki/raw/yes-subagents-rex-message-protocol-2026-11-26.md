---
class: material
ingested: true
integrated: true
metadata:
  title: Rex 消息协议决策记录
  created: 2026-11-26
  date: 2026-11-26
  state: 草案
  dispatch: ~
  source_path: docs/island/plans/2026-11-26-rex-message-protocol.md
---

# Rex 消息协议 Plan

## Problem Statement

在 Rex 里用多个 pane 跑 agent 编排时，子 pane 经常拿不到正确的编排者，或者找不到目标 pane，把消息发错。消息送进了对方的输入框却没有人按回车，对话就停在那里；偶尔还会报连不上 Rex socket，同样停住。

原有的 Rex workflow 只靠文字约束：消息必须单行、发送时记得回车、不按相似标签猜。这些约束管不住实际的 agent 行为。

## Solution

地址只由脚本从 Rex 读取、生成和校验，agent 只写正文。消息整条贴入对方输入框，贴入、回车和确认在一条命令内完成。接收方不依赖对方的消息，而是等一个确定会出现的结果文件，由一条 inbox pane 负责叫醒它。

## Further Notes

- 未决：「无 api socket 权限」的原始报错文本还没有拿到，沙箱拦截只是推测。根治可能要在 harness 的沙箱设置里豁免 rex，属于用户的本机配置。
- 未决：远程主机 `My Mini` 上的 Rex server 仍上报旧版本（api_revision 11，本机 19），方法列表里没有 `download_begin`。做跨 host 之前需要先升级。
- 依赖：脚本依赖 rex CLI、jq 和系统自带的 bash 3.2。bash 3.2 会把紧跟变量名的中文标点并进变量名，脚本里统一使用花括号写法。

## User Stories

1. 作为编排者，我希望消息头里的地址由脚本生成，以便不用手抄 ID，也不会把消息发给同名的 pane。
2. 作为编排者，我希望派遣后不必盯着对方的消息，以便结束回合等待，不被漏发的回车卡住。
3. 作为子 pane 里的 agent，我希望回报只需要执行一条命令，以便不会漏掉回车这类第二步。
4. 作为维护者，我希望目标不是 agent 输入界面时脚本拒绝发送，以便文字不会被当成命令执行，也不会替人做选择。
5. 作为维护者，我希望多条消息同时到达时互不干扰，以便并发回送不会粘连。

## Constraints

- C1 Rex 的位置层级是 session > window > block。界面上的 Tab 是 window，Pane 是 block，Session 在侧栏。（对话：阳桃 2026-11-26 确认口径）
- C2 标签不可靠：跨 window、跨 session 大量重名，也可能和 pane 实际运行的程序对不上。（repo 事实：本机实测）
- C3 环境变量里只有 `REX_BLOCK`，没有 `REX_SESSION`。（repo 事实）
- C4 子 pane 多为 Codex，编排者是 Claude Code。Codex 会向 Rex 上报程序状态，Claude Code 不上报。（repo 事实：本机实测）
- C5 沿用现有 subagent 的 STATUS 合同：执行类用 DONE / BLOCKED，审查类用 PASS / FAIL / BLOCKED。（repo 事实：yes-subagents 的 SKILL.md 与角色合同）
- C6 不把未就绪能力写成已有承诺，不用重型编排当默认路径。（全局约束：AGENTS.md）
- C7 关闭 session、window、block 需要用户明确要求。（repo 事实：原 workflow 的通讯边界）

## Implementation Decisions

- D1 地址只由脚本产生。脚本从 Rex 读取自己的位置；目标只在已知的 window 内按标签解析，并且必须唯一，否则停止并列出候选；也接受完整的 block ID。来源：故事 1，C1，C2，C3。
- D2 消息是文件，消息头是固定格式的地址区。生成请求时同时生成配对的回复文件，回复文件的 callback 指向发起请求的 pane。来源：故事 1，故事 3。
- D3 请求整条贴入对方输入框，多行原样保留；回复只送一行 STATUS 加文件路径；短消息走同一通道的单行形式。来源：对话（阳桃同意改用 paste）；实测 22.6KB、401 行内容完整；C5。
- D4 贴入、回车、确认在一条命令内完成。消息仍留在对方输入框时补发回车，最多两次；仍失败就报错，不整条重发。来源：故事 3。
- D5 发往同一个 pane 的发送方共用一把本机文件锁，把贴入和回车串行化。来源：故事 5；实测不加锁时并发消息被合并成一条并出现粘连，加锁后各自独立。
- D6 发送前检查目标仍在、运行的是 Claude Code 或 Codex、停在输入界面，不满足就拒绝。发送方必须是消息头里的 callback。来源：故事 4。
- D7 接收方不依赖对方的消息。派遣时登记要等待的回复文件，由发件 pane 下方一条标签为 inbox 的 pane 监视：文件就绪后，输入框里压着本线程的消息就替它回车，没有回送就代发一行通知，超时就发超时通知。来源：故事 2；对话（阳桃选定底部小 pane 的形态，并命名为 inbox）。
- D8 inbox 只判断文件是否存在、末行有没有状态、输入框首行是否以本线程标记开头。它不读取、不解析、不转发消息正文。输入框被其它内容占用时等两分钟后放弃并留下记录，不强行提交。来源：故事 4；对话（阳桃关注嵌入的恶意指令会不会被执行）。
- D9 回复方自己发送成功后，对应的等待随即结束，避免重复通知；文件就绪后先留出短暂的宽限期。来源：故事 2，故事 5。
- D10 同一个 window 只有一条 inbox，同时处理多条等待，空闲一段时间后自动退出。已经停止的 inbox pane 由用户手动关闭，脚本不代关。来源：C7。
- D11 连不上 Rex socket 时明确报错并提示可能是沙箱，不静默停住。来源：对话（阳桃反馈偶发 socket 权限报错）。
- D12 取得 fresh subagent 的 `/clear` 也走脚本，沿用同一套目标检查和锁。来源：repo 事实（原 workflow 用两步手工命令完成）。
- D13 脚本只覆盖本机 server。跨 host 的规则是本机当枢纽：本机送达、本机等待、本机取回；实现留待后续。来源：对话；C6。
- D14 技能版本升到 0.9.0。来源：全局约束（minor 由 Agent 决定）。

## Testing Decisions

- 只看外部行为：消息是否完整进入对方输入框并被提交、接收方是否被叫醒、等待是否正确结束。不测脚本内部实现。
- 在真实 pane 上做端到端验证，不写模拟测试。覆盖项：标签有歧义时拒绝、正常送达、回复方自己回报、没有回送时 inbox 代达、漏发回车时 inbox 替它回车、超时通知、并发短消息、目标是 shell 时拒绝、冒充发件人时拒绝、inbox 空闲后自动退出。
- 以上覆盖项已于 2026-11-26 在本机的 Claude Code 2.1.292 和 Codex 0.172.0 上通过。
- 尚未覆盖：目标正停在信任确认或权限选择菜单时的拒绝（难以稳定复现）；接收方是 Codex 且正忙时的排队行为。

## Out of Scope

- 跨 host 的实现，包括远程送达、远程状态事件和结果取回。
- 「大 session 内按需认领空闲 pane」的动态模型和登记表。阳桃仍在构思。
- Claude Code 会话之间不经过终端的直连消息通道。
- 在 harness 的沙箱设置里豁免 rex。
