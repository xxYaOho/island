---
name: yes-designer
description: 在已有前端代码基础上落地 UI 页面：识别参考页面、建立实现基线、先复制再改 delta，并用结构与样式门禁验证。Use when the user asks to 参考/复制/沿用已有页面新增或修改页面、按原型或截图实现列表/表单页、或要求检查页面是否复用了既有结构。
metadata:
  version: 0.2.0
---

# Yes! Designer

把设计输入落到既有代码结构上。默认继承（`relation: inherit`）；不凭截图从零重写，`independent`、新建骨架或扩展共享组件必须经 Human 明确批准。

**阻塞式确认（Host ASK）**：baseline 草案、`prototype_diff` 未决项（含原型内部矛盾）、`independent` / 新建结构 / 共享组件改动及设计确认，必须经宿主提问能力拿到 Human 明确答复后才能 `approve`、`copy` 或改业务代码。沉默、超时自动继续、含糊附和（「先继续看看吧」等未答该问）一律视为未答复，保持阻塞；ANSWER 只能来自 Human。

## 项目工件

- `docs/island/designer/config.yaml`：预览启动命令（`preview.command`，不写死地址）、`router`、`viewport`、`dpr`、`stop_classes`（第三方组件根节点类名清单，S3 不递归其生成内部）
- `docs/island/designer/approvals.tsv`：Human 审批记录（绑定 baseline blob + HEAD，不靠对话记忆）
- `docs/island/designer/baselines/<id>.yaml`：实现基线
- `docs/island/designer/rules.yaml`：可机械检查的 grep 规则（可空）
- `.tmp/island/designer/rounds/`：每轮验证快照与报告（可再生）

## 阶段流程

### 1. ENTRY（识别与差异清单）

1. 项目尚无 `docs/island/designer/` 时运行 `designer init`。
2. 先读参考页面（`source_page` 的路由、页面文件与工程约定）；目标路由已存在则直接复用，不存在则在 `source_page` 同级模块下规划。原型与截图仅用于 `delta` 区域与数据，不得据此重写 skeleton。
3. 逐条梳理「原型差异清单」：新增元素、缺失元素、原型内部矛盾（如两处计数不一致，严禁自行取值）、语义变化；全部映射到 baseline 的 `prototype_diff`。
4. 输出 baseline 草案与待拍板问题，经 **Host ASK** 拿到 Human 明确答复后再进入后续步骤。

### 2. BASELINE（基线定稿与审批）

编写 `docs/island/designer/baselines/<id>.yaml`：
- `id`、`relation`（`inherit | independent`）、`target`（`route` / `files`）
- `source_page`（`route` / `files` / `commit`）与 `copy`（源文件到目标文件映射；`independent` 可省略）
- `delta_files`：允许改动的文件白名单（须含 `target.files` 与本页所需共享路由/mock，不得包含其他 baseline 的页面文件）
- `states`（`id` + `ready` 选择器）与 `regions`（`data-region` `id` + `role: preserve | delta`；`delta` 取最小区域，外框保留、局部修改用嵌套 `data-region` 表达）
- `prototype_diff`：`{ id, kind: structural-add | structural-remove | contradiction | semantics, detail, region?, signature?, status: decided | open, decision }`。`structural-add` 须写 `region` 与直接子元素签名（如 `div.toolbar-actions`，嵌套区域写 `region:<id>`）；存在任何 `open` 项时禁止 `approve`。

若参考页缺 `data-region`，先仅补属性再固定 `source_page.commit`。可先跑 `designer check --baseline <path>` 机械预检；经 Host ASK 拿到 Human 明确同意且所有 `prototype_diff` 为 `decided` 后，执行 `designer approve --baseline <path> --note "<Human 原话>"`。

### 3. BUILD（先复制再改 Delta）

1. `relation: inherit` 时先运行 `designer copy --baseline <path>`（校验审批 blob 未变，从 `source_page.commit` 复制源文件并生成 copy commit）。
2. 只修改 `delta_files` 内文件；保留复制来的 `data-region`，新增子区域补齐 `data-region`。越出基线须先提 DEVIATION 并由 Human 决定。

### 4. VERIFY（机械门禁与人工视觉验收）

在当前工作目录用 `config.yaml` 的 `preview.command` 后台启动预览服务，从输出读取本次实际地址并运行 `designer verify --baseline <path> --url <实际地址>`（结束后关闭本次启动的服务；禁止复用未知端口上既有服务以免连错工作区）：

- **S1 文件范围**：自批准 HEAD 起，改动全部落在 `delta_files` 内。
- **S2 区域存在**：每个 state 的 `ready` 与全部 `data-region` 可达。
- **S3 骨架一致**：`preserve` 区域骨架与参考页一致（子 `data-region` 记为 `{region}` 占位；命中 `config.yaml` `stop_classes` 的库组件只比根节点；`independent` 跳过）。
- **S4 样式探针**：`preserve` 区域根节点关键计算样式与参考页一致（`independent` 跳过）。
- **S5 规则**：`rules.yaml` 对目标文件的正则检查（可空）。
- **S6 原型差异声明**：`delta` 区域新增直接子结构须在 `prototype_diff` 中声明（`independent` 跳过）。

门禁失败按报告定位到具体区域修复并重跑；通过后交 Human 视觉验收（门禁不替代人工审美判断）。

## 命令与环境

需 Node ≥ 22；`init` 自动检查 `yaml`（可加 `--skip-install`），`verify` 首次需 `playwright` 与 Chromium（`pnpm exec playwright install chromium`，缓存目录不可写时设 `PLAYWRIGHT_BROWSERS_PATH`）。在目标项目根目录执行：

```bash
node <skill>/scripts/designer.mjs init [--skip-install]
node <skill>/scripts/designer.mjs check --baseline <path>
node <skill>/scripts/designer.mjs approve --baseline <path> [--note <text>]
node <skill>/scripts/designer.mjs copy --baseline <path> [--force]
node <skill>/scripts/designer.mjs verify --baseline <path> --url <url> [--headed]
node <skill>/scripts/designer.mjs status
```
