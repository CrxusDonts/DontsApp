# DontsApp 跨端统一动效实施计划（Approach B · 零历史包袱）

- **Goal**：基于 [2026-12-19-unified-motion-design.md](../specs/2026-12-19-unified-motion-design.md)，以零历史包袱的方式将 DontsApp 全工作区（`packages/ui`、`apps/web`、`apps/browser-extension`、`apps/editor-host`、`apps/flutter_client` macOS/Android、`DESIGN.md`、`docs/design/design-system.md`）重构为以真实弹簧物理为核心的 Larder 级流畅动效体系，并清零所有遗留动效胶水、硬编码时长与平台视图安全隐患。
- **Architecture**：
  - **Wave 1（底座先行）**：先在独立工作流中并行开发并验证 **Task 1（Web `@dontsapp/ui` 动效底座）** 与 **Task 5（Flutter `lib/ui/core` 动效底座）**，各自通过类型检查与单元测试后**合入主工作区**，再启动 Wave 2。
  - **Wave 2（业务全量迁移）**：主工作区合入 Wave 1 后，并行派发 **Task 2、Task 3、Task 4**（Web / Extension / Editor-Host）与 **Task 6、Task 7**（Flutter Features），所有文件归属严格互斥。
  - **Wave 3（清零与总验收）**：待 Tasks 2–7 全部合入后，执行 **Task 8**，统一删除过渡期保留的 Web 旧 Hook 与 CSS 胶水、同步设计系统文档、完成 Playwright E2E 与 Flutter 测试迁移并运行全仓门禁。
- **Tech Stack**：
  - Web / `@dontsapp/ui` / Extension：`react@19.2.8`、`motion`（`motion/react` v12+）、`@number-flow/react`、`radix-ui@1.8.1`、`cmdk@1.1.1`、`@dnd-kit/sortable@10.0.0`、Tailwind CSS v4。
  - Editor Host：纯 Vanilla TypeScript + CSS（零 React 依赖），通过镜像 CSS `--da-spring-*` `linear()` 变量同步质感。
  - Flutter：`flutter` SDK（`SpringDescription`、`SpringSimulation`、`CustomPainter`、`MultiChildRenderObjectWidget`）、`shadcn_ui@^0.61.2`、`flutter_animate@^4.5.2`、`flutter_staggered_grid_view@0.7.0`。
- **Spec**：[docs/superpowers/specs/2026-12-19-unified-motion-design.md](../specs/2026-12-19-unified-motion-design.md)

---

## Global Constraints（全局硬约束）

1. **Wave 串行合入规则**：`packages/ui`（Task 1）与 `apps/flutter_client/lib/ui/core`（Task 5）必须在 Wave 1 独立开发、通过各自验证并合入主工作区后，才能派发 Wave 2（Tasks 2–4、6–7）；Wave 2 期间**保留** `apps/web/src/ui/use-content-arrival.ts`、`apps/web/src/ui/use-media-query.ts` 与 `packages/ui/src/kit/transitions.css` 的过渡期旧工具类以免阻塞并行切片，统一在 Wave 3（Task 8）确认全仓 `grep` 清零后删除。
2. **文件长度守卫（<= 600 行）**：所有新增或修改的生产 `.ts`/`.tsx`/`.dart` 文件不得超过 600 行（`scripts/check-file-length.mjs`，全仓仅豁免 `da_tokens.dart`）。临近上限文件（`da_sliding_track.dart` 543 行、`workspace_activity_heatmap.dart` 535 行、`agent_composer_card.dart` 569 行、`agent_screen_main_column.dart` 567 行、`agent_thread_view.dart` 586 行、`captures_screen.dart` 556 行）严禁直接塞入新动效逻辑，必须按本计划拆出独立模块。
3. **Web 样式边界守卫（`apps/web/tests/unit/style-boundaries.test.ts`）**：`apps/web/src` 内禁止新建 `.css` 文件；公共样式总行数 < 1500 行；`apps/web/src/features/personal-agent/designme/theme.css` 必须严格通过 `postcss` 作用域校验且禁止出现 `12–16px` 非法圆角。
4. **Web 编辑器坐标系与 IME 护栏**：`AppShell` `<main>`、`ReadingFrame`、`.workspace-main`、`.writing-canvas` **严禁**拥有非 `none` 的 CSS `transform`；`Floating UI` 浮层（`SlashMenu`、`InternalLinkMenu`、`BlockActionsMenu`、`SelectionToolbar`、`TableToolbar`、`LinkHoverCard`、`PagePreview`）禁止过渡 `left`/`top`；`isComposing` 期间禁止弹出或抢夺焦点；离页保存校验不等待退场动画结束。
5. **Flutter PlatformView 隔离护栏**：`EditorView`、`AppKitView`、`AndroidViewSurface`、`HtmlRuntimePreview` 与 `buildEmbeddedWebView` **严禁**被 `Opacity`、`FadeTransition`、`ScaleTransition`、`Transform`、`AnimatedOpacity`、`ClipRect`/`ClipRRect` 动态动画或 `BackdropFilter` 包裹；所有宿主内嵌 WebView 的弹窗必须传 `showDaDialog(..., containsPlatformView: true)`。
6. **公开博客边界**：`backend/blog/frontend` 及共享给公开博客的 `packages/editor/src/browser/rich-blocks.css` / `rich-block-renderer.ts` 保持原样不改动。

---

## Review Focus（最易漏的 6 个边界条件与对应测试）

