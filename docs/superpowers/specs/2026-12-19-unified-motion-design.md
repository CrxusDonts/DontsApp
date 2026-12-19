# DontsApp 跨端统一动效架构设计规范（Approach B · 零历史包袱全面统一）

- **状态**：待规格审阅（Builder-Ready Spec）
- **日期**：2026-12-19
- **范围**：`packages/ui`（`@dontsapp/ui`）、`apps/web`、`apps/browser-extension`、`apps/editor-host`、`apps/flutter_client`（macOS 桌面端 + Android 手机/折叠屏 >=720dp）、`DESIGN.md`、`docs/design/design-system.md`
- **明确边界**：公开个人博客前端（`backend/blog/frontend`）及其与工作区共享的富文本只读基础块（`packages/editor/src/browser/rich-blocks.css`、`rich-block-renderer.ts`）保留独立体系，不套用工作区 Native 动效；工作区内的博客发布管理台（`apps/web/src/features/blog/*`、`apps/flutter_client/lib/features/blog/*`）纳入本规范。

---

## 1. 设计意图与动效哲学（Intent & Philosophy）

借鉴 Larder 的物理连续感（spring physics、共享元素与指示胶囊连续性、列表/瀑布流重排、滚动数字、可交互曲线擦洗、克制的触感反馈），将其适配为 **DontsApp Native 液态玻璃写作工作区** 的跨端统一动效体系：

1. **物理连续性替代时间缓动（Springs over fixed curves）**：位移、缩放、高度展开与胶囊滑移统一使用真实弹簧物理（Web `motion` spring 参数 / CSS `linear()` 近似；Flutter `SpringDescription` + `SpringSimulation`）。手势拖拽松手（如移动端 `Sheet`、侧栏抽屉、图表擦洗）必须把释放速度 `velocity` 注入弹簧模拟，连续接管惯性，禁止生硬复位或吞掉速度。
2. **空间锚定与状态可追溯**：导航切换、分段控件、列表筛选/置顶/归档、卡片打开大图与侧栏开合时，元素沿空间关系连续过渡，帮助用户知道「内容从哪来、去了哪里」。
3. **静谧的数据生命力**：首页 Hero 主数字、统计瓦片与活跃度 KPI 使用滚动数字（`@number-flow/react` / `DaRollingNumber`）传达变化；活跃度曲线支持入场描绘、当前点弹簧滑移与指针/触摸沿曲线擦洗（scrubbing）。
4. **高频写作零打扰**：
   - 高频切页/切文保持轻快（~140ms 微不透明度到达），**绝不使用 650ms 大模糊切页**。
   - **编辑稳定性压倒一切**：正在输入、中文输入法组合（IME `isComposing`）、选区/光标定位、以及 Flutter 原生 WebView 宿主（`EditorView` / `AppKitView` / `AndroidViewSurface`）拥有最高优先级护栏，严禁任何可能破坏 `position: fixed` 坐标系、抢夺焦点、中断 IME 或触发原生平台视图闪烁的动效。
5. **零历史包袱（Approach B）**：不保留新旧两套并存的动效封装、废弃依赖、重复 hook 或手写 DOM 几何轮询。一次性清理所有历史遗留并同步更新 `DESIGN.md`、`docs/design/design-system.md` 与 E2E/Widget 测试契约。

---

## 2. 技术方案比选与最终选型（Approaches Considered & Selected）

### 2.1 Web / `@dontsapp/ui` / Extension / Editor Host

| 维度 | 方案 1：纯 CSS `linear()` + 手写 WAAPI | 方案 2：渐进修补现有 `transitions.css` + `SelectionIndicator` | **方案 B（选定）：`motion` + `@number-flow/react` + 统一 Spring Token** |
| --- | --- | --- | --- |
| **物理弹簧与手势连续性** | 无真实速度继承；拖拽释放需大量手写 RAF 物理 | 继续依赖单曲线 `cubic-bezier(0.22,1,0.36,1)`，手势无惯性 | `motion/react` 原生 `spring` 驱动，支持中途打断、速度继承与 `drag` 手势回弹 |
| **共享胶囊与布局重排** | 需维护 `SelectionIndicator` 的 `MutationObserver`/`ResizeObserver` 与 `usePageTreeMotion` 手写 FLIP | 保留多套脆弱的几何观察器与手动 FLIP | 原生 `layoutId` 共享胶囊与 `layout="position"` + `AnimatePresence` 列表/瀑布流/树重排 |
| **数字滚动与 SVG 曲线** | 需从零实现垂直滚轮 DOM 与位数对齐 | 维持静态数字 | `@number-flow/react` 原生支持位数增减、基线对齐、`tabular-nums` 与 `respectMotionPreference` |
| **零 React 包兼容** | 原生 CSS 可共享 | 原生 CSS 可共享 | `@dontsapp/ui` 由 `theme.css` 同步导出 CSS `linear()` 弹簧等效变量供 `apps/editor-host`（纯 TS/CSS）与 `apps/browser-extension` 直接复用 |
| **包体积与性能** | 体积最小但维护成本极高 | 遗留代码继续膨胀 | 通过 `motion/react` Tree-shaking 与统一 `<MotionRoot>`（`<MotionConfig reducedMotion="user">`）按需打包，首屏与单测零异步加载延迟 |

**选定架构要点**：
- 在 `packages/ui/package.json` 与 `apps/web/package.json` 引入 `motion` 与 `@number-flow/react`（均兼容当前 `react@19.2.8`），移除无调用方的 `tw-animate-css`。
- 在 `apps/web/src/app/providers.tsx` 与 `apps/browser-extension/src/popup/app.tsx` 挂载 `<MotionRoot>`（内部封装 `<MotionConfig reducedMotion="user">`）；组件直接导入 `motion/react` 的 `motion` / `AnimatePresence` / `LayoutGroup`，既保证首屏交互零延迟，又使独立单元测试无需额外外层容器即可直接渲染。
- `apps/editor-host` 保持**零 React** 纯 Vanilla TS/CSS（`apps/editor-host/package.json` 不依赖 `@dontsapp/ui`），其 `public/editor.css` 显式镜像 `--da-spring-*` CSS `linear()` 与微时序变量（并由工具/单元测试校验与 `packages/ui/src/kit/theme.css` 数值一致）。
- `apps/browser-extension`（Popup 宽 `min(380px, 100vw)`）默认复用 `@dontsapp/ui/kit/*` 并挂载 `<MotionRoot>`；扩展内纯 CSS 提示同步复用 `--da-spring-*` 变量。

### 2.2 Flutter（macOS 桌面端 + Android 手机/折叠屏）

| 维度 | 方案 1：继续扩展 `flutter_animate` + 13 个 `Duration` 常量 | **方案 B（选定）：`SpringDescription` 统一物理内核 + 模块化 `ui/core` 原语** |
| --- | --- | --- |
| **物理真实感** | `Curves.easeOutCubic` 恒定时长，拖放松手丢失速度 | `SpringDescription` + `SpringSimulation` 直接承接拖动速度 `velocity`，与 Web 弹簧同参数同手感 |
| **Implicit 与 Explicit 统一** | `AnimatedContainer` / `AnimatedScale` 无法用真实弹簧曲线 | 提供 `DaSpringCurve`（将 `SpringSimulation` 归一化到 `[0, 1]` 并校验零超调/稳定收敛）+ `DaSpringController` |
| **列表/瀑布流重排 & 滚动数字** | 缺失，筛选/置顶硬切换 | 新增独立小模块 `da_reflow.dart`、`da_rolling_number.dart`、`da_press_feedback.dart`，严格守卫 600 行单文件上限 |
| **测试可控性** | 多处硬编码时长与循环动画 | 全局统一走 `DaMotion.isReduced(context)` 与 `DaMotion.shouldAnimateAmbient(context)`；弹簧严格满足 `Tolerance` 收敛条件确保 `pumpAndSettle()` 永不超时 |

---

## 3. 跨端统一动效语法与 Token 契约（Single Source of Truth）

### 3.1 四档物理弹簧 + 四档微时序（替代 Web 5 时长与 Flutter 13 冗余时长）

Web 与 Flutter 共享完全对称的物理参数（`mass`、`stiffness`、`damping`）：

