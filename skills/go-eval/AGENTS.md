# go-eval

共同约束见 [../AGENTS.md](../AGENTS.md)。本文件只记本技能局部约定。

- 职责：跨宿主、跨模型的 Skill 评估与消融验证（L1 静态检查、物理隔离沙箱、基线复用、链式用例、分级评判、BLUF 简报）。
- 脚本运行前提：Node.js 22+ 原生 ESM，零第三方 npm 依赖，不污染安装目录。
- 套件与产物边界：评测包放在仓库 `evals/<skill-id>/`，跑批产物放在 `.tmp/evals/`，禁止在本技能目录内生成 workspace 或运行日志。
- 本地 Jev 约定：通过 `/v1/chat/completions` + `logprobs: true` 调用，选项写完整语义句，不可达或低置信度必须降级为 `NEEDS_REVIEW`。