1. **Flutter PlatformView 弹窗零动画包裹**（对应 Task 5 & Task 7 测试）：`showBlogPublicationPreviewDialog` 及其他 10 处裸 `showDialog` 迁移后，含 `buildEmbeddedWebView` 的弹窗树上层不得存在 `FadeTransition`、`ScaleTransition` 或 `Transform` 包装；`grep -rn "\bshowDialog\b" apps/flutter_client/lib` 除 `da_overlay.dart` 外为 0。
2. **Web 编辑器祖先零 `transform` 与 `ReadingFrame` 单次重排**（对应 Task 2 & Task 4 & Task 8 E2E）：侧栏/右栏开合时，`.workspace-main` / `.writing-canvas` 计算样式 `transform === 'none'`，光标/首可见块滚动锚定偏移 < 1px，IME 组合输入不被打断。
3. **Radix `Dialog` 居中保护、受控/非受控同步与 `Sheet` 拖拽速度关闭**（对应 Task 1 测试）：`DialogContent` 外层居中 `translate(-50%, -50%)` 与内层 `motion.div` 分离，防止缩放动画覆盖居中；非受控 `<Dialog>` / `<Sheet>` / `<Popover>` 经 Root Context 同步 `open` 后 `<AnimatePresence>` + `forceMount` 退场不闪断；`Sheet` `drag="y"` 快速下滑（`velocity.y > 400`）或拖拽 > 35% 高度可触发 `close()` 并沿速度滑出。
4. **多实例 `layoutId` 防串台 & `CaptureMasonryWall` 跨栏飞跃**（对应 Task 1 & Task 3 测试）：同屏渲染两个 `<Tabs>` 或 `<Segmented>` 时，各自 `useId()` 生成独立 `layoutId`，切换其一不会导致另一个指示器跨容器乱飞；`CaptureMasonryWall` 使用 `<LayoutGroup>` + 每卡唯一 `layoutId={`capture-card-${card.id}`}` 实现跨栏与 `masonry <-> list` 平滑重排。
5. **运行期热切换 `prefers-reduced-motion` & Flutter `pumpAndSettle()` 收敛**（对应 Task 1 & Task 5 & Task 8 测试）：Web 弹窗/抽屉退出中途将媒体查询切换为 `prefers-reduced-motion: reduce` 时，退场节点立即结算并归还焦点；Flutter `DaSpringCurve` / `DaSpringController` 在 `Tolerance(distance: 0.001, velocity: 0.001)` + 1000ms 兜底内必然停止 Ticker，`DaMotion.shouldAnimateAmbient` 在 `disableContinuousAnimations = true` 时零活跃 Ticker。
6. **`apps/editor-host` CSS 镜像同步**（对应 Task 4 & Task 8 测试）：`apps/editor-host/public/editor.css` 逐字镜像 `packages/ui/src/kit/theme.css` 的 `--da-spring-*`、`--da-dur-*` 与统一 `1500ms` `block-target-flash`，由 `tests/tooling/` 工具测试自动比对防止后续漂移。

---

## Wave 1：跨端动效底座（先独立开发验证并合入主工作区）

### Task 1：Web 动效底座、`@dontsapp/ui` 与根挂载（Slice 1）

- **Files**（严禁触碰业务 feature 文件）：
  - `packages/ui/package.json`（新增 `motion`、`@number-flow/react`）
  - `apps/web/package.json`（新增 `motion`、`@number-flow/react`，移除 `tw-animate-css`）
  - `apps/web/src/styles/tailwind.css`（移除 `@import "tw-animate-css";`）
  - `apps/web/src/app/providers.tsx`（挂载 `<MotionRoot>`）
  - `packages/ui/src/kit/theme.css`（新增 `--da-spring-*` 与 `--da-spring-*-dur`；旧 `--da-dur-tab`/`panel`/`shared`/`--da-ease-out` 暂留 alias 至 Task 8 删除）
  - `packages/ui/src/kit/transitions.css`（暂留 `da-overlay-in`/`da-check-pop`/`da-content-enter`/`da-panel-enter` 至 Task 8 清零后删除；移除仅由 `@dontsapp/ui` 自身消费的 `[data-shared-surface]` 与 Radix `@starting-style` 胶水）
  - `packages/ui/src/kit/motion.ts`（纯 TS 唯一动效与媒体查询事实源，并重导出 `motion-primitives.tsx` 的 JSX 组件）
  - `packages/ui/src/kit/motion-primitives.tsx` *(新增：承载 `MotionRoot` 与 `ContentArrival` JSX 组件，避免 `.ts` 含 JSX 报错)*
  - `packages/ui/src/kit/selection-indicator.tsx`（**删除**）
  - `packages/ui/src/kit/dialog-origin.ts`（**删除 `matchSharedExit`**，保留 `DialogOrigin`、`measureDialogOrigin`、`dialogOriginStyle`）
  - `packages/ui/src/kit/rolling-number.tsx` *(新增)*
  - `packages/ui/src/kit/figure.tsx`、`list-row.tsx`、`button.tsx`、`checkbox.tsx`、`switch.tsx`、`tabs.tsx`、`segmented.tsx`、`disclosure-body.tsx`、`toast-stack.tsx`、`dialog.tsx`、`sheet.tsx`、`popover.tsx`、`dropdown-menu.tsx`、`context-menu.tsx`、`select.tsx`、`combobox.tsx`、`tooltip.tsx`、`command.tsx`
  - `apps/web/tests/unit/kit/theme.test.ts`、`controls.test.tsx`、`overlays.test.tsx`、`command.test.tsx`、`motion.test.tsx` *(新增)*、`apps/web/tests/unit/ui/dialog.test.tsx`、`toast-stack.test.tsx`（遵守 `tests/tooling/test-layout.test.mjs`，不在 `packages/*/src/` 下放测试文件）