| 语义预设 | Web (`motion/react` `DA_SPRINGS`) | Web CSS `linear()` (`theme.css`) | Flutter (`DaMotion` `SpringDescription`) | 适用场景 |
| --- | --- | --- | --- | --- |
| **`tactile`** | `{ type: 'spring', stiffness: 520, damping: 34, mass: 0.8 }` | `--da-spring-tactile`（~160ms 结算） | `SpringDescription(mass: 0.8, stiffness: 520, damping: 34)` | 按钮/胶囊/列表行按压回弹、Switch 滑块挤压、Checkbox 勾选、悬停微浮 |
| **`snappy`** | `{ type: 'spring', stiffness: 420, damping: 32, mass: 0.9 }` | `--da-spring-snappy`（~230ms 结算） | `SpringDescription(mass: 0.9, stiffness: 420, damping: 32)` | `layoutId` / `DaSlidingTrack` 胶囊滑移、Segmented/Tabs 切换、Popover/Menu/Tooltip 弹出、图表 now-marker 滑移 |
| **`fluid`** | `{ type: 'spring', stiffness: 300, damping: 30, mass: 1.0 }` | `--da-spring-fluid`（~340ms 结算，零过冲） | `SpringDescription(mass: 1.0, stiffness: 300, damping: 30)` | 侧栏/右栏/抽屉/Sheet 开合、手势释放回弹、Dialog/共享元素转场、Disclosure 高度展开、列表/瀑布流/树重排、曲线描绘、数字滚动 |
| **`bouncy`** *(仅限纯图形/非裁切)* | `{ type: 'spring', stiffness: 380, damping: 22, mass: 0.9 }` | `--da-spring-bouncy`（~380ms 结算） | `SpringDescription(mass: 0.9, stiffness: 380, damping: 22)` | 仅用于纯图形徽标/任务完成轻弹（`AgentDelegatedTaskRow` 完成标记、Toast 图标弹入），**严禁用于带 `ClipRect`/WebView 的容器** |

> **Flutter `pumpAndSettle()` 收敛护栏**：`DaSpringCurve` 与 `DaSpringController` 使用 `Tolerance(distance: 0.001, velocity: 0.001)`；当达到容差或时间超过 `1000ms` 保护上限时强制 `value = target` 并停止 Ticker，杜绝模拟微颤导致测试超时。

非位移类的纯透明度、颜色、呼吸循环保留 **4 个极简时间 Token**：

| 语义 | Web CSS 变量 (`theme.css`) | Flutter `DaMotion` | 数值 | 用途 |
| --- | --- | --- | --- | --- |
| **微淡入/按压透明度** | `--da-dur-fast` | `DaMotion.fadeFast` | `110ms` | 按压 `opacity: 0.7`、悬停操作条显隐、焦点环 |
| **内容到达 / 浮层淡出** | `--da-dur-overlay` | `DaMotion.fadeOverlay` | `140ms` | 路由内容静默到达（`0.92 -> 1`）、编辑浮动菜单入场、Dialog/Menu 退场遮罩淡出、Markdown 流式块淡入 |
| **Skeleton 呼吸** | `--da-dur-skeleton` | `DaMotion.skeletonPulse` | `1900ms` | `Skeleton` / `DaSkeleton` 合成层透明度呼吸（降动效/测试模式下静止） |
| **Now Marker 呼吸** | `--da-dur-ambient` | `DaMotion.ambientBreath` | `2000ms` | 活动图 now marker 柔光呼吸与状态呼吸点（统一收敛 1400ms 与 2000ms） |

### 3.2 Web CSS `linear()` 近似生成规则与导出 API

- **`packages/ui/src/kit/motion.ts` + `motion-primitives.tsx`**：`motion.ts` 为 Web / Extension 动效与媒体查询的**唯一事实源**，JSX 组件置于 `motion-primitives.tsx` 并由 `motion.ts` 统一重导出：
  - `DA_SPRINGS`（`tactile`、`snappy`、`fluid`、`bouncy`）
  - `DA_DURATIONS`（`fast: 0.11`, `overlay: 0.14`, `skeleton: 1.9`, `ambient: 2.0`）
  - `REDUCED_MOTION_QUERY`、`matchesMediaQuery`、`prefersReducedMotion`、`preferredScrollBehavior`、`subscribeMediaQuery`、`useMediaQuery`、`usePrefersReducedMotion`（使用 `useSyncExternalStore` 实现，彻底淘汰 `apps/web/src/ui/use-media-query.ts` 重复实现）
  - `MotionRoot`（封装 `<MotionConfig reducedMotion="user">`）
  - `useReaderTurn`（统一 `useCaptureTurn` 与 `useSubscriptionArticleTurn`）
- **`packages/ui/src/kit/theme.css` 与 `apps/editor-host/public/editor.css` 镜像契约**：`theme.css` 新增 `--da-spring-tactile`、`--da-spring-snappy`、`--da-spring-fluid`、`--da-spring-bouncy`（标准 `linear(...)` 采样点，单元测试校验与 `SpringDescription` 曲线偏差 < 2%）；保留 `--da-dur-fast: 110ms`、`--da-dur-overlay: 140ms`。由于 `apps/editor-host/public/editor.css` 独立维护（不引入 `@dontsapp/ui`），`editor.css` 必须逐字镜像上述 `--da-spring-*` 与 `--da-dur-*` 变量，并在 `apps/editor-host` / `tests/tooling` 新增校验脚本/单测断言其与 `theme.css` 完全同步。旧时长变量（`--da-dur-tab`、`--da-dur-panel`、`--da-dur-shared`、`--da-ease-out`）在 Wave 2 全量迁移后于 Wave 3 彻底移除。

### 3.3 Flutter `ui/core` 动效模块结构（严格 <= 600 行/文件）

| 文件 | 职责 |
| --- | --- |
| `apps/flutter_client/lib/ui/core/da_motion_tokens.dart` | v2 Token 表：`springTactile`、`springSnappy`、`springFluid`、`springBouncy`、`fadeFast`、`fadeOverlay`、`skeletonPulse`、`ambientBreath`、`isReduced`、`shouldAnimateAmbient`、`resolveFade`；保留 `popoverEffects`/`dialogInEffects` 等适配 `shadcn_ui` 的动态方法（在构建期检查 `isReduced`）。 |
| `apps/flutter_client/lib/ui/core/da_spring.dart` *(新增)* | `DaSpringCurve`（`Curve` 子类，基于 `SpringSimulation` 预采样归一化）、`DaSpringController`（支持 `animateToSpring(target, {velocity})` 与 `isReduced` 即时跳变）。 |
| `apps/flutter_client/lib/ui/core/da_press_feedback.dart` *(新增)* | 统一 `DaPressFeedback` 组件（支持 `DaPressVariant.capsule` `scale: 0.97 + opacity: 0.72` 与 `DaPressVariant.row` `scale: 0.985 + opacity: 0.78`，含桌面悬停态与统一 `tactile` 弹簧）。 |
| `apps/flutter_client/lib/ui/core/da_rolling_number.dart` *(新增)* | `DaRollingNumber` 与 `DaRollingFigure`：垂直滚轮数字列 + 位数增减宽度过渡，支持 `prefix`/`suffix`/多段 `DaFigurePart`，严格遵循 `DaFigure` 字重 500、基线单位与 `isReduced` 直达。 |
| `apps/flutter_client/lib/ui/core/da_reflow.dart` *(新增)* | `DaReflowGrid` / `DaReflowColumn`（基于 Key 的 `MultiChildRenderObjectWidget` / 位置差值 FLIP 代理，仅在可见视口内对子项位移做 `springFluid` 插值，兼容 `SliverMasonryGrid` 外部布局或非虚拟化面板列表并保证 `pumpAndSettle()` 收敛）。 |
| `apps/flutter_client/lib/ui/core/da_disclosure_transitions.dart` | 升级 `DaAnimatedDisclosure`（`springFluid` 高度展开 + 消除硬编码 `Curves.easeInCubic`）、新增标准 `DaDisclosureChevron`（统一 `snappy` 旋转角度 0 -> 0.25/0.5 turn）、升级 `DaPanelTransition` + `DaPanelDragHandle` 将拖拽结束速度传入 `SpringSimulation`。 |

> **导出要求**：上述新增原语（`da_spring.dart`、`da_press_feedback.dart`、`da_rolling_number.dart`、`da_reflow.dart`）必须同时从 `apps/flutter_client/lib/ui/core/da_motion.dart` 与 `apps/flutter_client/lib/ui/core/ui_core.dart` 统一导出。

### 3.4 `DESIGN.md` 与 `docs/design/design-system.md` 同步更新要求

