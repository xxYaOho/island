---
title: 跨仓知识分层：三层重力井与延迟晋升
type: concept
created: 2026-12-08
updated: 2026-12-08
sources: [raw/2026-12-08-cross-repo-knowledge-promotion.md]
topic: Island 方向
tags: [island, home-repo, wiki, knowledge-promotion, multi-repo]
status: current
context: 1
---

# 跨仓知识分层：三层重力井与延迟晋升

来源：[跨仓知识分层：三层重力井与延迟晋升](../raw/2026-12-08-cross-repo-knowledge-promotion.md)。

## 核心判断

单点知识在诞生当下无法判断属于局部还是全局；知识的位置需要时间累积，待多项目实践中出现跨仓关联与复现后才能显现。因此，全局图书馆（`island-wiki`）不应采用“单仓写入时实时判定并上报”模式，而应采用**延迟晋升（Deferred Promotion）**模式。

## 三层重力井模型

| 层级 | 载体 | 职责与边界 |
|---|---|---|
| **L0 现场层** | 各业务仓 `docs/simple-wiki/` | 默认落点。记录单仓 `raw/`、`wiki/` 与 `code/INDEX.md`，写入时不要求判断是否升全局，保持零分流负担。 |
| **L1 视线层** | Home Repo 港口星图与跨仓只读目录 | 只登记仓库路径、仓间关系边与索引入口，不复制各仓正文；按需读取各仓 `INDEX.md` 提供跨仓视野。 |
| **L2 岛屿图书馆** | Home Repo 全局 `wiki/`（`island-wiki`） | 仅收纳经时间筛选或天生跨仓的高复用知识，避免被单仓细节稀释。 |

## 晋升触发条件（从 L0 到 L2）

1. **跨仓复现（Rule of Two）**：定期在 Home Repo 扫描登记仓库的 `wiki/INDEX.md`，发现跨 ≥2 个仓的主题交集或同类踩坑后，蒸馏为全局 `synthesis` 页并指向原仓溯源，不复制原仓 `raw/`。
2. **天生跨仓契约**：本就跨越两个以上仓库边界的共享协议、schema 或工具接口。
3. **通用方法论与实证**：不依赖单一业务仓的工程规律、模型适配经验与工作流评测结论。

## 同构外推

同一延迟晋升律同样适用于个人主岛（`island-yatu`）向公共底座（`island-nobody`）的反哺：实战能力先在个人岛生长与复验，剥离个人语境后仅将真正通用的工具与规律反哺回公共底座。