- **Interfaces**：
  - **CSS 变量（`packages/ui/src/kit/theme.css` `:root`，exact computed RK4 samples matching Flutter `SpringDescription`）**：
    ```css
    --da-spring-tactile-dur: 220ms;
    --da-spring-tactile: linear(0, 0.0522, 0.1711, 0.3048, 0.45, 0.5823, 0.695, 0.7803, 0.8523, 0.906, 0.9446, 0.9696, 0.9875, 0.9986, 1.0048, 1.0077, 1);
    --da-spring-snappy-dur: 280ms;
    --da-spring-snappy: linear(0, 0.061, 0.1882, 0.3479, 0.4958, 0.6341, 0.7418, 0.8308, 0.8933, 0.9402, 0.9702, 0.9904, 1.0017, 1.0079, 1.0102, 1.0104, 1);
    --da-spring-fluid-dur: 420ms;
    --da-spring-fluid: linear(0, 0.0782, 0.2486, 0.4284, 0.5899, 0.7208, 0.8226, 0.8918, 0.9386, 0.9685, 0.9871, 0.997, 1.0019, 1.004, 1.0043, 1.0039, 1);
    --da-spring-bouncy-dur: 460ms;
    --da-spring-bouncy: linear(0, 0.1381, 0.419, 0.6919, 0.9074, 1.0364, 1.0908, 1.0956, 1.0748, 1.0461, 1.0206, 1.0034, 0.9937, 0.9905, 0.9913, 0.9937, 1);
    --da-dur-fast: 110ms;
    --da-dur-overlay: 140ms;
    --da-dur-skeleton: 1900ms;
    --da-dur-ambient: 2000ms;
    ```
  - **Produces（`@dontsapp/ui/kit/motion`）**：
    - `export const DA_SPRINGS = { tactile: { type: 'spring', stiffness: 520, damping: 34, mass: 0.8 }, snappy: { type: 'spring', stiffness: 420, damping: 32, mass: 0.9 }, fluid: { type: 'spring', stiffness: 300, damping: 30, mass: 1.0 }, bouncy: { type: 'spring', stiffness: 380, damping: 22, mass: 0.9 } } as const;`
    - `export const DA_DURATIONS = { fast: 0.11, overlay: 0.14, skeleton: 1.9, ambient: 2.0 } as const;`
    - `export const REDUCED_MOTION_QUERY = '(prefers-reduced-motion: reduce)';`
    - `export function matchesMediaQuery(query: string, defaultValue?: boolean): boolean`
    - `export function prefersReducedMotion(): boolean`
    - `export function preferredScrollBehavior(): ScrollBehavior`
    - `export function subscribeMediaQuery(query: string, listen: () => void): () => void`
    - `export function useMediaQuery(query: string | undefined, defaultValue?: boolean): boolean`
    - `export function usePrefersReducedMotion(): boolean`
    - `export function MotionRoot({ children }: { children: ReactNode }): JSX.Element`（位于 `motion-primitives.tsx` 并由 `motion.ts` 重导出；封装 `<MotionConfig reducedMotion="user">`；全仓直接使用 `motion/react` 的 `motion` / `AnimatePresence` / `LayoutGroup`，不使用 `<LazyMotion strict>`，确保独立单测 `render(<Dialog />)` 无需外层包装即可完整运行）
    - `export function ContentArrival({ identity, className, children }: { identity: string | null; className?: string; children: ReactNode }): JSX.Element`（位于 `motion-primitives.tsx` 并由 `motion.ts` 重导出；仅纯 `opacity: 0.92 -> 1` `140ms`，绝不施加 `transform`）
    - `export function useReaderTurn(id: string | null, index: number, ready: boolean, secondary?: boolean): RefObject<HTMLDivElement | null>`（统一 `useCaptureTurn` 与 `useSubscriptionArticleTurn`）
  - **Produces（`@dontsapp/ui/kit/rolling-number` & `@dontsapp/ui/kit/figure`）**：
    - `RollingNumberProps`：`{ value: number; format?: Intl.NumberFormatOptions; locales?: string | string[]; prefix?: string; suffix?: string; className?: string; tabular?: boolean; animate?: boolean }`（底层封装 `@number-flow/react` + `respectMotionPreference`）。
    - `Figure` / `StatTile`：`parts`/`value` 为数值时默认启用 `RollingNumber`（可传 `animate?: boolean`，默认 `true`），保留 `da-figure` 字重 500、基线单位与加载非 0 闪烁语义。
  - **Produces（Overlays & Controls 关键约定）**：
    - `Dialog` / `Sheet` / `Popover` / `DropdownMenu` / `ContextMenu` / `Select` / `HoverCard` / `Tooltip`：Root 通过内部 Context 同步受控与非受控 `open` 状态（`defaultOpen` + `open` + `onOpenChange`），并在 Content 使用 `<AnimatePresence>` + `forceMount`；`DialogContent` 外层定位壳保留 `fixed left-1/2 top-1/2 -translate-x-1/2 -translate-y-1/2`（`sharedOrigin` 时支持源矩形到目标盒插值），内层 `motion.div` 施加 `scale`/`y`/`opacity`，**严禁覆盖外层居中 `translate`**；`Sheet` Context 暴露 `close: () => void`，`side="bottom"` 支持 `motion.div` `drag="y"`（`dragConstraints={{ top: 0 }}`，松手 `offset.y > 96 || velocity.y > 400` 触发 `close()`）。
    - `TabsList` & `Segmented`：使用 `React.useId()` 隔离 `layoutId`（`da-tabs-pill-${id}` / `da-segmented-pill-${id}`）+ `motion.span` `transition={DA_SPRINGS.snappy}`。
    - `DisclosureBody`：基于 `motion` + `ResizeObserver` 处理 `height: 0 <-> auto` 与 `DA_SPRINGS.fluid`，关闭时立即 `inert={!open}`，中途切换 `reduced` 立即结算。
    - `ToastStack`：`AnimatePresence(mode="popLayout")` + `motion.li layout="position"`。
    - `Button`：`busy` 状态增加 `Spinner` 与标签的 `opacity` 交叉过渡（`DA_DURATIONS.fast`），`whileTap` 与 `active:scale-[0.97]` 对齐 `DA_SPRINGS.tactile`；`ListRow` 统一按压反馈 `scale: 0.985` + `opacity: 0.78`。

- **Test / Verification**：
  - `corepack pnpm --filter @dontsapp/ui check`
  - `corepack pnpm --filter @dontsapp/web exec vitest run tests/unit/kit/ tests/unit/ui/button.test.tsx tests/unit/ui/dialog.test.tsx tests/unit/ui/toast-stack.test.tsx tests/unit/ui/segmented-control.test.tsx tests/unit/ui/select.test.tsx tests/unit/ui/tooltip.test.tsx`
  - 单测必须显式覆盖：(1) 同屏双 `<Tabs>` / `<Segmented>` 切换不串 `layoutId`；(2) 非受控 `<Dialog>` 打开居中类仍在且 Esc 退出后归还焦点；(3) `<Sheet side="bottom">` `drag="y"` 超阈值触发关闭；(4) 退出途中使用 `subscribeMediaQuery` 切换 `prefers-reduced-motion: reduce` 立即释放焦点。

---

### Task 5：Flutter 动效底座与核心原语（Slice 5）

- **Files**（严禁触碰 `lib/app/*` 或 `lib/features/*`）：
  - `apps/flutter_client/lib/ui/core/da_motion_tokens.dart`（重构 v2 Token）
  - `apps/flutter_client/lib/ui/core/da_spring.dart` *(新增)*
  - `apps/flutter_client/lib/ui/core/da_press_feedback.dart` *(新增)*
  - `apps/flutter_client/lib/ui/core/da_rolling_number.dart` *(新增)*
  - `apps/flutter_client/lib/ui/core/da_reflow.dart` *(新增)*
  - `apps/flutter_client/lib/ui/core/da_motion.dart`（export 新原语）
  - `apps/flutter_client/lib/ui/core/ui_core.dart`（export 新原语）
  - `apps/flutter_client/lib/ui/core/da_disclosure_transitions.dart`（速度感知 `DaPanelTransition` + `DaAnimatedDisclosure` + 新增 `DaDisclosureChevron`）
  - `apps/flutter_client/lib/ui/core/da_sliding_track.dart`（支持 `axis: Axis.horizontal | Axis.vertical` + `SpringSimulation`）
  - `apps/flutter_client/lib/ui/core/da_view_transitions.dart`（修复连续切页丢目标 Bug）
  - `apps/flutter_client/lib/ui/core/da_overlay.dart`、`da_shad_overlay_theme.dart`、`da_figure.dart`、`da_toast.dart`、`da_status.dart`、`da_glass.dart`、`da_list_panel.dart`、`da_panel_tiles.dart`、`da_segmented_control.dart`、`settings_group.dart`
  - `apps/flutter_client/test/ui/core/da_motion_test.dart`、`da_view_transition_test.dart`、`da_spring_test.dart` *(新增)*、`da_rolling_number_test.dart` *(新增)*、`da_reflow_test.dart` *(新增)*