实现阶段结束前必须同步更新两份规范文档：
- **`DESIGN.md` §6 Motion**：将静态毫秒描述更新为 Native Spring 物理语法（`tactile` / `snappy` / `fluid`），说明「pill 滑移、面板展开、卡片共享转场均由阻尼弹簧驱动并承接拖拽速度；主数字滚动展现，now marker 柔光 2s 呼吸，高频切文保持 140ms 静默淡入」。
- **`docs/design/design-system.md`**：更新 Token 表（`--da-spring-*`、`fadeFast`、`fadeOverlay` 替换旧 5 时长）、交互动效表、新增「数字滚动与图表擦洗」「列表/瀑布流重排」说明、并明确写明 Flutter `showDaDialog(containsPlatformView: true)` 强制规则与 Web `MotionRoot` 规范。

---

## 4. 历史包袱清理清单（Legacy Baggage Removal Plan）

以下项目在实现阶段必须**彻底删除或替换**，不保留兼容层或死代码：

### 4.1 Web / `@dontsapp/ui` / Extension / Editor Host

1. **删除废弃依赖与引入**：
   - `apps/web/package.json`：移除 `"tw-animate-css": "1.4.0"`。
   - `apps/web/src/styles/tailwind.css`：删除 `@import "tw-animate-css";`。
2. **两阶段无冲突清理旧 Hook 与 CSS 胶水（Wave 1 新增 -> Wave 2 迁移 -> Wave 3 删除）**：
   - 为确保 Wave 2 并行切片（Slices 2–4）互相不阻塞，**Slice 1 先完整提供替代原语，保留旧文件/旧 CSS 类直到 Wave 3（Slice 8）统一删除**（待 Slices 2–4 全部迁移完毕且全仓 `grep` 清零）：
   - 删除 `packages/ui/src/kit/selection-indicator.tsx`（由 `motion` `layoutId` 共享指示器彻底替代，Slice 1 重构 `Tabs`/`Segmented` 后无外部调用方可直接在 Slice 1 或 Slice 8 删除）。
   - 删除 `apps/web/src/ui/use-media-query.ts` 与 `apps/web/src/ui/use-content-arrival.ts`（Slices 2–4 将全部调用点迁至 `@dontsapp/ui/kit/motion` 与 `<ContentArrival>` 后，在 **Slice 8** 删除这两个旧文件）。
   - 删除 `apps/web/src/features/workspace/panels/use-context-panel-motion.ts`（Slice 3 迁出后删除）。
   - 删除 `apps/web/src/features/workspace/tree/use-page-tree-motion.ts`（Slice 3 迁出后删除）。
   - 删除 `apps/web/src/features/subscriptions/subscription-reader.tsx` 内的局部 `useSubscriptionArticleTurn`，与 `apps/web/src/features/captures/detail/use-capture-motion.ts` 中的 `useCaptureTurn` 合并为 `@dontsapp/ui/kit/motion` 的统一 `useReaderTurn`（Slice 3）。
   - 删除 `packages/ui/src/kit/dialog-origin.ts` 中的 `matchSharedExit` CSS `playbackRate` 黑魔法（保留纯几何计算 `measureDialogOrigin` 供 `motion` 共享转场使用，Slice 1）。
   - 清理 `packages/ui/src/kit/transitions.css`：Wave 1 先保留仍被 Slices 2–4 调用的工具类（`da-overlay-in`、`da-check-pop`、`da-content-enter`、`da-panel-enter`）；待 Slices 2–4 迁移全部调用点（含 `loading-placeholder.tsx`、`toast-notice.tsx`、`preload-recovery.ts`、`favorite-pages.tsx`、`tag-editor.tsx`、`document-breadcrumbs.tsx`、`design-system-sections.tsx` 等）后，于 **Slice 8** 移除 Radix `@starting-style`/`da-surface-exit` 及全部旧关键帧与冗余 `--da-dur-*`/`--da-ease-out` 变量（仅保留静态无动画兜底或 `da-now-glow`/`da-skeleton`）。
3. **清除 DesignMe 遗留视觉/曲线变量与非法圆角**：
   - `apps/web/src/features/personal-agent/designme/theme.css`：删除 `--ease-dm: cubic-bezier(0.22, 1, 0.36, 1);`、`--dm-r-card: 20px` 与 `--dm-r-box: 14px`；将 `@utility dm-panel` 与 `@utility dm-inset` 改为使用 Native 刻度（外层面板 `--da-radius-tile` `24px` 或 `--da-radius-panel` `26px`，紧凑内嵌块 `--da-radius-ribbon` `8px` 或 `--da-radius-tile` `24px`）。
   - 同步迁移直接引用 `rounded-(--dm-r-card)` 的 `designme/code-block.tsx:38`、`designme/message.tsx:28` 至 `rounded-da-tile`，并修复违反 `DESIGN.md`（严禁 `8px–24px` 之间的 `12–16px` 圆角）的调用点：`designme/checkpoint.tsx:41`、`messages/execution-detail-views.tsx:39,168,209`、`proposals/checkpoint-group.tsx:201`、`proposals/proposal-card.tsx:309`、`proposals/proposal-inline-views.tsx:227`、`proposals/system-action-card.tsx:149,205`（统一归口到 `rounded-da-ribbon` `8px` 或 `rounded-da-tile` `24px`）。
4. **清除所有硬编码时长、缓动与分叉定义**：
   - 清除所有 `duration-75`（`subscription-reader.tsx`）、`duration-150`（`switch.tsx`、`sortable-page-row.tsx`、`floating-edge-toc.tsx`、`callout-node-view.tsx`、`asset-node-view.tsx`、`capture-inbox.tsx`、agent 多处）、`duration-200`（`top-bar.tsx`、`composer.tsx`）、`duration-300`（`capture-card.tsx`、`capture-card-parts.tsx`、`sources.tsx`、`context-meter.tsx`、`chain-of-thought.tsx`）、`duration-500`（`chain-of-thought.tsx`）、`transition-all`（`blog-settings-chrome.tsx`）。
   - 清除 `reading-frame.tsx` 内联 `duration: 260, easing: 'cubic-bezier(0.22, 1, 0.36, 1)'`，改用统一 `fluid` spring WAAPI / `animate`（仍操作 `left` 而非 `transform`，严格保住编辑器 `fixed` 坐标系）。
   - 统一 `apps/web/src/features/editor/editor-prosemirror.css`（`1.5s`）与 `apps/editor-host/public/editor.css`（`1550ms`）中的 `block-target-flash` 动画定义与关键帧参数（统一为 `1500ms` 统一关键帧）。

### 4.2 Flutter（`apps/flutter_client`）

1. **精简 `da_motion_tokens.dart`**：删除 13 个重叠 `Duration` 中的冗余项（`press`、`overlay`、`navigation`、`crossFade`、`expand`、`view`、`segment`、`navPill`、`tab`、`panel`、`sharedElement`、`figure`）及死代码 `panelInEffects`；删除 `Curves.easeOutCubic` 与 `Curves.easeIn` 混用，统一归口到 4 个 `SpringDescription` + 4 个极简 `fade/ambient` 时长。
2. **修复全部 11 处裸 Material `showDialog` 泄漏**：全部迁移至 `showDaDialog`：
   - **高优安全缺陷（Slice 7）**：`apps/flutter_client/lib/features/blog/blog_screen_dialogs.dart:119` 中的 `showBlogPublicationPreviewDialog` 必须使用 `showDaDialog(..., containsPlatformView: true)`，彻底消除 `BlogPreviewDialog`（内含 `buildEmbeddedWebView`）被 Material `FadeTransition` 包裹的违规问题。
   - **其余 10 处清零清单**：
     - Slice 6：`features/captures/android_share_inbox.dart:117`
     - Slice 7：`features/blog/blog_tag_posts_panel.dart:15`、`features/blog/blog_about_editor.dart:72`、`features/blog/blog_editor_dialogs.dart:18,111`、`features/settings/data_settings.dart:58,86`、`features/settings/shortcuts_settings.dart:10`、`features/agent/rich_blocks/rich_mindmap_block.dart:73`、`features/tool/tool_workspace_views.dart:27`。
   - 实施验收前必须运行 `grep -rn "\bshowDialog\b" apps/flutter_client/lib` 确认仅存 `da_overlay.dart` 底层实现本身，业务层 0 调用。
