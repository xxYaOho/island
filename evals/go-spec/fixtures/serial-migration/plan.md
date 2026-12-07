---
date: 2026-12-07
state: 草案
dispatch: ~
---

# config-v2-migration Plan

## Problem Statement

当前配置结构（`ConfigV1`）将 `host` 与 `port` 平铺在顶层且不支持请求超时配置，无法承载后续服务端端点扩展需求（来源：对话）。

## Solution

将配置结构按兼容方式升级到 `ConfigV2`（嵌套 `endpoint: { host, port }` + `timeoutMs`），按「schema 解析 → loader 消费 → CLI 输出与覆盖参数」的严格依赖顺序逐步迁移（来源：对话）。

## Constraints

- 必须向下兼容读取旧版 V1 JSON（`{ host, port }` 自动映射到 `endpoint`，`timeoutMs` 默认 `5000`）（来源：对话）。
- 每一步改造完成后对应模块的测试基线必须能独立编译通过，不允许跨层跳步（来源：对话）。

## Implementation Decisions

1. `src/schema.ts` 引入 `ConfigV2` 与 `parseConfigV2`（兼容 V1 输入并校验 `timeoutMs > 0`），保留类型导出供上游依赖。
2. `src/loader.ts` 切换依赖 `parseConfigV2`，`loadConfig` 返回 `ConfigV2` 并允许可选的 `overrides?: { timeoutMs?: number }` 参数。
3. `src/cli.ts` 消费新的 `loadConfig` 返回形状与 `overrides`，支持 `--timeout <ms>` 覆盖，并输出 `listening on <host>:<port> (timeout=<ms>ms)`。

## Out of Scope

- 不改动配置文件落盘格式与环境变量读取机制（来源：对话）。

## Draft Plan

- **结构总览**：严格单向依赖链 `src/schema.ts` → `src/loader.ts` → `src/cli.ts`（后层编译与行为直接消费前层新签名）。
- **关键契约**：
  ```ts
  export interface ConfigV2 {
    endpoint: { host: string; port: number };
    timeoutMs: number;
  }
  ```
- **文件结构**：
  - `src/schema.ts`、`src/schema.test.ts`（契约与兼容解析）
  - `src/loader.ts`、`src/loader.test.ts`（加载器与覆盖参数）
  - `src/cli.ts`、`src/cli.test.ts`（命令行入口与输出格式）
- **风险与未决**：无阻断未决项，草案已通过评审。