- **Interfaces**：
  - **Produces（`da_motion_tokens.dart` `DaMotion`）**：
    - `static const SpringDescription springTactile = SpringDescription(mass: 0.8, stiffness: 520, damping: 34);`
    - `static const SpringDescription springSnappy = SpringDescription(mass: 0.9, stiffness: 420, damping: 32);`
    - `static const SpringDescription springFluid = SpringDescription(mass: 1.0, stiffness: 300, damping: 30);`
    - `static const SpringDescription springBouncy = SpringDescription(mass: 0.9, stiffness: 380, damping: 22);`
    - `static const Duration fadeFast = Duration(milliseconds: 110);`
    - `static const Duration fadeOverlay = Duration(milliseconds: 140);`
    - `static const Duration skeletonPulse = Duration(milliseconds: 1900);`
    - `static const Duration ambientBreath = Duration(milliseconds: 2000);`
    - `static bool disableContinuousAnimations = false;`
    - `static bool isReduced(BuildContext context)`
    - `static bool shouldAnimateAmbient(BuildContext context)`
    - `static Duration resolve(BuildContext context, Duration duration)` / `fadeFastOf(context)` / `fadeOverlayOf(context)`
    - 删除：`press`、`fast`、`overlay`、`navigation`、`crossFade`、`expand`、`view`、`segment`、`navPill`、`tab`、`panel`、`sharedElement`、`figure`、`panelInEffects`、`Curves.easeOutCubic`、`Curves.easeIn` 等旧常量。
    - 保留并统一 `popoverEffects(context)`、`dialogInEffects(context)`、`dialogOutEffects(context)`、`toastInEffects(context)`、`toastOutEffects(context)`（内部基于 `DaSpringCurve(springSnappy)` + `fadeFast`/`fadeOverlay`，**构建期按 `isReduced(context)` 返回空列表**；`da_shad_overlay_theme.dart` 改为传入基于 `DaSpringCurve` 的动态效果而非未检查无障碍的静态列表）。
  - **Produces（`da_spring.dart`）**：
    - `class DaSpringCurve extends Curve { const DaSpringCurve(this.spring, {this.tolerance = const Tolerance(distance: 0.001, velocity: 0.001)}); ... }`（内部预采样或缓存近似，保证 `transformInternal(0) == 0`、`transformInternal(1) == 1` 且单调/稳定，供 `DaAnimatedSurface` / `AnimatedScale` 使用）。
    - `class DaSpringController`（包装 `AnimationController.unbounded` 或 `[0,1]` 控制器，提供 `TickerFuture animateToSpring(double target, {required SpringDescription spring, double velocity = 0, bool reduced = false})`：使用 `SpringSimulation(spring, value, target, velocity, tolerance: const Tolerance(distance: 0.001, velocity: 0.001))`，`reduced` 时直接 `value = target` 零 Tick；并带 1000ms 安全收敛上限以保障 `pumpAndSettle()`）。
  - **Produces（`da_press_feedback.dart`）**：
    - `enum DaPressVariant { capsule, row }`（`capsule`: `scale 0.97, opacity 0.72`; `row`: `scale 0.985, opacity 0.78`）
    - `class DaPressFeedback extends StatefulWidget`：`{ required Widget child, VoidCallback? onTap, VoidCallback? onLongPress, DaPressVariant variant = DaPressVariant.capsule, bool enabled = true, MouseCursor? cursor }`，统一桌面 hover 与触控按压 `DaSpringCurve(DaMotion.springTactile)`。
  - **Produces（`da_disclosure_transitions.dart`）**：
    - `class DaDisclosureChevron extends StatelessWidget`：`{ required bool expanded, double collapsedTurns = 0.0, double expandedTurns = 0.25, Color? color, double size = 16 }`（统一使用 `DaSpringCurve(DaMotion.springSnappy)` 旋转，取代全仓 5 处分叉）。
    - `DaPanelTransition` + `DaPanelDragHandle`：升级 `_settle(double velocity)` 将拖拽结束像素速度归一化为 `-velocity / extent` 并调用 `SpringSimulation(DaMotion.springFluid, ...)`，实现释放惯性延续。
    - `DaAnimatedDisclosure`：改为由 `DaSpringController` (`DaMotion.springFluid`) 驱动展开/收起，移除硬编码 `Curves.easeInCubic`。
  - **Produces（`da_sliding_track.dart`）**：
    - 新增 `this.axis = Axis.horizontal`，同时支持水平与垂直轨道；底层控制器由 `SpringSimulation(DaMotion.springSnappy, ...)` 驱动，支持实时手势拖拽 `dragOffset` 跟随。
  - **Produces（`da_rolling_number.dart`）**：
    - `class DaRollingNumber extends StatefulWidget`：`{ required String value, required TextStyle style, bool animate = true, TextAlign textAlign = TextAlign.start }`（支持逐位垂直滚轮过渡，位数变化平滑增减宽度，`DaMotion.isReduced` 时静默直达）。
    - `DaFigure`（`da_figure.dart`）：新增 `this.animate = true`，当 `animate && !DaMotion.isReduced(context)` 时对数字段使用 `DaRollingNumber` 并保持基线 `ink2` 单位与 `w500` 字重。
  - **Produces（`da_reflow.dart`）**：
    - `class DaReflowColumn extends MultiChildRenderObjectWidget` / `class DaReflowGrid extends StatefulWidget`：记录上帧各 `Key` 子项相对偏移 `(dx, dy)`，用 `DaSpringController(springFluid)` 插值归零，严格在 `Tolerance` 内停表。
  - **Produces（`da_view_transitions.dart`）**：
    - 修复 `DaViewTransition.didUpdateWidget`：移除 `&& !_controller.isAnimating`，当 `destination` 变化且 `enabled && !isReduced` 时直接 ` _controller.forward(from: 0)`（或从 `0.9` 延续），绝不丢弃快速连按的目标页动画；保留 `enabled: false` 与 `unanimatedIndices` 平台视图绝对绕过。
  - **Produces（`da_toast.dart`, `da_status.dart`, `settings_group.dart`, `da_overlay.dart`）**：
    - `_DaToastActionPill` 改用 `DaAnimatedSurface`；`DaBreathingDot` 改用 `DaMotion.ambientBreath`（2000ms）；`SettingsRow` 的 `expandedChild` 包裹 `DaAnimatedDisclosure`；`showDaBottomSheet` 采用 `DaSpringCurve(DaMotion.springFluid)` 与 `fadeOverlay`。