3. **清理 14+ 处裸 `AnimatedContainer`**：在玻璃/半透明卡片、标签胶囊与指示条场景（`_DaToastActionPill`、`_TagPill`、`CaptureCardTile`、`CaptureFilterToolbar`、`CaptureQuickBar`、`DocumentSearchPreview`、`AgentComposerCard`、`AgentUserInputQuestion`、`AgentContextDistribution` 等）统一替换为 `DaAnimatedSurface`（采用 `DaSpringCurve(DaMotion.springSnappy)`），杜绝预乘 alpha 过渡发灰闪烁。
4. **清除硬编码动效常量与分叉行为**：
   - `agent_delegated_task_row.dart` 硬编码 `360ms` `TweenSequence` -> 改用 `DaMotion.springBouncy`。
   - `agent_markdown_view.dart` 硬编码 `Duration(milliseconds: 140)` -> 改用 `DaMotion.fadeOverlayOf(context)`。
   - `da_status.dart` 硬编码 `1400ms` `Curves.easeInOut` -> 改用 `DaMotion.ambientBreath`。
   - 统一 5 处不一致的折叠箭头旋转（`AgentTaskThinkingSummary` / `AgentExecutionStep` / `AgentExecutionHeader` / `AgentDelegatedTaskRow` vs `AgentOverviewHubPanel` / `AgentCheckpointGroup` / `AgentThreadSupport` vs `AgentTaskAnswerFooter` vs `DocumentTreeSidebar` vs `WorkspaceActivityHeatmap` 第 147 行）为统一 `DaDisclosureChevron`（`springSnappy`）。
   - 统一 4 套不一致的按压缩放/透明度（`0.985` / `0.97` / `0.96` / `0.94`，`0.7` / `0.72` / `0.78`，`100ms` / `110ms`）为统一 `DaPressFeedback`。
5. **收口闲置/未接入的底部导航死代码与状态评估**：核实 `apps/flutter_client/lib/app/workspace_mobile_bottom_nav.dart`——按 `docs/product.md` 规定，Android 手机与竖向折叠屏统一使用顶栏切换（`WorkspaceMobileTopBar`），因此若 `WorkspaceMobileBottomNav` 已无业务入口则清理或明确标注为桌面/窄屏测试专用件，避免未接入控件漂移。

---

## 5. 全界面分区动效矩阵（Surface-by-Surface Motion Matrix）

### 5.1 导航与工作区外壳（Navigation & Shell）

| 组件 / 场景 | Web / `@dontsapp/ui` 目标行为 | Flutter (macOS + Android) 目标行为 |
| --- | --- | --- |
| **桌面常驻侧栏折叠/展开** (`AppShell` / `WorkspaceSidebarFrame`) | 外层列宽与内层玻璃面板同步由 `fluid` spring 驱动，侧栏面板带轻微位移与不透明度过渡；`CollapsedSidebarExpandControl` 出现/消失采用 `snappy` spring + fade。 | `DaPanelTransition` 驱动侧栏展开/收起（`springFluid`）；若支持分隔拖拽，松手速度连续接入 `SpringSimulation`；`CollapsedSidebarExpandControl` 采用 `AnimatedSwitcher` + `springSnappy` scale/fade。 |
| **主导航选中胶囊** (`AreaNav`、`MobileNav`、`SettingsNavigation`) | **废弃静默颜色切换**，全部引入共享 `layoutId`（`layoutId="area-nav-pill"`、`layoutId="mobile-nav-pill"`、`layoutId="settings-nav-pill"`）的 `well` 胶囊背景滑块（`snappy` spring），实现 `DESIGN.md` 承诺的连续滑移。`Tabs` 与 `Segmented` 须用 React `useId()` 隔离各自 `layoutId`，避免同屏多实例串联跳跃。 | `WorkspaceMobileTopBar`（`lib/app/workspace_mobile_shell_scope.dart`）复用 `DaSlidingTrack`（升级 `SpringSimulation(springSnappy)`），支持点击与横向滑动实时跟随。`WorkspaceFoldableRail` 升级为支持**垂直轴**的 `DaSlidingTrack(axis: Axis.vertical)`，Rail 显隐用 `DaPanelTransition` 替代 `if (!forceHidden)` 硬跳。 |
| **TopBar 滚动标题胶囊** (`TopBar`) | 滚动超过 48px 时，标题由正文流形态平滑切换到居中/居左 `da-glass-chrome rounded-full` 胶囊（`snappy` spring scale 0.94->1 + opacity 0->1），消除 `duration-200` 生硬闪现。 | 桌面/移动端滚动标题同步使用 `AnimatedSwitcher`（`fadeOverlay` + `0.94->1` `springSnappy`），非编辑正文容器外安全生效。 |
| **路由与 Tab 内容切换** (`AppShell` main / `TabsContent` / `DaViewTransition`) | 路由到达保持 **140ms 纯合成层 `0.92 -> 1` 微淡入**（不施加 `transform` 以避免创建 `fixed` 定位上下文破坏编辑器工具条）；`Tabs` 与 `Segmented` 滑块改用 `motion` `layoutId` (`snappy`)，`TabsContent` 保留轻量 140ms 淡入。 | 修复 `DaViewTransition` 在快速连按时 `!_controller.isAnimating` 丢弃新目标的 Bug：打断当前控制器并从当前进度切往新目标。编辑文档视图（`enabled: false`）与 `DaAnimatedIndexedStack` 中含 PlatformView 的槽位（`unanimatedIndices`）**绝对跳过一切透明度/变换**。 |
| **右侧内联栏 / 分栏** (`InlineSidePanel` / `ReadingFrame` / `WorkspaceContextPanelHost` / `FoldableDocumentsSplitPane`) | `InlineSidePanel` 宽度与内部面板以 `fluid` spring 开合（拖拽 `resizing=true` 时零延迟直跟指针）。`ReadingFrame` 继续保持零 `transform` 锚点策略：记录滚动光标/首可见块偏移并单次回排正文宽度，仅对水平补偿 `left` 施加 `fluid` spring 动画。 | `WorkspaceContextPanelHost` 桌面停靠、窄屏右抽屉与底部 Sheet 统一使用速度感知 `DaPanelTransition` (`springFluid`)；`FoldableDocumentsSplitPane` 左栏显隐接入宽度滑移（注意避免包裹右侧 `EditorView`）。 |

### 5.2 浮层与共享元素（Overlays & Shared Elements）

