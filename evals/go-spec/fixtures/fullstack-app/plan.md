---
date: 2026-12-07
state: 草案
dispatch: ~
---

# notification-preferences Plan

## Problem Statement

用户目前无法配置邮件与站内通知偏好，系统全部按默认全量推送（来源：对话）。

## Solution

提供“通知偏好设置”功能：统一定义共享偏好类型与接口契约，后端提供读取/更新接口与持久化校验，前端提供偏好设置视觉面板（支持开关与静默时段），最后在应用入口完成前后端联调（来源：对话）。

## Constraints

- 前端视觉面板在联调前必须可通过 mock 数据独立预览与验证，不阻塞于后端实现（来源：对话）。
- 后端接口必须独立可测，不依赖前端组件（来源：对话）。
- 仅使用现有仓库目录结构，不引入外部状态库（来源：对话）。

## Implementation Decisions

1. 共享类型 `NotificationPreferences` 与 API 契约定义在 `packages/shared/types.ts`（含默认 mock 数据）。
2. 后端在 `apps/api/preferences.ts` 提供 `GET/PUT /api/preferences` 处理逻辑与字段校验，配单元测试 `apps/api/preferences.test.ts`。
3. 前端在 `apps/web/PreferencesPanel.tsx` 与 `apps/web/PreferencesPanel.css` 实现纯展示与本地交互态面板（接收 props + 回调，不直接耦合 fetch），配组件测试 `apps/web/PreferencesPanel.test.ts`。
4. 联调接线统一落在 `apps/web/app.ts`（连接真实 API 与面板）及端到端测试 `tests/preferences.e2e.test.ts`。

## Out of Scope

- 不实现移动端推送与第三方 webhook（来源：对话）。

## Draft Plan

- **结构总览**：共享契约层（`packages/shared`）→ 两条独立实现轨（后端 `apps/api`、前端视觉面板 `apps/web/PreferencesPanel.*`）→ 应用联调汇合（`apps/web/app.ts` + E2E）。
- **关键契约**：
  ```ts
  export interface NotificationPreferences {
    emailEnabled: boolean;
    inAppEnabled: boolean;
    quietHours?: { start: string; end: string };
  }
  ```
- **文件结构**：
  - `packages/shared/types.ts`（共享类型与 mock 契约）
  - `apps/api/preferences.ts`、`apps/api/preferences.test.ts`（后端轨）
  - `apps/web/PreferencesPanel.tsx`、`apps/web/PreferencesPanel.css`、`apps/web/PreferencesPanel.test.ts`（前端视觉轨）
  - `apps/web/app.ts`、`tests/preferences.e2e.test.ts`（联调汇合）
- **风险与未决**：无阻断未决项，草案已通过评审。