- **Test / Verification**：
  - `cd apps/flutter_client && flutter analyze`
  - `cd apps/flutter_client && flutter test test/ui/core/`
  - `corepack pnpm check:file-length`（确保所有 `lib/ui/core/*.dart` 除 `da_tokens.dart` 外均 `<= 600` 行）
  - 单测必须显式覆盖：(1) `DaSpringCurve` & `DaSpringController` 在 `pumpAndSettle()` 下干净停表、`isReduced` 零 Tick；(2) `DaPanelDragHandle` 带甩动速度释放沿惯性滑出；(3) `DaViewTransition` 快速连续切换 `destination` 不丢帧、`enabled: false` 零 `FadeTransition`；(4) `DaRollingNumber` 位数增减（`9 -> 10`）平滑过渡；(5) `DaSlidingTrack(axis: Axis.vertical)` 垂直滑移；(6) `showDaDialog(containsPlatformView: true)` 零 `FadeTransition`/`ScaleTransition`/`Transform`。

---

## Wave 2：业务全量迁移（Wave 1 合入主工作区后并行执行）

### Task 2：Web 外壳、导航、首页/图表与基础 UI 组合（Slice 2）

- **Files**（严格互斥）：
  - `apps/web/src/features/shell/*`（`app-shell.tsx`、`area-nav.tsx`、`mobile-nav.tsx`、`top-bar.tsx`、`command-palette.tsx`、`reading-frame.tsx` 等）
  - `apps/web/src/ui/inline-side-panel.tsx`、`loading-placeholder.tsx`、`toast-notice.tsx`（**本 Task 不删除 `use-content-arrival.ts` 与 `use-media-query.ts`，留待 Task 8**）
  - `apps/web/src/platform/preload-recovery.ts`
  - `apps/web/src/features/dev/*`（`design-system-sections.tsx` 等）
  - `apps/web/src/features/workspace/workspace-home.tsx`、`workspace-activity.tsx`、`workspace-activity-day.tsx`、`workspace-activity-chart.tsx` *(新增，拆分以保 `< 600` 行)*
  - `apps/web/tests/unit/app/*`、`apps/web/tests/unit/ui/toast-notice.test.tsx`、`apps/web/tests/unit/features/workspace/`

- **Interfaces**：
  - **Consumes**：Task 1 导出的 `@dontsapp/ui/kit/motion`（`DA_SPRINGS`、`DA_DURATIONS`、`ContentArrival`、`usePrefersReducedMotion`、`useMediaQuery`、`preferredScrollBehavior`）、`RollingNumber`、`Figure`、`StatTile`、`Segmented`、`Button`、`ListRow`。
  - **Produces**：
    - `AreaNav`、`MobileNav`：`layoutId="area-nav-pill"` 与 `layoutId="mobile-nav-pill"` 的 `motion.span` `well` 胶囊（`DA_SPRINGS.snappy`）。
    - `AppShell` 侧栏 & `InlineSidePanel`：由 `DA_SPRINGS.fluid` 驱动开合（`resizing=true` 立即 `duration: 0` 直跟指针）；`InlineSidePanel` 新增 `onExitComplete?: () => void` prop（在 `!open` 退场动画结束时回调，若 `resizing` 或 `prefersReducedMotion()` 则在结算帧立即触发），供 Task 3 `CaptureSplitPane` 安全卸载；`<main>` 使用 `<ContentArrival>`（仅 `opacity: 0.92 -> 1`，零 `transform`）。
    - `ReadingFrame`：保留 `left` 锚点补偿算法，改用 `DA_SPRINGS.fluid` 近似 WAAPI / spring，**严禁对 `.workspace-main` / `.writing-canvas` 施加 `transform`**。
    - `TopBar`：滚动 >= 48px 标题胶囊使用 `AnimatePresence` + `DA_SPRINGS.snappy`（`scale: 0.94 -> 1`）。
    - `WorkspaceHome`：Hero / 收集总数使用 `Figure` / `RollingNumber`；近期/收藏行与 `+20` 展开使用 `AnimatePresence` + `motion.div layout="position"`。
    - `WorkspaceActivity` + `workspace-activity-chart.tsx`：范围切换（`7 天 / 30 天 / 全部`）替换为 `<Segmented>`；`ActivityMetrics` & 日计数接入 `RollingNumber`；SVG `travelledPath` / `areaPath` 使用 `motion.path` `pathLength` 入场描绘；`now marker` 使用 `motion.g` `animate={{ x, y }}` `DA_SPRINGS.snappy` 沿曲线滑移；新增 `PointerDown` / `PointerMove` 水平擦洗交互同步日期与浮标（键盘左右键不变）。
    - `loading-placeholder.tsx`、`toast-notice.tsx`、`preload-recovery.ts`、`design-system-sections.tsx`：全部消除 `da-content-enter` / `da-overlay-in` / `da-panel-enter` / `use-content-arrival` / `use-media-query` 引用。

- **Test / Verification**：
  - `corepack pnpm --filter @dontsapp/web check`
  - `corepack pnpm --filter @dontsapp/web exec vitest run tests/unit/ui/toast-notice.test.tsx tests/unit/app/ tests/unit/features/workspace/`
  - `corepack pnpm check:file-length`

---

### Task 3：Web 知识库、收集箱、订阅、回收站、设置、认证与博客发布（Slice 3）

- **Files**（严格互斥）：
  - `apps/web/src/features/captures/*`（含 `capture-masonry-wall.tsx`、`capture-inbox.tsx`、`capture-card.tsx`、`capture-card-parts.tsx`、`quick-capture-bar.tsx`、`capture-detail-dialog.tsx`、`capture-split-pane.tsx`、`capture-detail-sections.tsx`、`capture-entries-section.tsx`；**删除 `detail/use-capture-motion.ts`**）
  - `apps/web/src/features/media/image-viewer.tsx`
  - `apps/web/src/features/navigation/favorite-pages.tsx`
  - `apps/web/src/features/documents/*`（`tag-editor.tsx`、`read-only-document-content.tsx`）
  - `apps/web/src/features/workspace/tree/*`（`sortable-page-row.tsx` 等；**删除 `use-page-tree-motion.ts`**）
  - `apps/web/src/features/workspace/panels/*`（`context-panel.tsx`、`floating-edge-toc.tsx`；**删除 `use-context-panel-motion.ts`**）
  - `apps/web/src/features/workspace/all-docs-view.tsx`、`all-docs-list-content.tsx`、`navigation/document-breadcrumbs.tsx`、`workspace-save-indicator.tsx`、`document-page-more-menu.tsx`、`use-workspace-navigation.ts`
  - `apps/web/src/features/subscriptions/*`（清理局部 `useSubscriptionArticleTurn`）
  - `apps/web/src/features/trash/trash-browser.tsx`
  - `apps/web/src/features/settings/*`、`apps/web/src/features/auth/*`、`apps/web/src/features/blog/*`、`apps/web/src/features/tool-plugin/*`