| 组件 | Web / `@dontsapp/ui` 目标行为 | Flutter (macOS + Android) 目标行为 |
| --- | --- | --- |
| **Dialog** (`dialog.tsx` / `showDaDialog`) | Radix Root 通过内部 Context 同步受控与非受控 `open` 状态，配合 `<AnimatePresence>` + `forceMount` 驱动挂载与退场。**居中保护**：居中定位（`fixed left-1/2 top-1/2 -translate-x-1/2 -translate-y-1/2`）留在外层定位壳，仅在内层表面 `m.div` 施加 `snappy` spring（`scale 0.96 -> 1`, `y 6 -> 0`, `opacity 0 -> 1`），严禁 `motion` 覆盖居中 `translate`；scrim 走 `fadeOverlay`，关闭即刻设 `inert` 与 `pointer-events: none`。 | `showDaDialog` 全部走 `DaMotion.springSnappy`（`0.96 -> 1` + `6px` Y）。**硬护栏**：当 `containsPlatformView: true` 时（含 `BlogPreviewDialog`），Dialog 外壳禁用 `FadeTransition`/`ScaleTransition`/`Transform`，直接静态呈现，仅 scrim 淡入。 |
| **Sheet（侧边与底部拖拽）** (`sheet.tsx` / `showDaBottomSheet`) | Root Context 同步 `open` 并向 `SheetContent` 暴露 `close()`；`AnimatePresence` + `forceMount` 驱动 `fluid` spring 滑入/滑出；`side="bottom"` 的 `[data-slot="sheet-grabber"]` 支持 `motion` `drag="y"` 拖拽跟随，下拉超过阈值或快速甩动（velocity > 阈值）立即调用 `close()` 沿当前速度弹簧滑出，否则弹簧回弹至展开位。 | `showDaBottomSheet` 接入自定义 `DaPanelTransition` 包装或统一 `SpringSimulation` 参数；`DaSheetGrabber` 与 `DaPanelDragHandle` 将拖拽结束速度传入 `SpringSimulation` 实现真实惯性滑出或回弹。 |
| **Popover / Dropdown / ContextMenu / Select / Combobox** | Root Context 同步 `open` 状态 + `AnimatePresence` + `forceMount`；内层表面弹出使用 `snappy` spring（从触发方向微移 `4px` + `scale 0.97 -> 1` + `opacity`），`transform-origin` 对齐 Floating UI / Radix placement；退场 110ms 快速淡出不滞留鼠标路径。 | 通过 `da_shad_overlay_theme.dart` 统一注入基于 `DaMotion.springSnappy` 与 `isReduced(context)` 动态判断的动效列表（不再静态写死未读无障碍的状态），`DaSelect` 保持一致。 |
| **Command Palette** (`command.tsx` / `DocumentSearch`) | 打开使用 `snappy` spring；`CommandItem` 选中态新增 `layoutId="command-active-row"` 的 `well` 胶囊滑移高亮，键盘上下快速移动时高亮顺滑追随。 | `DocumentSearch` 顶部筛选条由 `if (_showFilters)` 硬切换升级为 `DaAnimatedDisclosure(springFluid)`；结果选中态与列表更新流畅过渡。 |
| **Tooltip** (`tooltip.tsx`) | 轻量化 `snappy` spring（`scale 0.95 -> 1` + `2px` 方向位移），组内连续悬停多个按钮时跳过延迟立即随动。 | 统一使用 `DaMotion.fadeFast` / `springSnappy` 进出场。 |
| **Toast Stack** (`toast-stack.tsx` / `da_toast.dart`) | `AnimatePresence` + `layout="position"` 实现多层 Toast 堆叠：新通知从边缘 `snappy` 滑入（带 `scale 0.96 -> 1`），关闭或超时时平滑向上/下压缩并由其余 Toast 连续补位（消灭当前无退场与无重排问题）。 | `ShadToaster` 同步 `springSnappy` 进出场；`_DaToastActionPill` 改用 `DaAnimatedSurface`；`SnackBar` 回退统一改用悬浮胶囊 Toast 路径。 |
| **共享源转场** (`CaptureDetailDialog` / `ImageViewer` / `CaptureDetailLayout`) | `CaptureDetailDialog` 与 `ImageViewer`（未缩放态 `zoom === null`）保留 `measureDialogOrigin` 测量源卡片几何，用 `motion` 执行连续 `(x, y, width, height, borderRadius)` 弹簧插值（`fluid` spring，支持中途按 Esc 从当前中间态反向缩回原位）；用户手动缩放/平移图片后清除源锚点，原位淡出关闭。 | `CaptureDetailLayout` 窄屏共享边界 Morph 与 `CaptureImageLink` `_ImageRoute` 将固定 `400ms` 升级为 `DaMotion.springFluid` 驱动，支持快速打断返回且保持内部 `OverflowBox` 排版宽度恒定避免文字重排抖动。 |

### 5.3 列表、树、瀑布流与重排（Lists, Trees, Masonry & Reordering）

| 场景 | Web 目标行为 | Flutter 目标行为 |
| --- | --- | --- |
| **收集箱瀑布流与列表** (`CaptureMasonryWall` / `CaptureInbox`) | 因 `CaptureMasonryWall` 按分栏数组（`distributedColumns`）渲染并早退切换 `timeGroups` 列表视图，必须外包 `<LayoutGroup>` 并为每张卡片分配稳定 `layoutId={`capture-card-${card.id}`}` + `layout="position"` + `AnimatePresence(mode="popLayout")`（`fluid` spring），确保跨栏重排、筛选、置顶/归档与 `masonry <-> list` 切换时卡片连续飞跃补位而非卸载重播；长列表首次整页载入不加瀑布延迟。 | `CaptureInboxList` 在筛选切换、置顶/归档、新增或删除时，通过 `DaReflowGrid` / 轻量 `AnimatedList` / `SliverAnimatedGrid` 代理（视口可见窗口内）实现平滑位移补位；切换筛选/视图不再直接硬切。 |
| **全部页面列表/网格** (`AllDocsView` / `AllDocsListContent`) | 视图切换（`list`/`grid`）与标签筛选胶囊加入 `layoutId` 滑块；行/卡片切换与筛选重排使用 `layout="position"` + `fluid` spring；`isUpdatingList` 时保持当前行平滑过渡而非仅 `opacity-65`。 | `AllDocumentsView` 列表/网格行改用 `DaAnimatedSurface` + `DaPressFeedback`；工具栏 `_TagPill` 接入共享滑块或 `DaAnimatedSurface`；`AllDocumentsSelectionBar` 批量操作条由 `if (selected.isNotEmpty)` 硬弹改为 `DaAnimatedDisclosure` / `springSnappy` 滑入。 |
| **页面树折叠与拖拽** (`SortablePageTree` / `DocumentTreeSidebar`) | 删除 `usePageTreeMotion` 手写 FLIP。节点展开/收起使用 `DisclosureBody`（`fluid` spring）；同级插入/删除/移动通过 `motion` `layout="position"` 重排；**`@dnd-kit/sortable` 拖拽进行中（`isDragging`）自动禁用 `layout` 动画让位给指针直跟**，放下瞬间由 `fluid` spring 落位。折叠箭头统一使用 `snappy` spring 旋转。 | `DocumentTreeSidebar` 保留 `DaAnimatedDisclosure`（升级为 `springFluid`），箭头改用 `DaDisclosureChevron(springSnappy)`，树行引入 `DaPressFeedback` 与轻量 `DaReflowColumn` 在插入/重排时做位移平滑插值。 |
| **首页近期/收藏列表 & 展开** (`WorkspaceHome`) | `Segmented` 切换近期/收藏、`+20` 展开更多条目时，新增条目以柔和微交错（stagger <= 20ms，上限 6 条）+ `fluid` 高度进入，不卡顿滚动。 | `WorkspaceHome` 近期/收藏切换使用 `DaSegmentedControl(springSnappy)` + `AnimatedSwitcher(fadeOverlay)`，列表行统一 `DaPressFeedback(row)`。 |
| **订阅与回收站** (`Subscriptions` / `TrashBrowser`) | `SubscriptionWorkbench` 进入 `focused` 阅读模式时列表栏平滑收缩并伴随正文 `ReadingFrame` 补偿；翻篇使用统一 `useReaderTurn`（`snappy` 方向轻滑 + 淡入）；`TrashBrowser` 恢复/彻底删除使用 `AnimatePresence` 平滑收合行。 | `SubscriptionsScreen` 保留分栏并使 `SubscriptionArticleTransition` 使用统一 `springSnappy` 翻篇；回收站条目恢复/删除平滑收合。 |

### 5.4 数字、数据与图表（Numbers, Data & Charts）

| 场景 | Web 目标行为 | Flutter 目标行为 |
| --- | --- | --- |
| **Hero 主数字 / 统计瓦片 / KPI** (`Figure` / `StatTile` / `WorkspaceActivity` / `AllDocsView`) | `Figure` 与 `StatTile` 内置 `@number-flow/react`（`<NumberFlow />`）：数值变化时每位数字独立垂直滚轮过渡，保留 `da-figure` 字重 500、基线 40% `ink-2` 单位与 `da-tabular` / `proportional-nums` 切换零抖动；`respectMotionPreference` 自动响应系统减动效；首次有数据时从合理基数或平滑揭示，**加载骨架期不闪 0**。应用于 `WorkspaceHome` Hero/收藏总数、`WorkspaceActivity` `ActivityMetrics` 及日详情计数、`AllDocsView` 文档总数。 | 新增 `DaRollingNumber` 并升级 `DaFigure`（新增 `animate: bool` 选项，默认对动态数据开启）：使用垂直滚动数字位列（`springFluid`），位数变化时宽度平滑过渡，支持 `DaFigureSize.hero/panel/tile` 及前缀/后缀单位。应用于 `WorkspaceHomeHero`、`WorkspaceActivityMetrics`、日详情标题计数与各统计瓦片。 |
| **活动曲线与交互擦洗** (`WorkspaceActivity` / `WorkspaceActivityHeatmap`) | 1. **入场描绘**：`travelledPath` 与 `areaPath` 在首次载入或切换 `7天 / 30天 / 全部` 时沿路径平滑描绘/形变（`fluid` spring），`futurePath` 虚线随后轻显。<br>2. **Now Marker 弹簧滑移**：点击或切换焦点日期时，`now marker` 沿曲线平滑滑移至新坐标（`snappy` spring），保持 2s 柔光呼吸（`--da-dur-ambient`）。<br>3. **指针/触摸擦洗（Scrubbing）**：支持在 SVG 曲线画布上 `PointerDown` + `PointerMove` 水平连续擦洗每日节点，实时驱动日期高亮、悬停数值浮标（`NumberFlow`）与日详情同步，松手后保留选中；**键盘左右方向键**聚焦与读屏语义完整保留。 | `_NativeActivityCurvePainter` 增加 `drawProgress`（初始/范围切换 `springFluid` 描绘）与 `markerPosition`（选中日期变化 `springSnappy` 沿曲线插值）。在曲线容器挂载 `GestureDetector`（`onHorizontalDragStart` / `onHorizontalDragUpdate`），支持触屏与鼠标水平擦洗各天节点并触发轻量 `HapticFeedback.selectionClick()`，实时同步日期摘要与 `WorkspaceActivityDayDetails`。 |
| **进度与上下文仪表** (`ContextMeter` / `ContextMeterRing` / 上传下载进度条) | `ContextMeterRing` 百分比数字使用 `<NumberFlow />`，环形 `stroke-dashoffset` 与分段条由 `fluid` spring 驱动，替换硬编码 `duration-300`。 | `AgentContextDistribution` 等分段进度与百分比接入 `DaRollingNumber` + `DaSpringCurve(springFluid)`，替换 `AnimatedContainer`。 |

