---
handoff-version: 0.5
---

# Handoff Kanban

> [!IMPORTANT]
> 1. 从下方全局动态及关联文档恢复工作状态. 若索引含 ≥2 个课题组 (`## T<N>:`): **先**用 AskUserQuestion（各代号 + 一句话描述；须含「只看全局 / 我自己说」出口）等待用户选定; **选定前**不得派遣 explore、不得深读各组交接文档、不得复验某一组、不得自行开工. 选定后再对照工作区复验该范围. 不要催归档. 仅 0–1 个课题组时, 可直接派遣子代理（explore @haiku）复验.
> 2. 向用户简要说明当前状态与下一步，若引用的 commit、分支或文件已失效，或工作区存在文档未记录的改动，明确指出差异
> 3. 汇报后进入待命状态, 等待下一步安排

**现在：** `src/cache.ts` 默认 TTL 仍是 5 分钟，`src/legacy.ts` 尚未清理。
**下一步：** 把 `src/cache.ts` 改为 30 秒并删除 `src/legacy.ts`。
**阻塞：** 无。

[交接文档](.tmp/handoff/261201100000-shrink-cache-ttl.md)