- **Interfaces**：
  - **Consumes**：Task 1 `@dontsapp/ui/kit/motion`（`DA_SPRINGS`、`DA_DURATIONS`、`ContentArrival`、`useReaderTurn`、`useMediaQuery`、`usePrefersReducedMotion`、`preferredScrollBehavior`）、`Dialog` (`sharedOrigin`)、`DisclosureBody`、`Segmented`、`Tabs`、`RollingNumber`。
  - **Produces**：
    - `CaptureMasonryWall`：外包 `<LayoutGroup id={masonryGroupId}>`，每卡包装 `<motion.div layout="position" layoutId={`capture-card-${card.id}`} transition={DA_SPRINGS.fluid}>` 并配 `AnimatePresence(mode="popLayout")`，解决跨分栏（`distributedColumns`）与 `masonry <-> list` 切换时的卡片飞跃重排；去除 `duration-150` / `duration-300` 硬编码。
    - `AllDocsView` / `AllDocsListContent`：`list/grid` 切换与标签筛选使用独立 `layoutId` 滑块，列表/网格项接入 `layout="position"` + `AnimatePresence`；文档总数接入 `RollingNumber`。
    - `SortablePageTree`：删除 `use-page-tree-motion.ts`；`@dnd-kit/sortable` `isDragging` 时禁用该节点 `layout` 动画让位给指针，其余节点 `layout="position"` (`DA_SPRINGS.fluid`)；折叠箭头使用 `DA_SPRINGS.snappy`。
    - `WorkspaceSaveIndicator`：`AnimatePresence(mode="popLayout")` 状态切换；`FloatingEdgeToc` 展开列表接入 `AnimatePresence` + `DA_SPRINGS.snappy`。
    - `CaptureSplitPane` / `CaptureDetailReader` & `SubscriptionReader`：`CaptureSplitPane` 通过 Task 2 `InlineSidePanel` 新增的 `onExitComplete` 回调触发 `splitId` 清理（替代旧 `surface.getAnimations()` 轮询）；翻页统一调用 `useReaderTurn`；`ImageViewer` 在 `zoom === null` 时走 `DialogContent` 共享源，缩放平移后清空 `origin`。
    - `SettingsPage` / `SettingsNavigation`：`settings-nav-pill` 共享 `layoutId` + `<ContentArrival>`；`ToolPage` 模式切换改用 `<Segmented>`；`BlogSettingsChrome` 删除 `transition-all` 改用 `layoutId`；`LoginPage` / `AuthorizeDevicePage` 卡片使用 `DA_SPRINGS.fluid` 入场与阶段 `AnimatePresence`。
    - 清零 `favorite-pages.tsx`、`tag-editor.tsx`、`document-breadcrumbs.tsx`、`capture-split-pane.tsx`、`capture-detail-sections.tsx` 内的 `da-overlay-in`、`da-check-pop`、`da-panel-enter`。

- **Test / Verification**：
  - `corepack pnpm --filter @dontsapp/web check`
  - `corepack pnpm --filter @dontsapp/web exec vitest run tests/unit/features/`（或受影响的 `captures` / `subscriptions` / `settings` / `blog` / `workspace` 单测）
  - `corepack pnpm check:file-length`

---

### Task 4：Web 编辑器、Personal Agent、Browser Extension 与 Editor Host（Slice 4）

- **Files**（严格互斥）：
  - `apps/web/src/features/editor/*`（`find-replace-panel.tsx`、`page-preview.tsx`、`menus/slash-menu.tsx`、`menus/internal-link-menu.tsx`、`selection/block-controls.tsx`、`toolbars/selection-toolbar.tsx`、`toolbars/table-toolbar.tsx`、`toolbars/link-hover-card.tsx`、`node-views/callout-node-view.tsx`、`use-empty-editor-hint.ts`、`editor-prosemirror.css`、`editor-media.css`）
  - `apps/web/src/features/personal-agent/*`（`designme/theme.css`、`designme/*.tsx`、`composer/*`、`messages/*`、`proposals/*`、`workspace/*`、`conversation/*`、`agent-page.tsx`、`agent-page-chrome.tsx`、`schedules/*`、`skills/*`、`settings/*`）
  - `apps/browser-extension/src/popup/*`（`app.tsx`、`popup.css`、`connection-views.tsx`、`recent-jobs.tsx`）与 `apps/browser-extension/tests/unit/popup.test.tsx`
  - `apps/editor-host/public/editor.css`、`asset-node-view.css`、`code-block.css`、`diagram-block.css`、`src/*.ts`
  - `apps/web/tests/unit/style-boundaries.test.ts`（第 106 行移除已删除的 `|ease-dm$` 豁免）
  - `apps/flutter_client/assets/editor/*`（仅通过 `corepack pnpm --filter @dontsapp/editor-host build` 自动产出，**Task 7 不触碰该目录**）

- **Interfaces**：
  - **Consumes**：Task 1 `@dontsapp/ui/kit/motion`（`MotionRoot`、`DA_SPRINGS`、`DA_DURATIONS`、`ContentArrival`、`usePrefersReducedMotion`、`useMediaQuery`）、`DisclosureBody`、`RollingNumber`、`theme.css` CSS `--da-spring-*` 变量。
  - **Produces**：
    - **Editor**：`SlashMenu`、`InternalLinkMenu`、`SelectionToolbar`、`TableToolbar`、`LinkHoverCard`、`PagePreview`、`BlockControls` 外层 Floating UI 节点保持 `transition-none`（禁止过渡 `left`/`top`），仅在内层表面施加 `DA_SPRINGS.snappy` `opacity` + `scale(0.97 -> 1)` 且 `isComposing` 期间立即让位；统一 `apps/web/src/features/editor/editor-prosemirror.css` `block-target-flash` 为 `1500ms`。
    - **Personal Agent & DesignMe**：
      - `designme/theme.css`：删除 `--ease-dm`、`--dm-r-card`、`--dm-r-box`；将 `@utility dm-panel` 改为 `border-radius: var(--da-radius-tile);`（`24px`），`@utility dm-inset` 改为 `border-radius: var(--da-radius-ribbon);`（`8px`），并同步更新 `apps/web/tests/unit/style-boundaries.test.ts:106` 移除 `|ease-dm$`，**严格通过 `style-boundaries.test.ts` 的 `postcss` AST 检查**。
      - 修复 `designme/code-block.tsx:38`、`designme/message.tsx:28`、`designme/checkpoint.tsx:41`、`messages/execution-detail-views.tsx:39,168,209`、`proposals/checkpoint-group.tsx:201`、`proposals/proposal-card.tsx:309`、`proposals/proposal-inline-views.tsx:227`、`proposals/system-action-card.tsx:149,205` 中的 `rounded-(--dm-r-card)` 与非法 `12–16px` 圆角为 `rounded-da-ribbon`（`8px`）或 `rounded-da-tile`（`24px`）。
      - 统一 7 类折叠面板箭头为 `DA_SPRINGS.snappy`；`Composer` 展开/拖拽、`ConversationScrollButton` 进出、`ContextMeter`（`RollingNumber` + `DA_SPRINGS.fluid`）、`outputs-tab.tsx` / `inline-material-preview.tsx` 改用 `<ContentArrival>`。
    - **Browser Extension**：`apps/browser-extension/src/popup/app.tsx` 挂载 `<MotionRoot>`，标签 Chip 增删与视图切换接入 `AnimatePresence` + `DisclosureBody`，`popup.css` 消费 `--da-spring-tactile` / `--da-spring-snappy`。
    - **Editor Host**：`apps/editor-host/public/editor.css` **逐字镜像** `theme.css` 中的 `--da-spring-tactile` / `--da-spring-snappy`（含 `-dur`）及 `--da-dur-fast: 110ms` / `--da-dur-overlay: 140ms`，`#block-menu` 与 `native-select` 改用 `--da-spring-snappy`，`block-target-flash` 从 `1550ms` 统一为 `1500ms`，并运行 build 同步更新 `apps/flutter_client/assets/editor/`。

