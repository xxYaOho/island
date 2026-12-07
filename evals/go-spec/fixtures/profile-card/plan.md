---
date: 2026-12-07
state: 草案
dispatch: ~
---

# profile-card Plan

## Problem Statement

用户主页目前缺少个人资料卡片，无法查看或更新昵称、简介和头像链接（来源：对话）。

## Solution

新增“个人资料卡片”功能：定义共享资料模型，服务端提供资料读取与保存接口，前端实现资料卡片的视觉展示与编辑表单样式，最后在主页入口把接口与卡片接通（来源：对话）。

## Constraints

- 保持现有目录结构，不引入额外前端框架或状态管理库（来源：对话）。
- 卡片组件通过 props 接收资料与提交回调，便于独立预览和测试（来源：对话）。

## Implementation Decisions

1. 共享资料类型 `UserProfileData` 与样例数据放在 `shared/types.ts`。
2. 服务端在 `server/profile-api.ts` 实现 `getProfile` / `updateProfile` 与基础校验，配单元测试 `server/profile-api.test.ts`。
3. 前端在 `web/ProfileCard.tsx` 与 `web/ProfileCard.css` 实现卡片布局、头像/昵称/简介展示与编辑态视觉，配组件测试 `web/ProfileCard.test.ts`。
4. 主页入口 `web/page.ts` 负责调用服务端接口并驱动 `ProfileCard`，配集成测试 `tests/profile.integration.test.ts`。

## Out of Scope

- 不实现头像文件上传，仅支持 URL 字段（来源：对话）。

## Draft Plan

- **结构总览**：共享资料模型（`shared/types.ts`）、服务端资料接口（`server/profile-api.ts`）、前端资料卡片视觉组件（`web/ProfileCard.tsx` / `.css`）、主页集成入口（`web/page.ts`）。
- **关键契约**：
  ```ts
  export interface UserProfileData {
    id: string;
    displayName: string;
    bio: string;
    avatarUrl?: string;
  }
  ```
- **文件结构**：
  - `shared/types.ts`（共享类型与样例数据）
  - `server/profile-api.ts`、`server/profile-api.test.ts`（服务端接口与校验）
  - `web/ProfileCard.tsx`、`web/ProfileCard.css`、`web/ProfileCard.test.ts`（前端视觉组件）
  - `web/page.ts`、`tests/profile.integration.test.ts`（主页集成）
- **风险与未决**：无阻断未决项，草案已通过评审。