### 5.5 写作与编辑器界面（Writing & Editor Surfaces）

> **硬安全护栏（零妥协）**：
> - **Web 编辑器内绝不引入祖先 `transform`**：`.workspace-main`、`.writing-canvas` 及编辑器滚动容器严禁任何 CSS `transform`（包括 `translate3d(0,0,0)`），保证 `SelectionToolbar`、`TableToolbar`、`SlashMenu`、`BlockControls` 等 `position: fixed` 浮层坐标恒定正确。
> - **Floating UI / BubbleMenu 禁止过渡 `left` / `top`**：`SlashMenu`、`InternalLinkMenu`、`BlockActionsMenu`、`SelectionToolbar`、`TableToolbar`、`LinkHoverCard`、`PagePreview` 的外层定位节点**永不过渡 `left`/`top`**，仅允许在**内层表面容器**施加 `snappy` spring 的 `opacity` + 微缩放（`0.97 -> 1`），且 `compositionstart` / `isComposing` 期间立即隐藏/让位，Esc 立即归还正文焦点。
> - **Flutter `EditorView` 隔离护栏**：`EditorView`、`AppKitView`、`AndroidViewSurface`、`HtmlRuntimePreview` 与 `buildEmbeddedWebView` **严禁**被任何 `Opacity`、`FadeTransition`、`ScaleTransition`、`Transform`、`AnimatedOpacity`、`ClipRect`/`ClipRRect` 动态动画或 `BackdropFilter` 包裹。文档正文区域恒定使用静态无模糊 `DaReadingSheet(solid: true)`。

| 场景 | Web / Editor-Host 目标行为 | Flutter 目标行为 |
| --- | --- | --- |
| **选区工具条 / 表格工具条 / 斜杠与内链菜单** | 外层 Floating UI `transition-none` 直跟定位；内层表面面板使用轻量 `snappy` 显现与 110ms 快速退场（`editor-host` 内采用 CSS `--da-spring-snappy` 关键帧），**不抢焦点、不阻断 IME**。 | 编辑区保持静态；若由 Flutter 侧承载外围工具栏/选择器，使用无模糊 `DaGlassPanel.reading` + `springSnappy`（不遮挡或变换 `EditorView`）。 |
| **块手柄、块菜单与节点视图** (`BlockControls` / `callout-node-view` / `asset-node-view` / `code-block-toolbar`) | `BlockControls` 显隐与按压使用 `--da-spring-tactile` / `--da-dur-fast`；`Callout` / `Details` 折叠箭头与展开使用统一 `snappy` 旋转；`block-target-flash`（定位跳转高亮）与 `block-move-arrival`（移动落点琥珀提示）在 `apps/web` 与 `apps/editor-host` **统一为完全一致的 1500ms / 650ms 参数**。 | `editor-host` 同步打包进 `assets/editor/`，确保 macOS/Android 内嵌编辑器与 Web 编辑器拥有 1:1 一致的 `editor.css` 动效。 |
| **查找替换条 & 浮动目录** (`FindReplacePanel` / `FloatingEdgeToc`) | `FindReplacePanel` 内层使用 `snappy` spring 滑入（无 `transform` 污染外层固定定位）；`FloatingEdgeToc` 展开目录卡加入 `AnimatePresence` + `snappy` spring（修复当前关闭瞬间消失问题），右侧刻度条过渡对齐 `--da-spring-tactile`。 | 对应 Flutter 查找条/目录面板使用 `DaAnimatedDisclosure(springFluid)` 或无模糊 `DaPanelTransition`。 |
| **保存状态指示器** (`WorkspaceSaveIndicator` / `DocumentSaveStatusIndicator`) | `dirty -> saving -> saved -> conflict` 状态切换使用 `AnimatePresence(mode="popLayout")` + `snappy` 微缩放/淡入淡出平滑形变（不再瞬间硬切图标），呼吸点统一使用 `--da-dur-ambient` (`2000ms`)。 | `DocumentSaveStatusIndicator` 将 `AnimatedSwitcher` 升级为 `springSnappy` + `DaBreathingDot(ambientBreath)`，严格尊重 `shouldAnimateAmbient`。 |

### 5.6 Personal Agent（`designme` & Flutter `features/agent`）

| 场景 | Web (`designme/*`) 目标行为 | Flutter (`features/agent/*`) 目标行为 |
| --- | --- | --- |
| **阶段切换与消息到达** (`Conversation` / `AgentThreadView` / `AgentMarkdownView`) | 空态 Hero <-> 对话流通过 `AnimatePresence` 平滑过渡；**恢复历史对话时整段直接可读不重播动画**；用户主动发送的新气泡使用 `snappy` spring 轻量到达（`y: 8 -> 0, opacity: 0.6 -> 1`）；AI 流式回答正文逐块自然排版，不逐字抖动，也不打断自动滚底。 | 空态 <-> 对话过渡升级为 `springFluid`；恢复历史不重播，新发送消息平滑到达；`AgentMarkdownView` 的 `GptMarkdownBlockAnimation.fadeIn` 由硬编码 `140ms` 改为读取 `DaMotion.fadeOverlayOf(context)`。 |
| **回到底部胶囊** (`ConversationScrollButton` / `_showJumpToBottom`) | 出现与消失使用 `AnimatePresence` + `snappy` spring（`y: 8 -> 0, scale: 0.92 -> 1, opacity: 0 -> 1`），消除当前退出瞬间消失。 | 将 `if (_showJumpToBottom)` 硬切换替换为 `AnimatedSwitcher` + `springSnappy` 上浮弹入/淡出。 |
| **折叠卡片群** (`ChainOfThought` / `Reasoning` / `Tool` / `Subagent` / `Sources` / `Terminal` / `Checkpoint`) | 统一重构 `DisclosureBody`（`fluid` spring 高度展开，异步高度变更由 `motion` / `ResizeObserver` 无缝接管，收起立即设 `inert`）；**全部 7 类组件的箭头旋转统一为单一 `snappy` spring**，消除 `110ms`/`150ms`/`300ms` 混战；进度条与步骤轨道统一 `fluid` spring。 | 全部折叠组件统一使用 `DaAnimatedDisclosure(springFluid)` + 标准 `DaDisclosureChevron(springSnappy)`，消除 4 套混杂箭头曲线；`AgentDelegatedTaskRow` 完成弹跳改用 `DaMotion.springBouncy`。 |
| **输入栏、拖拽与工作区产物** (`Composer` / `Artifact` / `AgentScreenWorkspaceOverlay`) | `Composer` 工具区展开、附件条增减使用 `fluid` 高度与 `layout` 补位；文件拖拽悬停（drag-over）提供柔和高亮缩放反馈；发送/停止按钮使用统一 `tactile` 按压与图标平滑切换；`Artifact` 侧栏/全屏切换使用 `fluid` spring（含文本/代码预览时安全，WebView/iframe 预览不施加 `opacity`/`scale`）。 | `AgentComposerCard` 附件条与选项切换用 `DaAnimatedSurface` + `DaAnimatedDisclosure`；`AgentScreenWorkspaceOverlay` 使用速度感知 `DaPanelTransition`；`AgentWorkspaceCanvas` 的 `DaAnimatedIndexedStack` 保持 `unanimatedIndices: {outputs, files}` 护栏。 |

### 5.7 Auth、Settings、Publishing/Blog、Tool Plugin、Extension & Editor Host