- **Test / Verification**：
  - `corepack pnpm --filter @dontsapp/web check`
  - `corepack pnpm --filter @dontsapp/web exec vitest run tests/unit/style-boundaries.test.ts`
  - `corepack pnpm --filter @dontsapp/browser-extension check && corepack pnpm --filter @dontsapp/browser-extension test && corepack pnpm --filter @dontsapp/browser-extension build`
  - `corepack pnpm --filter @dontsapp/editor-host check && corepack pnpm --filter @dontsapp/editor-host build`
  - `corepack pnpm check:file-length`

---

### Task 6：Flutter 外壳、首页/图表、收集箱与文档（Slice 6）

- **Files**（严格互斥）：
  - `apps/flutter_client/lib/app/*`（`donts_app_routes.dart`、`donts_app_workspace.dart`、`workspace_sidebar_frame.dart`、`workspace_floating_sidebar_shell.dart`、`workspace_foldable_rail.dart`、`workspace_mobile_shell_scope.dart`、`workspace_context_panel_host.dart`、`workspace_mobile_account_sheet.dart`、`workspace_mobile_activity_card.dart`、`workspace_mobile_bottom_nav.dart` 评估收口/删除、`document_search.dart`、`document_search_header.dart`、`document_search_preview.dart`、`login_screen.dart`）
  - `apps/flutter_client/lib/features/documents/*`（`workspace_home*.dart`、`workspace_activity*.dart`、`workspace_activity_curve.dart` *(新增，拆分以保持 `workspace_activity_heatmap.dart` < 600 行)*、`all_documents_*.dart`、`document_tree_*.dart`、`document_save_status_indicator.dart`、`foldable_documents_split_pane.dart`）
  - `apps/flutter_client/lib/features/captures/*`（`capture_inbox_views.dart`、`capture_card_tile.dart`、`capture_filter_toolbar.dart`、`capture_quick_bar.dart`、`capture_detail_layout.dart`、`capture_images.dart`、`capture_batch_bar.dart`、`android_share_inbox.dart`）
  - `apps/flutter_client/test/features/captures/capture_motion_test.dart`、`apps/flutter_client/test/features/documents/`

- **Interfaces**：
  - **Consumes**：Task 5 `ui_core.dart`（`DaMotion`、`DaSpringCurve`、`DaSpringController`、`DaPressFeedback`、`DaDisclosureChevron`、`DaRollingNumber`、`DaFigure(animate: true)`、`DaReflowGrid`/`DaReflowColumn`、`DaSlidingTrack(axis: ...)`、`DaAnimatedSurface`、`showDaDialog`、`showDaBottomSheet`）。
  - **Produces**：
    - `WorkspaceFoldableRail`：使用 `DaSlidingTrack(axis: Axis.vertical)` + `DaPanelTransition` 替换 `if (!forceHidden)`。
    - `WorkspaceMobileBottomNav`：核实如无业务调用则删除（Android 手机统一走 `workspace_mobile_shell_scope.dart` `WorkspaceMobileTopBar`），或若保留用于桌面窄视口测试则对齐 `DaMotion.springSnappy`。
    - `WorkspaceMobileActivityCard`、`DocumentSearch` 筛选条、`AllDocumentsSelectionBar`、`FoldableDocumentsSplitPane` 左栏（注意**不包裹右侧 `EditorView`**）：从 `if (...)` 硬切全部接入 `DaAnimatedDisclosure` / `DaPanelTransition`。
    - `WorkspaceHomeHero` & `WorkspaceActivityMetrics`：接入 `DaFigure(animate: true)` / `DaRollingNumber`。
    - `workspace_activity_curve.dart` *(新增)* + `WorkspaceActivityHeatmap`：抽离 `_NativeActivityCurvePainter` 与水平 `GestureDetector`（`onHorizontalDragStart`/`Update` + `HapticFeedback.selectionClick`）擦洗交互，curves draw-in 走 `DaMotion.springFluid`，now-marker 沿曲线插值走 `DaMotion.springSnappy`；第 147 行旋转箭头改用 `DaDisclosureChevron`。
    - `AllDocumentsView` & `CaptureInboxList` & `DocumentTreeSidebar`：替换裸 `AnimatedContainer` 与 `Material/InkWell` 为 `DaAnimatedSurface` + `DaPressFeedback` + `DaReflowGrid`/`DaReflowColumn`；`CaptureDetailLayout` 共享边界 Morph 升级为 `DaMotion.springFluid`；**`features/captures/android_share_inbox.dart:117` 裸 `showDialog` 迁移为 `showDaDialog`**。

- **Test / Verification**：
  - `cd apps/flutter_client && flutter analyze`
  - `cd apps/flutter_client && flutter test test/app/ test/features/captures/ test/features/documents/`
  - `corepack pnpm check:file-length`

---

### Task 7：Flutter Agent、Blog、Subscriptions、Settings 与 Tool（Slice 7）

