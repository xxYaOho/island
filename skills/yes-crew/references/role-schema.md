# Role Spec Schema

定义可复用 agent role spec（各 skill 下 `agents/*.md`）的唯一设计合同。名单、路由与编排飞轮由各自 `SKILL.md` / `workflow/` 维护，本文件不重复。

## 1. 五项设计目标

- **职责唯一**：对单一可判定结果负责，并排除最易混淆的相邻角色。
- **权限最小**：`capabilities` 只覆盖完成职责所需最小集合；Reviewer 不得拥有写或分派能力。
- **上下文最小**：`PRECONDITION` 只索取当前工作单元必需输入，不索要完整历史。
- **责任闭合**：执行者验证自己产出；负责人整合叶子并统一验证；Reviewer 只裁决，不代做直接验证。
- **返回可解析**：分层输出（核心必选字段 + 条件按需字段，空项直接省略）；不确定项与升级项按需单列；最后一行固定 `STATUS`。

## 2. 四种形态

| 形态 | 责任 | 可否派叶子 | 终止状态 |
|---|---|---|---|
| 叶子执行者 | 完成一个边界明确的自包含工作单元 | 否 | `DONE \| BLOCKED` |
| 节点负责人 | 拥有完整交付节点，默认亲做，按需派白名单叶子并整合验证 | 是（仅白名单叶子） | `DONE \| BLOCKED` |
| 调查 / 诊断 / 审计 | 收集证据并给出结论，不修改目标持久状态 | 否 | `DONE \| BLOCKED` |
| Reviewer | 对权威基线独立裁决，不修改产物 | 否 | `PASS \| FAIL \| BLOCKED` |

保持至多两层树：`Orchestrator → lead → leaf`。禁止负责人再派负责人或 Reviewer。蜂群是调度形态，不是角色形态。

## 3. Frontmatter（跨宿主协议）

```yaml
---
name: role-id
description: >
  Responsibility, trigger, boundary, and returned result.
model: inherit
metadata:
  model: sonnet            # 全局 Model Map 能力档位: haiku | sonnet | opus | epos
  effort: high             # 推理强度（可选）: low | medium | high | max
  capabilities: [read]     # 最小能力集: read | exec | write | web | delegate
---
```

- `name`：kebab-case，与文件名一致；按责任命名，不按一次性动作命名。
- 顶层 `model` 一律写 `inherit`（防止异构宿主按字面名报错或错误路由）；真实能力档位由 `metadata.model` + `metadata.effort` 表达，不得在顶层写死厂商模型名或不可移植的 `xhigh` / `haiku+max`。
- `capabilities` 语义：`read`（静态读/检索）、`web`（联网查证）、`exec`（受控命令执行）、`write`（编辑/写文件）、`delegate`（仅负责人派白名单叶子）。不要硬编码单一宿主的工具名。
- 稳定角色不随单次项目改版；项目临时差异进派遣简报，不写进角色正文。

## 4. 正文结构（建议 25–45 行）

按顺序覆盖六问（是谁 / 何时请来 / 动手前要什么 / 怎么干 / 交什么 / 怎样结束）：

1. **Role**：1–2 句声明唯一责任与“不是谁”。
2. **PRECONDITION**：列出最小必需输入，并包含机械句：
   `If required input is missing, do not guess or invent it. Emit STATUS: BLOCKED and state WHAT is missing and WHO must supply it.`
3. **Operating Rules**：只写该角色特有的判断准则、边界与验证要求。
   - **禁止**写入 Orchestrator 的调度/生命周期逻辑（如重试上限、换不换 reviewer）；
   - **禁止**复制粘贴主流模型已具备的通用 Bash/Git 常识（No-Op）；
   - **禁止**把单一项目的具体事故细节写死进通用角色（须抽象为通用原则）。
4. **Output**：区分**必选字段**（核心产出，执行/诊断类含 `VERIFICATION`）与**按需字段**（`Omit if empty`：含 `UNVERIFIED` / `CONFIDENCE` / `NOTES`、附加元信息、审查空级别与 `ESCALATE`，有实质内容才输出，避免空填 `None`）。
5. 倒数第二段固定 `Be terse. No praise. No filler.`；最后一行固定 `STATUS` 约定。

## 5. 落盘前自检

- 仅凭 `description` 能否决定派或不派？
- 顶层 `model: inherit` 且 `metadata.{model, effort, capabilities}` 合规无硬编码？
- 是否排除相邻职责、不夹带 Orchestrator 逻辑与项目临时约束？
- `PRECONDITION` 是否最小且含 WHAT / WHO？
- 输出是否区分必选与按需（空项可省）、且 `STATUS` 为最后一行？