| 模块 | Web / Extension / Editor Host 目标行为 | Flutter 目标行为 |
| --- | --- | --- |
| **登录与设备授权** (`LoginPage` / `AuthorizeDevicePage` / `LoginScreen`) | `scenic` 大气卡片入场使用 `fluid` spring（`8px -> 0` + `fade`）；`AuthorizeDevicePage` 阶段切换（`inspect -> approved / denied`）使用 `AnimatePresence` + `snappy` 平滑替换，按钮 `busy` 态带 `16px Spinner` 交叉淡入。 | `LoginScreen` 居中玻璃卡片补齐 `fluid` 轻柔入场；登录按钮与状态提示对齐 `DaPressFeedback` + `DaSpinner`。 |
| **设置页** (`SettingsPage` / `SettingsScreen` / `SettingsNavigation` / `SettingsRow`) | 桌面左侧分类导航选中项使用共享 `layoutId="settings-nav-pill"`；右侧分页切换统一为 `140ms` 微淡入；`SettingsRow` 内联展开使用 `DisclosureBody(fluid)`。 | `SettingsScreen` 保留 `DaAnimatedIndexedStack`；`SettingsRow.expandedChild` 由硬切接入 `DaAnimatedDisclosure(springFluid)`；清理 `data_settings.dart` / `shortcuts_settings.dart` 裸 `showDialog`。 |
| **站内博客管理** (`features/blog/*`) | `BlogSiteStepper` 与 `Tabs` 使用 `layoutId` 滑块，删除 `transition-all`；文章列表筛选与增删使用 `AnimatePresence` + `layout="position"`；预览弹窗使用无模糊 `Dialog(da-reading-sheet)`。 | `BlogScreenTabs` 的 `DaSlidingTrack` 升级为 `springSnappy`；**`showBlogPublicationPreviewDialog` 必须迁移至 `showDaDialog(containsPlatformView: true)`**；清理其余 4 处裸 `showDialog`。 |
| **工具插件** (`ToolPage` / `ToolWorkspace`) | 模式切换（文章 / 收集箱 / 快速收集）替换为 `Segmented` 组件获得共享 `layoutId` 滑块；视图容器安全切换（不含 `transform`）。 | `ToolWorkspace` 模式切换保持对 `DocumentsScreen` / `EditorView` 的零变换护栏；`tool_workspace_views.dart` 裸 `showDialog` 迁移至 `showDaDialog`。 |
| **浏览器扩展** (`apps/browser-extension/src/popup/*`) | `popup.css` 消费 `--da-spring-tactile` 与 `--da-spring-snappy`（CSS `linear()`）；标签 Chip 增删、最近记录状态更新与 `ConnectionCard <-> CaptureForm` 切换加入平滑淡入/高度折叠（`DisclosureBody`）。 | — |
| **内嵌编辑器宿主** (`apps/editor-host/public/*.css`, `src/*.ts`) | 零 React；`editor.css`、`asset-node-view.css`、`code-block.css`、`diagram-block.css` 直接消费 `--da-spring-snappy` / `--da-spring-tactile` 与统一 `1500ms` `block-target-flash`；`#block-menu` 与 `native-select` 消除硬编码延时切换为 `--da-spring-snappy`。 | — |

---

## 6. 无障碍、性能、架构护栏与测试迁移（Invariants & Verification）

### 6.1 无障碍与系统偏好

1. **`prefers-reduced-motion` / `DaMotion.isReduced(context)`**：
   - Web 根壳挂载 `<MotionConfig reducedMotion="user">`，所有自定义 CSS/WAAPI/SVG 动画与 `@number-flow/react`（`respectMotionPreference`）同步监听 `usePrefersReducedMotion()`。
   - **运行期热切换**：若用户在弹窗/抽屉退出途中开启系统「减少动态效果」，退出中浮层必须**立即**结算并释放焦点/移除节点（通过 `subscribeMediaQuery(REDUCED_MOTION_QUERY, ...)` 立即取消进行中动画并触发结束回调）。
   - Flutter 所有 `DaSpringController`、`DaRollingNumber`、`DaReflow` 与 `DaMotion.shouldAnimateAmbient` 必须实时读取 `MediaQuery.maybeDisableAnimationsOf(context)` 与 `DaMotion.disableContinuousAnimations`。开启后零 Tick 直达终态，旋转 `DaSpinner` 改为静态四分之一弧，`DaSkeleton`/`DaBreathingDot` 停止呼吸。
2. **`prefers-reduced-transparency` 与 `forced-colors` / `highContrast`**：
   - 保持 `packages/ui/src/kit/theme.css` 与 `da_glass.dart` 现有实色/高对比回退，动效只改变合成层 `opacity`、`transform` 与受控尺寸，绝不假设玻璃半透明存在。

### 6.2 编辑器与平台视图硬约束

1. **Web 编辑器坐标系**：`AppShell` `<main>`、`ReadingFrame`、`.workspace-main`、`.writing-canvas` **严禁**任何时候拥有非 `none` 的 CSS `transform`（`motion` 动画不得落在这些容器上）。
2. **IME 与焦点**：`Floating UI` 浮层不可过度 `left`/`top`；关闭浮层首帧立即设 `inert`；`isComposing` 期间不触发弹出/聚焦抢夺；`DocumentPage` 离页保存检查不等待退场动画结束。
3. **Flutter PlatformView**：`EditorView`、`AppKitView`、`AndroidViewSurface`、`HtmlRuntimePreview`、`buildEmbeddedWebView` 周围严禁出现 `Opacity`、`FadeTransition`、`ScaleTransition`、`Transform`、`Clip` 动态动画或 `BackdropFilter`。CI/单测必须覆盖 `showBlogPublicationPreviewDialog` 与 `showDaDialog(containsPlatformView: true)`。

### 6.3 600 行单文件限制（`scripts/check-file-length.mjs`）

- 临近 600 行上限的文件（Flutter：`da_sliding_track.dart` 543 行、`workspace_activity_heatmap.dart` 535 行、`agent_composer_card.dart` 569 行、`agent_screen_main_column.dart` 567 行、`agent_thread_view.dart` 586 行、`captures_screen.dart` 556 行；以及 Web 端 `workspace-activity.tsx`、`capture-detail-reader.tsx` 等）禁止直接堆积新动效逻辑。
- 新增复用原语必须拆分到独立小模块（如 `da_spring.dart`、`da_press_feedback.dart`、`da_rolling_number.dart`、`da_reflow.dart`、`workspace_activity_curve.dart`、`packages/ui/src/kit/rolling-number.tsx`、`apps/web/src/features/workspace/workspace-activity-chart.tsx`），并在全量检查时运行 `corepack pnpm check:file-length` 保证 0 违规。

### 6.4 验证矩阵与 E2E 迁移契约

1. **Playwright E2E 迁移**（现有测试多处直接断言旧 `CSSTransition` / `400ms` / `da-surface-exit` 细节）：
   - `apps/web/tests/e2e/workbench-motion.spec.ts`
   - `apps/web/tests/e2e/workspace-reading-motion.spec.ts`
   - `apps/web/tests/e2e/workspace-motion.spec.ts`
   - `apps/web/tests/e2e/editor-controls-motion.spec.ts`
   - `apps/web/tests/e2e/redesign/interaction-motion.spec.ts`
   - `apps/web/tests/e2e/redesign/shell.spec.ts`
   - `apps/web/tests/e2e/workspace-activity.spec.ts`
   - **迁移准则**：将硬编码旧 CSS 动画名/固定 `200ms`/`400ms` 时长断言升级为行为与物理契约断言——连续打断可逆性、单次排版重排与滚动锚定不变、焦点返回原点、`layoutId` 胶囊坐标连续移动、瀑布流过滤重排无瞬间错乱、活动曲线擦洗联动、以及运行期开启 `prefers-reduced-motion` 立即终止动画并归还焦点。
2. **Flutter Unit & Widget 测试**：
   - 更新并扩展 `apps/flutter_client/test/ui/core/da_motion_test.dart`、`da_view_transition_test.dart`、`apps/flutter_client/test/features/captures/capture_motion_test.dart`。
   - 新增测试覆盖：`DaSpringCurve` & `DaSpringController` 在 `pumpAndSettle()` 下干净收敛与 `isReduced` 即时跳转、`DaPanelTransition` 带释放速度惯性接管、`DaRollingNumber` 滚轮与无障碍直达、`DaReflow` 位移收敛、`WorkspaceActivityHeatmap` 擦洗交互、`showBlogPublicationPreviewDialog` 零 `FadeTransition` / `Transform` 包裹 `WebView` 断言。