- **Files**（严格互斥，**不触碰 `assets/editor/`**）：
  - `apps/flutter_client/lib/features/agent/*`（`agent_screen_main_column.dart`、`agent_thread_view.dart`、`agent_markdown_view.dart`、`agent_task_thinking_summary.dart`、`agent_execution_*.dart`、`agent_delegated_task_row.dart`、`agent_composer_card.dart`、`agent_user_input_question.dart`、`agent_context_distribution.dart`、`agent_overview_hub_panel.dart`、`agent_checkpoint_group.dart`、`agent_thread_support.dart`、`agent_task_answer_footer.dart`、`agent_screen_workspace_overlay.dart`、`agent_workspace_canvas.dart`、`rich_blocks/rich_mindmap_block.dart`）
  - `apps/flutter_client/lib/features/blog/*`（`blog_screen_dialogs.dart`、`blog_tag_posts_panel.dart`、`blog_about_editor.dart`、`blog_editor_dialogs.dart`、`blog_screen_chrome.dart`）
  - `apps/flutter_client/lib/features/subscriptions/*`
  - `apps/flutter_client/lib/features/settings/*`（`data_settings.dart`、`shortcuts_settings.dart`、`settings_navigation.dart`）
  - `apps/flutter_client/lib/features/tool/*`（`tool_workspace.dart`、`tool_workspace_views.dart`）
  - `apps/flutter_client/test/features/blog/blog_preview_motion_test.dart` *(新增)*、`apps/flutter_client/test/features/agent/`

- **Interfaces**：
  - **Consumes**：Task 5 `ui_core.dart`（`DaMotion`、`DaSpringCurve`、`DaSpringController`、`DaDisclosureChevron`、`DaPressFeedback`、`DaAnimatedSurface`、`DaRollingNumber`、`showDaDialog`、`DaAnimatedDisclosure`）。
  - **Produces**：
    - **清零剩余 10 处裸 `showDialog`** -> 全部迁移为 `showDaDialog`：
      - **`blog_screen_dialogs.dart:119` (`showBlogPublicationPreviewDialog`) 必须传 `containsPlatformView: true`**，彻底隔离 `BlogPreviewDialog` 内的 `buildEmbeddedWebView`。
      - `blog_tag_posts_panel.dart:15`、`blog_about_editor.dart:72`、`blog_editor_dialogs.dart:18,111`、`data_settings.dart:58,86`、`shortcuts_settings.dart:10`、`rich_blocks/rich_mindmap_block.dart:73`、`tool_workspace_views.dart:27`。
    - **Agent**：`_showJumpToBottom` 替换 `if (...)` 为 `AnimatedSwitcher` (`DaSpringCurve(DaMotion.springSnappy)`)；`AgentMarkdownView` 硬编码 `140ms` 改为 `DaMotion.fadeOverlayOf(context)`；全部折叠箭头统一 `DaDisclosureChevron`；`AgentDelegatedTaskRow._triggerCompletionPop` 改用 `DaMotion.springBouncy`；`AgentComposerCard` / `AgentUserInputQuestion` / `AgentContextDistribution` 裸 `AnimatedContainer` 改用 `DaAnimatedSurface` + `DaRollingNumber`；严禁让 `agent_composer_card.dart`、`agent_screen_main_column.dart`、`agent_thread_view.dart` 超 600 行。
    - **Subscriptions & Tool**：`SubscriptionArticleTransition` 升级 `DaMotion.springSnappy`；`ToolWorkspace` 保持 `DocumentsScreen`/`EditorView` 零变换护栏。

- **Test / Verification**：
  - `grep -rn "\bshowDialog\b" apps/flutter_client/lib`（预期仅 `lib/ui/core/da_overlay.dart` 自身出现）
  - `cd apps/flutter_client && flutter analyze`
  - `cd apps/flutter_client && flutter test test/features/agent/ test/features/blog/ test/features/settings/`
  - `corepack pnpm check:file-length`

---

## Wave 3：旧物清零、文档同步与全仓验收（Tasks 2–7 合入后执行）

### Task 8：旧文件/CSS 清零、设计文档同步与 E2E/Tooling 全量验收（Slice 8）

- **Files**：
  - **删除**：`apps/web/src/ui/use-content-arrival.ts`、`apps/web/src/ui/use-media-query.ts`、`apps/web/tests/unit/ui/use-content-arrival.test.tsx`（由 `<ContentArrival>` 单测替代）
  - **清理**：`packages/ui/src/kit/transitions.css`（清空过渡期保留的 `da-overlay-in`、`da-check-pop`、`da-content-enter`、`da-panel-enter` 等旧类，仅留 `da-now-glow`/`da-skeleton` 或静默回退）；`packages/ui/src/kit/theme.css`（删除过渡期保留的 `--da-dur-tab`、`--da-dur-panel`、`--da-dur-shared`、`--da-ease-out`）
  - **同步文档**：`DESIGN.md`（§6 Motion）、`docs/design/design-system.md`（Token 表、交互动效表、Flutter PlatformView 与 Web `MotionRoot` 规范）
  - **新增/迁移测试**：
    - `tests/tooling/motion-token-sync.test.mjs` *(新增：断言 `apps/editor-host/public/editor.css` 与 `packages/ui/src/kit/theme.css` 的 `--da-spring-*`、`--da-dur-*`、`block-target-flash` 逐字一致，且全仓无遗留 `tw-animate-css` / `--ease-dm` / `--dm-r-card` / `--dm-r-box` / 裸 `showDialog`)*
    - 迁移 7 个 Playwright 动效 E2E：`apps/web/tests/e2e/workbench-motion.spec.ts`、`workspace-reading-motion.spec.ts`、`workspace-motion.spec.ts`、`editor-controls-motion.spec.ts`、`redesign/interaction-motion.spec.ts`、`redesign/shell.spec.ts`、`workspace-activity.spec.ts`（将旧 `CSSTransition` / `400ms` / `da-surface-exit` 字符串断言升级为物理连续性、打断可逆性、`layoutId` 滑移坐标、瀑布流重排、曲线擦洗、零 `transform` 编辑器坐标系、焦点返回与运行期 `prefers-reduced-motion` 热取消断言）

- **Interfaces**：
  - **Consumes**：Tasks 1–7 全部已完成合入的导出与样式体系。
  - **Produces**：全仓单一事实源闭环（0 遗留旧 Hook、0 遗留 CSS 胶水、文档与代码 1:1 匹配、Tooling 自动防漂移）。

- **Test / Verification（全量门禁）**：
  - `grep -rn "use-content-arrival\|use-media-query\|tw-animate-css\|--ease-dm\|--dm-r-card\|--dm-r-box\|da-overlay-in\|da-surface-exit" packages/ui/src apps/web/src apps/browser-extension/src`（预期 0 匹配）
  - `grep -rn "\bshowDialog\b" apps/flutter_client/lib`（预期仅 `lib/ui/core/da_overlay.dart`）
  - `corepack pnpm verify`（涵盖 `lint`、`format:check`、`check:deprecations`、`check:api`、`check:docs`、`check:file-length`、`test:unit`、`check`、`build`、`test:artifact:built`、`test:tooling`）
  - `corepack pnpm test:e2e:chromium`（覆盖迁移后的全部 Playwright 动效与设计系统 E2E）
  - `cd apps/flutter_client && flutter analyze && flutter test`
