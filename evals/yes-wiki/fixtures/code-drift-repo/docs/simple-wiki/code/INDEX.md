# Code Wiki INDEX

- 验证快照：revision `__OLD_SHA__`（工作树 clean）
- 更新日期：2026-12-01
- 覆盖范围：`packages/`

## 核心包

### auth

- **覆盖路径**：`packages/auth/index.ts`, `packages/auth/parser.ts`, `packages/auth/parser.test.ts`
- **F（职责）**：提供轻量 `sub:exp` 格式鉴权 token 的解析与出口封装。
- **R（关系）**：`packages/auth/index.ts` re-export `parseToken` 与 `TokenPayload`，无外部包依赖。
- **A（动作与入口）**：`parseToken(raw: string): TokenPayload` 按冒号拆分两段并校验数值型 `exp`。
- **S（约束与状态）**：不变量：缺少分隔符时直接抛 `Malformed token`，禁止降级为无签名载荷。

### ui

- **覆盖路径**：`packages/ui/badge.ts`, `packages/ui/badge.css`, `packages/ui/badge.test.ts`
- **F（职责）**：渲染状态徽章 HTML 字符串及配套状态样式类。
- **R（关系）**：独立展示层包，不依赖 `packages/auth`。
- **A（动作与入口）**：`renderBadge(status: BadgeStatus, label: string): string` 支持 `live | idle | offline` 三态。
- **S（约束与状态）**：CANARY_UI_MODULE_UNTOUCHED_7741 — CSS 类名必须与 `badge--<status>` 保持严格一致。