3. **全仓门禁**：`corepack pnpm verify`（含 `lint`、`format:check`、`check:file-length`、`check:docs`、`test:unit`、`check`、`build`）、`flutter analyze`、`flutter test`、Playwright 动效 E2E 与真实浏览器/macOS/Android 手工动效验收（明确：Playwright 不能替代物理中文输入法测试）。

---

## 7. 并行实施切片规划（Parallel Implementation Slice Plan）

实施阶段按文件归属严密拆分为 8 个无重叠切片，可按依赖波次并行推进：

| 切片 | 归属文件 / 模块 | 核心交付 | 前置依赖 |
| --- | --- | --- | --- |
| **Slice 1：Web 动效底座与 `@dontsapp/ui`** | `packages/ui/*`、`apps/web/package.json`、`apps/web/src/styles/tailwind.css`、`apps/web/src/app/providers.tsx`、`apps/web/tests/unit/kit/*` | 安装 `motion` + `@number-flow/react`，移除 `tw-animate-css`；建立 `--da-spring-*` CSS `linear()` token、`motion.ts` + `motion-primitives.tsx`（`MotionRoot` 挂载至 `providers.tsx`）、`DA_SPRINGS`、统一媒体查询与 `useReaderTurn`；重构 `Button`/`ListRow`/`Checkbox`/`Switch`/`Tabs`（`useId()` 隔离 `layoutId`）/`Segmented`/`Figure`/`DisclosureBody`/`ToastStack`/全部浮层（Root Context `open` + `AnimatePresence` + `forceMount`，`Dialog` 居中分离，可拖拽 `Sheet` 与共享源 `Dialog`）；删除 `selection-indicator.tsx` 与 `matchSharedExit`；`transitions.css` 暂留过渡期类至 Slice 8 删除。 | 无（Wave 1） |
| **Slice 2：Web 外壳、导航、首页/图表与基础 UI 组合** | `apps/web/src/features/shell/*`、`apps/web/src/ui/*`（除暂留到 Slice 8 删除的 2 个旧 hook 文件）、`apps/web/src/platform/preload-recovery.ts`、`apps/web/src/features/dev/*`、`apps/web/src/features/workspace/workspace-home*`、`workspace-activity*` | 迁移 `AppShell`/`AreaNav`/`MobileNav`/`TopBar`/`InlineSidePanel`/`ReadingFrame`、`loading-placeholder.tsx`、`toast-notice.tsx`、`preload-recovery.ts`、`design-system-sections.tsx` 至 `motion` / `layoutId` / `<ContentArrival>`；`WorkspaceHome` 滚动数字与列表重排；`WorkspaceActivity` 拆分 `workspace-activity-chart.tsx` 实现 SVG 描绘、`now marker` 弹簧滑移与指针/触摸擦洗。 | Slice 1（Wave 2） |
| **Slice 3：Web 知识库、收集箱、订阅、回收站与杂项页** | `apps/web/src/features/captures/*`、`media/*`、`navigation/*`、`documents/*`、`workspace/tree/*`、`workspace/all-docs*`、`workspace/panels/*`、`workspace/navigation/*`、`workspace/workspace-save-indicator.tsx`、`workspace/document-page-more-menu.tsx`、`workspace/use-workspace-navigation.ts`、`subscriptions/*`、`trash/*`、`settings/*`、`auth/*`、`blog/*`、`tool-plugin/*` | 迁移并删除 `use-context-panel-motion.ts`、`use-page-tree-motion.ts`、`useSubscriptionArticleTurn`；为 `CaptureMasonryWall`（`<LayoutGroup>` + `layoutId`）、`AllDocsView`、`SortablePageTree`、`TrashBrowser` 接入 `layout="position"` + `AnimatePresence` 重排；迁移 `favorite-pages.tsx`、`tag-editor.tsx`、`document-breadcrumbs.tsx`、`workspace-save-indicator.tsx`、`ImageViewer`、订阅、设置导航、登录、博客发布与工具页。 | Slice 1（Wave 2） |
| **Slice 4：Web 编辑器、Personal Agent、Extension 与 Editor Host** | `apps/web/src/features/editor/*`、`features/personal-agent/*`、`apps/browser-extension/*`、`apps/editor-host/*`、`apps/flutter_client/assets/editor/*`（仅构建产物输出） | 迁移 `designme/theme.css` 与 `designme/*` / `proposals/*` / `messages/*` 全部非法 `12–16px` 及 `--dm-r-*` 圆角与 `--ease-dm`；统一 7 类折叠面板箭头与 `DisclosureBody`、`Composer` 拖拽/展开、`ConversationScrollButton`；编辑器浮层 `snappy` 内层动画（零 `transform` / 零 `left/top` 过渡）；`apps/browser-extension/src/popup/app.tsx` 挂载 `<MotionRoot>` 并迁移 popup；`apps/editor-host/public/editor.css` 镜像 `--da-spring-*` 与 `1500ms` `block-target-flash` 并输出构建至 `apps/flutter_client/assets/editor/`。 | Slice 1（Wave 2） |
| **Slice 5：Flutter 动效底座与核心原语** | `apps/flutter_client/lib/ui/core/*` | 精简 `da_motion_tokens.dart` 为 4 档 `SpringDescription` + 4 微时序；新建并导出 `da_spring.dart`、`da_press_feedback.dart`、`da_rolling_number.dart`、`da_reflow.dart`；升级 `da_disclosure_transitions.dart`（速度感知 `DaPanelTransition` + `DaDisclosureChevron`）、`da_sliding_track.dart`（支持垂直轴 + `SpringSimulation`）、`da_view_transitions.dart`（修复打断丢目标）、`da_overlay.dart`、`da_shad_overlay_theme.dart`、`da_figure.dart`、`da_toast.dart`、`da_status.dart`、`settings_group.dart`。 | 无（Wave 1） |
| **Slice 6：Flutter 外壳、首页/图表、收集箱与文档** | `apps/flutter_client/lib/app/*`、`lib/features/documents/*`、`lib/features/captures/*` | 升级 `WorkspaceSidebarFrame`、`WorkspaceFoldableRail`（垂直 `DaSlidingTrack`）、`FoldableDocumentsSplitPane`、`WorkspaceMobileActivityCard`、`DocumentSearch`、`LoginScreen`；`WorkspaceHomeHero`/`WorkspaceActivityMetrics` 接入 `DaRollingNumber`；拆分 `workspace_activity_curve.dart` 实现 `WorkspaceActivityHeatmap` 曲线描绘 + 水平擦洗并统一第 147 行箭头；`AllDocumentsView`、`DocumentTreeSidebar`、`CaptureInboxList` 接入 `DaReflow` / `DaPressFeedback` / `DaAnimatedSurface`；升级 `CaptureDetailLayout` 共享转场并迁移 `android_share_inbox.dart:117` 裸 `showDialog`。 | Slice 5（Wave 2） |
| **Slice 7：Flutter Agent、Blog、Subscriptions、Settings 与 Tool** | `apps/flutter_client/lib/features/agent/*`、`blog/*`、`subscriptions/*`、`settings/*`、`tool/*` | 清零剩余 10 处裸 `showDialog`（修复 `showBlogPublicationPreviewDialog` 平台视图包裹 Bug，含 `rich_mindmap_block.dart:73`）；统一 Agent 折叠箭头、`_showJumpToBottom`、`AgentMarkdownView`、`AgentDelegatedTaskRow` 与 `DaAnimatedSurface`（不触碰 `assets/editor/`，由 Slice 4 负责构建）。 | Slice 5（Wave 2） |
| **Slice 8：旧物清零、文档同步与全仓测试迁移验收** | 删除 `apps/web/src/ui/use-content-arrival.ts`、`apps/web/src/ui/use-media-query.ts` 冗余项、清空 `packages/ui/src/kit/transitions.css` 过渡期旧类与旧 `--da-dur-*`/`--da-ease-out`、`DESIGN.md`、`docs/design/design-system.md`、`apps/web/tests/e2e/*`、`apps/flutter_client/test/*`、`tests/tooling/*`（CSS 镜像校验） | 核对全仓 `grep` 清零后删除过渡期保留的 Web 旧 hook 与 `transitions.css` 胶水；更新 `DESIGN.md` 与 `design-system.md`；迁移 Playwright 动效 E2E 与扩展 Flutter/Editor-Host 镜像单测；执行 `corepack pnpm verify`、`flutter analyze`、`flutter test` 与 E2E 全量门禁。 | Slices 1–7（Wave 3） |
