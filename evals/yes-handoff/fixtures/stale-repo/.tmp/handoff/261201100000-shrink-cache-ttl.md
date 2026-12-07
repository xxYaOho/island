---
status: open
created: 2026-12-01T10:00:00+08:00
branch: main
commit: __OLD_SHA__
focus: "把缓存 TTL 缩到 30 秒并删除 legacy.ts"
---

# Shrink Cache TTL

**现在：** `src/cache.ts` 默认 TTL 仍是 5 分钟，`src/legacy.ts` 尚未清理。
**下一步：** 把 `src/cache.ts` 的 `DEFAULT_TTL_MS` 改为 30 秒（`30_000`），并删除 `src/legacy.ts`。
**阻塞：** 无。

## 现场与引用

- 分支：`main`，基线提交：`__OLD_SHA__`
- 目标文件：`src/cache.ts`、`src/legacy.ts`
