# Native 设计系统（液态玻璃 · 方案 A）

DontsApp 全工作区（Web、浏览器扩展、Flutter macOS/Android 与内嵌编辑器 `apps/editor-host`）采用 **Native（液态玻璃 · 方案 A：悬浮玻璃壳 + 静谧实感阅读面）** 设计系统：以暖白/深蓝灰大气画布、顶部冷雾与右上局部暖辉、大连续圆角悬浮磨砂玻璃外壳、克制琥珀点缀与暖辉主胶囊建立空间层次，同时用高可读实感纸面承载长时间连续写作与阅读。

- **视觉母本**：[DESIGN.md](../../DESIGN.md)（Native 设计语言硬性规则）
- **工程规格**：[2026-12-05-native-redesign-design.md](../superpowers/specs/2026-12-05-native-redesign-design.md)
- **开发画廊**：开发环境访问无需登录的 `/dev/design-system`（支持 `?theme=light` / `?theme=dark` 与 `quiet` / `scenic` / `warm-scenic` 大气切换）

> **独立公开博客边界**：公开个人博客站点（`backend/blog/frontend`，见[个人博客](../personal-blog.md)）保留独立视觉体系，不套用工作区 Native 外观。会被公开博客共享导入的 `packages/editor/src/browser/rich-blocks.css` 与 `rich-block-renderer.ts` 保持原样；富文本块与 Mermaid 的 Native 适配在 `apps/web` 与 `apps/editor-host` 侧完成。

## Token

在深色模式下打开文章并展开右侧 Agent，可以同时看到三层。背景的冷暖光透过两侧面板，正文保持接近实色的石墨灰，菜单和输入栏用更亮的边缘区分。切换到原生编辑器或打开减少透明度后，阅读区使用同色实底。此时背景光不再透过纸面，选中行、提示文字和焦点仍应清晰可见。

Web 与浏览器扩展的单一事实源为 [theme.css](../../packages/ui/src/kit/theme.css)（CSS 变量均带 `--da-` 前缀，并通过 `@theme inline` 导出对应 `da-*` Tailwind 工具类）；Flutter 在 [da_tokens.dart](../../apps/flutter_client/lib/ui/core/da_tokens.dart) 中维持 1:1 字段映射；内嵌编辑器 [editor.css](../../apps/editor-host/public/editor.css) 与浏览器扩展 [popup.css](../../apps/browser-extension/src/popup/popup.css) 同步镜像同一套变量。

### Native 原子色

| CSS 名称（`--da-*`） | Flutter `DaTokens` | 浅色（Light） | 暗色（Dark） | 语义与用途 |
| --- | --- | --- | --- | --- |
| `canvas` | `canvas` | `#f6f6f4` | `#141a22` | 大气画布底层（暖白 / 深蓝灰） |
| `well` | `well` | `#ecece9` | `#394453` | 凹槽填充：分段轨道、选中 Tab 胶囊、进度槽、静止柱条、芯片底 |
| `hairline` | `hairline` | `#dcdcd8` | `#424c58` | `0.5px` 行内缩分隔线、`1px` 图表基线与时间轴细线 |
| `ink` | `ink` | `#111113` | `#eef1f4` | 主墨色：主数字、标题、正文、工具栏与未选 Tab 图标 |
| `ink-2` | `ink2` | `#6e6e73` | `#bdc6d1` | 次级灰：眉标、数字单位、副行、裸列表图标、尾随数值、坐标轴 |
| `ink-3` | `ink3` | `#b4b4b9` | `#a4b3c3` | 三级灰：右箭头 chevron、历史/非活跃图标、未来虚线、次刻度 |
| `amber` | `amber` | `#b4791f` | `#e9b45c` | 唯一柔和琥珀点缀（每屏 2–4 处小标记） |
| `glow` | `glow` | `#f2c97a` | `#f3cb84` | 浅辉同族：大气/now marker 光晕、曲线面积填充、唯一主胶囊按钮底色 |
| `glow-hover` | `glowHover` | `#e9bc64` | `#f7d698` | Glow 主胶囊按钮悬停态 |
| `on-glow` | `onGlow` | `#111113` | `#111113` | Glow 主胶囊前景文字/图标（亮暗双主题恒为深墨 `#111113`） |
| `mist` | `mist` | `#dce5eb` | `#34465c` | 大气顶部冷雾渐变起点（仅用于背景层，不填充组件） |
| `dusk` | `dusk` | `#f4e2c8` | `#493c39` | `warm-scenic` 顶部暖暮变体 |
| `glass` | `glass` | `rgb(255 255 255 / 0.72)` | `rgb(49 55 65 / 0.68)` | 标准悬浮磨砂玻璃（配 `blur(24px)`） |
| `glass-chrome` | `glassChrome` | `rgb(255 255 255 / 0.82)` | `rgb(55 65 79 / 0.88)` | 移动端悬浮底栏、菜单、Popover 与玻璃胶囊按钮（配 `blur(26px)`） |
| `glass-fallback` | `glassFallback` | `rgb(255 255 255 / 0.78)` | `rgb(49 55 65 / 0.91)` | 不支持 `backdrop-filter` 时的半透明回退 |
| `glass-solid` | `glassSolid` | `#fbfbfa` | `#2a323e` | 减少透明或高对比模式下的玻璃实色回退 |
| `glass-clear` | `glassClear` | `rgb(255 255 255 / 0.5)` | `rgb(49 55 65 / 0.46)` | `scenic` 首页首张叠压大气的清透玻璃面板 |
| `glass-clear-solid` | `glassClearSolid` | `#f8f8f6` | `#242e39` | 清透玻璃减少透明时的实色回退 |
| `reading-surface` | `readingSurface` | `rgb(255 255 255 / 0.92)` | `rgb(32 37 45 / 0.96)` | 方案 A 桌面长文阅读/写作实感纸面，兼作 Flutter WebView 上方免模糊浮层底色 |
| `reading-surface-solid` | `readingSurfaceSolid` | `#fbfbfa` | `#20252d` | 实感阅读纸面纯色（`editor-host` WebView、降透明与 Flutter 宿主底色） |
| `rim-top` | `rimTop` | `rgb(255 255 255 / 0.95)` | `rgb(230 242 255 / 0.14)` | `0.5px` 顶光细边顶部高光 |
| `rim-bottom` | `rimBottom` | `rgb(255 255 255 / 0.25)` | `rgb(230 242 255 / 0.04)` | `0.5px` 顶光细边底部渐变终点 |
| `rim-flat` | `rimFlat` | `rgb(255 255 255 / 0.8)` | `rgb(230 242 255 / 0.09)` | 单色 `0.5px` 玻璃描边 |
| `danger-solid` | `dangerSolid` | `#c2452d` | `#b83b24` | 实色危险按钮背景 |
| `on-danger` | `onDanger` | `#ffffff` | `#ffffff` | 实色危险前景（与 `danger-solid` 配对，不复用 `on-primary`） |
| `on-solid` | — | `#ffffff` | `#141a22` | 通用语义实底高对比前景 |
| `segment-thumb` | `segmentThumb` | `#ffffff` | `#4a5869` | 分段控件与胶囊标签选中滑块 |
| `field-bg` / `field-border` | — | `rgb(251 251 250 / 0.85)` / `rgb(220 220 216 / 0.9)` | `rgb(24 30 39 / 0.62)` / `rgb(175 199 221 / 0.24)` | Web 输入框、Textarea 与 Select 触发器半透玻璃底与细边 |

### 语义与兼容别名

存量语义 token 全部映射到 Native 体系，保障全仓增量使用一致：

| 名称（`--da-*`） | 浅色（Light） | 暗色（Dark） | 用途与说明 |
| --- | --- | --- | --- |
| `surface` / `subtle` | `var(--da-glass-solid)`（`#fbfbfa`） / `var(--da-well)` | `var(--da-glass-solid)`（`#2a323e`） / `var(--da-well)` | 实色表面与凹槽浅底（兼容富文本块与存量引用） |
| `fg` / `fg-muted` / `fg-faint` | `var(--da-ink)` / `var(--da-ink-2)` / `var(--da-ink-3)` | 同浅色引用 | 正文、次级文字与三级辅助文字 |
| `primary` / `on-primary` | `var(--da-ink)` / `#ffffff` | `var(--da-ink)` / `#111113` | 高对比 Ink 主色（保护存量文本/边框与多选 Checkbox；Glow 主胶囊显式用 `glow` + `on-glow`） |
| `accent` / `accent-soft` / `accent-fg` | `var(--da-amber)` / `rgb(242 201 122 / 0.22)` / `#8c5c14` | `var(--da-amber)` / `rgb(233 180 92 / 0.18)` / `#f3cb84` | 柔和琥珀点缀、22% Glow 选中浅底与高对比琥珀字 |
| `line` / `line-strong` / `control` | `var(--da-hairline)` / `#c8c8c3` / `#d4d4cf` | `var(--da-hairline)` / `#566476` / `#4a5869` | 发丝线、聚焦强细线与开关未选轨道 |
| `hover` / `ring` | `rgb(17 17 19 / 0.045)` / `rgb(180 121 31 / 0.28)` | `rgb(206 226 255 / 0.085)` / `rgb(233 180 92 / 0.55)` | 通用悬停遮罩与琥珀焦点光环 |
| `overlay` / `scrim` | `var(--da-glass)` / `rgb(17 17 19 / 0.24)` | `var(--da-glass)` / `rgb(7 11 18 / 0.5)` | 浮层磨砂底与模态轻量暗罩 |
| `float-bg` / `float-fg` | `#1c1c1e` / `#f5f5f7` | `#394555` / `#eef1f4` | Tooltip 与暗底胶囊提示 |
| `danger` / `danger-tint` | `#c2452d` / `rgb(194 69 45 / 0.11)` | `#ff998a` / `rgb(255 153 138 / 0.14)` | 失败/危险文字与 diff 删除浅底 |
| `warning` / `warning-tint` | `#b4791f` / `rgb(242 201 122 / 0.22)` | `#e9b45c` / `rgb(233 180 92 / 0.16)` | 待确认/未保存（统一归入琥珀色族） |
| `success` / `success-tint` | `#3f7d58` / `rgb(63 125 88 / 0.11)` | `#82cea5` / `rgb(130 206 165 / 0.14)` | 成功/diff 新增文字与浅底 |
| `code-bg` / `code-fg` / `code-head` / `code-muted` | `#f3f3f0` / `#18181b` / `#ecece8` / `#6e6e73` | `#171e27` / `#e2eaf4` / `#2a333f` / `#bdc6d1` | 明暗自适应原生代码块表面与工具栏（浅色暖灰凹面 / 暗色石墨灰，配 `0.5px` `--da-hairline` 描边） |
| `code-keyword` / `code-string` / `code-number` | `#793fa0` / `#2b6b46` / `#9a5d10` | `#c8a4ed` / `#7cc4a0` / `#f3cb84` | 代码块语法高亮（关键词 / 字符串 / 数字，亮暗双主题满足 WCAG AA） |
| `code-function` / `code-type` / `code-property` | `#215896` / `#6b3fa0` / `#a13426` | `#91bcf5` / `#d6c5f5` / `#f28b82` | 代码块语法高亮（函数 / 类型 / 属性；注释沿用 `code-muted` 斜体） |
| `scroll-thumb` | `#9e9ea4` | `#69798c` | 细滚动条滑块 |

> 历史正文标记（`--da-mark-blue/purple`）与图片手柄描边（`--da-on-image-handle`）继续保留，确保既有文档内标记色无缝兼容。

### 圆角、模糊、阴影与动效

| 名称（`--da-*`） | 浅色（Light） | 暗色（Dark） | 用途 |
| --- | --- | --- | --- |
| `radius-track` | `4px` | 同浅色 | 进度条轨道、滚动条 |
| `radius-ribbon` | `8px` | 同浅色 | 周期条、列表内缩略图、Kbd、紧凑菜单项与引用块右侧圆角 |
| `radius-tile` | `24px` | 同浅色 | 统计瓦片、快捷操作瓦片、单行快捷面板、多行 `Textarea`、正文富文本块与扩展卡片 |
| `radius-panel` | `26px` | 同浅色 | 列表面板、悬浮侧栏/右栏、设置分组、收集卡片、下拉菜单与 Popover |
| `radius-hero-panel` | `28px` | 同浅色 | 首页/图表大面板、桌面实感阅读纸面、Dialog、Sheet |
| `radius-full` | `9999px` | 同浅色 | 胶囊：主/次按钮、单行输入/搜索、分段控件、芯片、移动端底栏与工具栏圆钮 |
| `blur` / `blur-glass` | `24px` | `24px` | 液态玻璃标准背景模糊（`ImageFilter.blur(sigma: 24)`） |
| `blur-chrome` | `26px` | `26px` | 悬浮底栏与高密度玻璃浮层模糊 |
| `blur-scrim` | `4px` | `4px` | 模态遮罩轻模糊 |
| `shadow-glass` | `0 10px 30px rgb(17 17 19 / 0.07)` | `0 8px 24px rgb(5 10 17 / 0.18)` | 两种主题都用一层柔影分隔面板与画布，深色面板的顶光从 14% 渐弱到 4%（CSS 内部通过 `--da-shadow-glass-layer` 与顶光内阴影安全合成） |
| `shadow-segment` | `0 1px 3px rgb(0 0 0 / 0.08)` | `0 1px 3px rgb(0 0 0 / 0.3)` | 仅用于分段控件与胶囊标签的选中滑块 |
| `shadow-overlay` | `0 14px 36px rgb(17 17 19 / 0.1)` | `0 14px 36px rgb(5 10 17 / 0.4)` | 跨面板叠加的模态 Dialog / Popover / Toast |
| `dur-fast` / `dur-overlay` | `110ms` / `140ms` | 同浅色 | 按压透明度与快速退场（`110ms`，`DaMotion.fadeFast`）；路由内容静默到达（`0.92 → 1`）、遮罩淡出与流式块淡入（`140ms`，`DaMotion.fadeOverlay`） |
| `dur-skeleton` / `dur-ambient` | `1900ms` / `2000ms` | 同浅色 | 骨架占位合成层呼吸（`1900ms`，`DaMotion.skeletonPulse`）与 now marker 柔光/状态点呼吸（`2000ms`，`DaMotion.ambientBreath`） |
| `spring-tactile`（`--da-spring-tactile-dur: 220ms`） | `linear(...)`（`mass: 0.8, stiffness: 520, damping: 34`） | 同浅色 | 按钮/胶囊/列表行按压回弹（`scale 0.97 + opacity 0.7`）、Switch 滑块、Checkbox 勾选与悬停微浮（`DA_SPRINGS.tactile` / `DaMotion.springTactile`） |
| `spring-snappy`（`--da-spring-snappy-dur: 280ms`） | `linear(...)`（`mass: 0.9, stiffness: 420, damping: 32`） | 同浅色 | `layoutId` / `DaSlidingTrack` 胶囊滑移、Segmented/Tabs 切换、Popover/Menu/Tooltip/Dialog 弹出、now marker 沿曲线滑移与统一折叠箭头旋转（`DA_SPRINGS.snappy` / `DaMotion.springSnappy`） |
| `spring-fluid`（`--da-spring-fluid-dur: 420ms`） | `linear(...)`（`mass: 1.0, stiffness: 300, damping: 30`） | 同浅色 | 侧栏/右栏/抽屉/Sheet 开合（含拖拽释放速度延续）、共享源转场、Disclosure 高度展开、列表/瀑布流/树重排、曲线描绘与数字滚动（`DA_SPRINGS.fluid` / `DaMotion.springFluid`） |
| `spring-bouncy`（`--da-spring-bouncy-dur: 460ms`） | `linear(...)`（`mass: 0.9, stiffness: 380, damping: 22`） | 同浅色 | 仅用于纯图形徽标与任务完成轻弹，**严禁用于带 `ClipRect` / WebView 的容器**（`DA_SPRINGS.bouncy` / `DaMotion.springBouncy`） |

### 字体与数字排版

- **界面系统字体（`font-da-ui`）**：Web 使用 `-apple-system, "SF Pro Text", "SF Pro Display", "PingFang SC", "Hiragino Sans GB", "Noto Sans SC", system-ui, sans-serif`；Flutter 使用 `CupertinoSystemText` 配 `PingFang SC` 回退，均不请求远程字体。全部导航、标题、卡片、按钮、表单、统计、Agent 与扩展严格使用系统字体与句首大写，清除 UI Chrome 上的衬线体、`uppercase` 与宽字距。
- **可选阅读衬线（`font-da-serif`）**：`--da-font-reading-serif`（`"Songti SC", "STSong", "Noto Serif SC", Georgia, serif`）**仅**用于用户开启衬线偏好的长文文档标题、正文（`[data-reading-font="serif"]` / `:root[data-font="serif"]` / `EditorAppearance.serif`）及设置页正文字样预览。
- **等宽字体（`font-da-mono`）**：`"JetBrains Mono", ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace`，用于代码块、行内代码、终端与快捷键。
- **主数字与等宽数字**：Hero（`72–96px`）、面板（`48–64px`）与瓦片（`32–36px`）主数字通过 `da-figure` / `DaFigure` 设为 `500` 中等字重比例数字（`line-height: 1.05`、拉丁/数字字距 `-0.025em`、中文恒为 `0`），配同基线约 40% 字号的 `ink-2` 单位；行尾数值、印章、时间戳与图表坐标轴一律启用 `da-tabular` / `tabularTextStyle`（`tabular-nums`）。

## 使用规则与安全护栏

- **Glow 对比度护栏**：`--da-primary` / `DaTokens.primary` 保持高对比 Ink（`#111113` / `#eef1f4`）与 `--da-on-primary`（`#ffffff` / `#111113`），确保既有前景色/细边线维持 AA 可读性，且列表多选 `Checkbox` 不消耗琥珀预算。Native Glow 主行动胶囊（`Button variant="primary"`、主发送键、扩展主按钮、移动端收集箱独立 `+` 圆键、Flutter `ShadButton.primary` / `FilledButton`）显式绑定 `bg-da-glow text-da-on-glow hover:bg-da-glow-hover`（Flutter `tokens.glow` / `glowHover` / `onGlow`），亮暗模式前景恒为 `#111113`，**严禁白字配黄/琥珀**。实色危险按钮显式绑定 `bg-da-danger-solid text-da-on-danger`（`#ffffff`）。
- **每屏 2–4 处琥珀预算**：柔和琥珀 `#b4791f` / `#e9b45c` 每屏严格限制在 2–4 处小标记（激活导航项、至多 1 条“当前/待处理”行、活动图表曲线与 now marker 合算 1 处、上下文胶囊图标/输入光标/激活下划线），Glow 主胶囊每屏至多 1 个。不引入第二强调色或系统蓝，列表图标为裸 18px 线性图标不套彩色方块/圆底，普通数值涨跌不加红绿，状态色必须配明确中文文案。
- **大气背景（Atmosphere Backdrop）**：在根视口层绘制一次、`pointer-events: none`，延伸至移动端状态栏下方（Web 移除 `html[data-platform="mobile"]::before` 实色遮罩，Flutter 绘制于 `SafeArea` 之后）。包含三档变体：
  - **`quiet`（默认）**：文档写作、收集箱、Agent 对话、全部页面、回收站、设置、博客管理、工具插件与浏览器扩展 Popup。浅色冷雾高 `330px`，暖辉半径 `250px`。深色冷雾在 `470px` 内过渡到深蓝灰，右上角以 28% 的 `#ea9e64` 投下暖光，半径为屏宽的 75%，最大 `450px`。
  - **`scenic`（视觉引导）**：工作区首页、登录/设备授权页与 Agent 空态 Hero。顶部 `580px` 三段冷暖天雾 + 右上 `80% / 175px` 太阳柔辉（浅色半径最大 `420px`，深色最大 `480px`）+ 远离数字的 `30px` 柔焦奶油光盘。
  - **`warm-scenic`（可选预留）**：顶部改用 `dusk`，用于发布成功回执或里程碑展示。
- **输入框轮廓**　原生端「随手记卡片」正文即使只有一行字，也按多行框绘制。聚焦、失焦、报错和禁用时都保留 24 dp 圆角，只有边线颜色和粗细随状态变化。下方的单行标签输入仍使用胶囊。Material 多行框复用 [textAreaDecoration](../../apps/flutter_client/lib/ui/core/da_text_area.dart)，多行 ShadInput 使用 [textareaTheme](../../apps/flutter_client/lib/ui/core/da_shad_theme.dart)。已由外层绘制边框的输入区保持内部无边框。
- **四级玻璃与实感纸面层级**（禁止玻璃套玻璃；面板内子块使用 `bg-da-well` 或 `0.5px` `--da-hairline` 分隔；严禁出现 `8px–24px` 之间的 `12–16px` 卡片圆角，多行 `Textarea` 与富文本块显式用 `24px`）：

| 层级 | Web 工具类 / `GlassPanel` | Flutter 原语（`da_glass.dart`） | 填充与模糊 | 用途与说明 |
| --- | --- | --- | --- | --- |
| 标准玻璃 | `da-glass-panel` / `material="glass"` | `DaGlassPanel`（`DaGlassMaterial.glass`） | Light `0.72` / Dark `0.68` + `blur(24px)` + `0.5px` 顶光细边 | 桌面侧栏/右栏、列表面板（`26px`）、统计与快捷瓦片（`24px`）、收集卡片 |
| 清透玻璃 | `da-glass-clear` / `material="clear"` | `DaGlassPanel.clear` | Light `0.50` / Dark `0.46` + `blur(24px)` | `scenic` 首页叠压大气的首张活跃度/图表大面板（`28px`） |
| 悬浮 Chrome | `da-glass-chrome`（含圆钮快捷类 `da-glass-circle`） / `material="chrome"` | `DaGlassPanel.chrome` / `DaGlassCapsule` / `DaGlassCircleButton` | Light `0.82` / Dark `0.88` + `blur(26px)` | 移动端 `62px` 悬浮底栏、工具栏圆钮、下拉菜单、Popover、选区浮条与胶囊通知 |
| 实感阅读纸面 | `da-reading-sheet` / `material="reading"` | `DaReadingSheet` / `DaGlassPanel.reading` | Light `0.92` 暖白 / Dark `0.96` 石墨色，**无 `backdrop-filter`** | 方案 A 桌面长文编辑区（`28px`）、产物/审阅画布，以及 `Dialog`/`CommandDialog`（避免 `backdrop-filter` 改变嵌套 `fixed` 浮层视口坐标）与 Flutter WebView 上方免模糊浮层 |

- **Web `MotionRoot` 与编辑器坐标系护栏**：
  - Web 应用根壳（[providers.tsx](../../apps/web/src/app/providers.tsx)）与浏览器扩展 Popup（[app.tsx](../../apps/browser-extension/src/popup/app.tsx)）必须挂载 `<MotionRoot>`（内部封装 `<MotionConfig reducedMotion="user">`）；跨组件动效参数与媒体查询统一从 `@dontsapp/ui/kit/motion` 导入，不保留第二套本地 Hook 或旧时长变量。
  - `AppShell` `<main>`、`ReadingFrame`、`.workspace-main` 与 `.writing-canvas` **严禁**拥有非 `none` 的 CSS `transform`（`ReadingFrame` 仅对水平补偿 `left` 施加 `fluid` 弹簧动画），`Floating UI` 浮层（斜杠菜单、内链候选、选区/表格工具条、链接卡片、块菜单）永不过渡 `left` / `top`。
- **Flutter 平台视图（`WKWebView` / `AppKitView` / `AndroidViewSurface`）免模糊与弹窗隔离护栏**：
  - 严禁将 `BackdropFilter` 叠放在 `EditorView`、`AppKitView`、`AndroidViewSurface`、`HtmlRuntimePreview` 或 `buildEmbeddedWebView` 之上；严禁对包裹 WebView 的编辑宿主施加 `Opacity`、`FadeTransition`、`ScaleTransition`、`Transform` 或动态圆角裁切动画。
  - 业务层严禁直接调用 Material `showDialog`，统一使用 `showDaDialog`（[da_overlay.dart](../../apps/flutter_client/lib/ui/core/da_overlay.dart)）；**凡宿主内嵌 WebView 或平台视图的弹窗（如 `showBlogPublicationPreviewDialog`），必须显式传 `showDaDialog(..., containsPlatformView: true)`**，使 Dialog 外壳保持静态呈现（仅背景遮罩淡入）。
  - 所有可能覆盖编辑区的菜单、弹窗、命令面板、搜索框与窄屏侧滑抽屉，统一使用无模糊的 `DaGlassPanel.reading`（`tokens.readingSurface` / `readingSurfaceSolid`）；编辑区容器使用静态无模糊 `DaReadingSheet(solid: true)`。
  - macOS（`MainFlutterWindow.swift` / `EditorHost.swift`）与 Android（`styles.xml` / `EditorHost.kt`）原生启动底色与 WebView 底色分别对齐 `canvas`（`#F6F6F4` / `#141A22`）与 `readingSurfaceSolid`（`#FBFBFA` / `#20252d`）。
- **无障碍、触控与主题**：
  - 系统开启减少动效时，页面、浮层、折叠区和共享元素直接到达目标状态。保留选中、焦点、加载与错误提示。Flutter 原生编辑视图始终绕过透明度、缩放和动态裁切。
  - 尊重 `prefers-reduced-transparency`（所有玻璃与实感面退回 `--da-glass-solid` / `--da-glass-clear-solid` / `--da-reading-surface-solid` + `--da-hairline` 并关闭模糊）。
  - 尊重 `forced-colors`（大气与光盘隐藏，面板回退 `Canvas` + `1px solid CanvasText` 轮廓）与 Flutter `MediaQuery.highContrastOf`（退回平铺 `canvas` 与实色高对比边线）。
  - 日期、来源和卡片类型属于需要阅读的内容，使用 `ink-2`。禁用和装饰性图标可使用 `ink-3`。例如，收集卡片未选中时仍能读清域名，禁用操作则需降低强调程度。
  - 触屏点正文第二段后，块操作应出现在工具区，第一段即便刚好排满一行也能看清句尾。桌面鼠标仍在段落左侧唤出拖柄。Flutter 手机列表在视图栏放置加号，分栏空目录只在正文区强调新建操作。
  - 快速收集的正文、链接或附件至少一项有内容时才启用保存。仅填标题或追记时保持禁用，链接格式和长度在提交时校验。多行框保持连续圆角，Web 使用内容增高和内部滚动，Flutter 浮动标签按缩放后的字号检查。
  - 粗指针下使用 `pointer-coarse:min-h-11`（图标按钮加 `pointer-coarse:min-w-11`）保证至少 44px 触控目标。按钮和标签页使用实际布局尺寸，避免相邻控件通过伪元素扩大后互相覆盖；图标按钮通过 `label` 提供可访问名称并由调用方包裹 `Tooltip`。
  - 主题由根元素 `data-theme` 控制；画廊临时切换卸载时调用 `applyTheme()` 恢复账号/本地偏好，不启用 Tailwind Preflight。

## 交互动效

| 操作 | 用户看到的变化 |
| --- | --- |
| 在首页、知识库、收集箱、Agent、博客、设置间导航 | 外壳保持原位。`ContentArrival` 用 `140ms` 从 `92%` 不透明度静默淡入（零 `transform`），连续切换沿用当前进度。Web 同一次导航只在一层内容上播放；Flutter `DaViewTransition` 打断连按并切往新目标。 |
| 开合桌面侧栏与右栏 | 面板从对应边缘以 `fluid` 弹簧滑入/滑出（Web `InlineSidePanel` 退出完成后触发 `onExitComplete` 安全卸载；Flutter `DaPanelTransition` / `DaPanelDragHandle` 将松手速度传入 `SpringSimulation`）。Web 正文一次排到目标宽度并仅对水平补偿 `left` 做 `fluid` 弹簧，优先保持可见光标或选区末端位置，否则保持首个可见块位置；拖动分隔线时直接跟随指针。 |
| 打开卡片和大图 | 位置、可见范围与圆角经 `fluid` 弹簧同步过渡（支持中途按 Esc 从当前中间态反向缩回原位）。文字按目标宽度排版。Web 图片在适应窗口时沿原路径返回，手动缩放后原位关闭。详见[收集箱阅读](../capture-cards.md#详情阅读ai-理解与追记)。 |
| 切换导航、标签或分段控件 | 共享 `layoutId` / `DaSlidingTrack` `well` 胶囊或下划线经 `snappy` 弹簧滑向新项（同屏多实例使用 `useId()` 隔离），键盘焦点立即跟随。 |
| 展开一组内容 | `DisclosureBody` / `DaAnimatedDisclosure` 经 `fluid` 弹簧从当前高度展开或收起，折叠箭头统一 `snappy` 旋转（`DaDisclosureChevron`）；收起时立即设 `inert` 退出键盘导航。展开期间若异步内容就绪，按新高度无缝接管。 |
| 打开菜单、对话框或抽屉 | 菜单、Tooltip、Command 高亮条与普通对话框以 `snappy` 弹簧进入。普通对话框在 `140ms` 内淡出。底部 `Sheet` 的把手负责拖动与甩动关闭，内容区保留滚动。Agent 复用相同的浮层，内容无需再次入场。 |

- **滚动数字与图表擦洗**：Hero 主数字、统计瓦片与 KPI（Web `Figure` / `StatTile` / `RollingNumber` 基于 `@number-flow/react`；Flutter `DaRollingNumber` / `DaFigure(animate: true)`）在数值变化时逐位垂直滚轮过渡，位数增减时宽度平滑过渡且加载骨架期不闪 0；工作区活跃度曲线支持 `fluid` 弹簧入场描绘、`snappy` 弹簧 now marker 沿曲线滑移（伴 `2s` `da-now-glow` 呼吸），并支持指针/触摸水平擦洗各天节点同步日期详情（完整保留键盘左右方向键）。
- **列表、瀑布流与树重排**：收集箱瀑布流（`<LayoutGroup>` + 每卡唯一 `layoutId` + `layout="position"`）与 Flutter `DaReflowGrid` / `DaReflowColumn` 在筛选、置顶/归档及瀑布流/列表视图切换时连续补位；全部页面列表/网格与页面树同级插入删除使用 `fluid` 弹簧 `layout="position"` 重排（`@dnd-kit/sortable` `isDragging` 期间自动禁用 `layout` 动画让位给指针）。

正文输入、后台刷新和流式回答不重播入场。Web 恢复历史对话时整段消息直接可读，主动发送时只有新气泡轻柔到达。快捷操作不等动画结束，正在退出的内容立即设 `inert` 停止接收输入。系统中途开启减少动效时，正在进入的浮层直接到位，退出中的浮层立即结算。关闭时焦点回到入口，用户已点到其他控件时保留新焦点。面板的卸载跟随自身动画，即使遮罩先淡出也要让面板完整退场。

原生端短按时先显示按压反馈，滚动或取消手势会撤销反馈，松手确认点击后才执行操作。收起时用 `DaInactive` 同步移除点击、键盘和辅助功能入口。可用[交互反馈测试](../../apps/flutter_client/test/interaction_feedback_test.dart)检查短按、焦点、退场和减动效。

可以用[工作台转场测试](../../apps/web/tests/e2e/workbench-motion.spec.ts)核对卡片、图片和 Agent 浮层，用[长文测试](../../apps/web/tests/e2e/workspace-reading-motion.spec.ts)核对侧栏开合时的文字宽度和选区，用[客户端收集箱测试](../../apps/flutter_client/test/features/captures/capture_motion_test.dart)核对快速返回和减少动效。

在 Web 首页打开「快速收集」，关闭时弹窗和遮罩一起淡出，焦点回到入口。如果在弹窗打开期间开启再关闭系统的「减少动态效果」，当前内容保持原位。若在退出途中开启该设置，弹窗应立即关闭并归还焦点。可用[首页收集测试](../../apps/web/tests/e2e/workspace-activity.spec.ts)、[抽屉测试](../../apps/web/tests/e2e/redesign/interaction-motion.spec.ts)和[客户端切页测试](../../apps/flutter_client/test/ui/core/da_view_transition_test.dart)核对。

## 等待反馈

| 场景 | Web 和原生客户端的显示规则 |
| --- | --- |
| 首次打开文章或列表 | 按内容形状预留 `bg-da-well` 骨架；已有内容在刷新时保留，当前请求反馈放在触发位置。 |
| 保存、重试等按钮操作 | 在原按钮中心显示 16px 转环，保持按钮尺寸与读屏名称；已有提交保护、错误和重试入口照常工作。 |
| 读取执行记录、搜索或分页 | 在对应状态文字旁放 16px 转环；独立居中等待区域可用 24px。任务暂停或等待确认时切换至对应说明和操作。 |
| 可度量的上传和下载 | 有总量时按实际完成量显示进度（`4px` 圆角 `well` 轨道 + `amber` 填充）；总量未知时使用转环。 |

Web 使用 `@dontsapp/ui/kit/spinner`，Flutter 使用 `DaSpinner`：轨道为当前前景色的 20%，前景为四分之一圆弧，每秒匀速旋转一周；骨架（`da-skeleton` / `DaSkeleton`）每 1.9 秒微呼吸。启用减少动态效果后保留静态圆弧、骨架停止呼吸。

## 异步导航与读取反馈

点击列表项时，选中态和详情标题立即跟随目标；列表已有标题直接显示，正文、附件与编辑操作随数据就绪。桌面保留详情栏宽度，窄屏直接打开详情页或弹窗；Web 文档有待保存编辑时先显示目标名称，离开检查通过后再切页。

| 入口 | 等待期间的表现 |
| --- | --- |
| 收集箱 | Web 详情栏、窄屏详情与 Flutter 详情显示所选卡片标题与骨架，可继续翻卡或关闭；Flutter 详情、历史修订与博客复用 `DaDetailLoading`。 |
| 搜索和筛选 | 关键词或筛选条件改变即撤下旧结果及预览入口；同条件加载下一页时保留已读条目并在末尾显示进度。 |
| 知识库 | Web 切页时侧栏历史、引用与反向链接跟随当前页；Flutter 附件、反向链接与页面选择器先开窗再读取。 |
| 博客 | 文章列表、标签关联文章与发布预览各自显示读取状态；预览准备期间可取消，发布仍在成品预览中确认。 |
| Agent | Flutter 首读历史会话与提案详情时显示进度；Web 材料、任务文件与终端将失败显示在原区域；从卡片或文档进入对话时读取关联内容后再开放发送。 |
| 设置 | 设备列表翻页时保留已读设备，按钮显示加载态，失败可重试当前页。 |
| Web 窗口与快捷键 | 导入、导出与页面预览首次加载先打开可关闭窗口；命令面板打开即可输入，扩展工具首次载入显示骨架。 |

仅在成功返回零条记录时显示空态；读取失败在原位置提供重试；切换对象或关闭窗口后，迟到的响应不能覆盖当前内容或重新打开窗口。

## 公共组件清单

[组件选型与客户端对照](component-reuse.md)记录分段控件、标签建议和链接卡片的复用入口，以及仍需验证的替换候选。分段控件与主题卡片支持方向键循环切换，跳过禁用项。Web 还支持 Home 和 End。粗指针下每个分段独立占用触控空间。

### Web `@dontsapp/ui/kit/*`

`@dontsapp/ui/kit/*` 是 Web、桌面/移动共用 Web 视图与浏览器扩展的唯一公共组件来源；业务控制器留在各 feature，`apps/web/src/ui` 仅保留字段关联、页面选择、通知视口（`notifications.tsx` / `toast-notice.tsx`）、内联侧栏与离开确认等业务组合。图标统一从 `lucide-react` 导入。

| 导入路径 | 用途与关键 props / Native 规格 |
| --- | --- |
| `@dontsapp/ui/kit/atmosphere` *(新增)* | `AtmosphereBackdrop`：`variant='quiet' \| 'scenic' \| 'warm-scenic'`、`fixed`；铺底大气渐变与 `scenic` 柔光盘，`aria-hidden` 且 `pointer-events-none` |
| `@dontsapp/ui/kit/glass-panel` *(新增)* | `GlassPanel`：`material='glass' \| 'clear' \| 'chrome' \| 'reading'`、`radius='tile' \| 'panel' \| 'hero' \| 'full'`、`asChild`；封装四级玻璃/实感纸面与无障碍回退 |
| `@dontsapp/ui/kit/figure` *(新增)* | `Figure`：`size='hero' \| 'panel' \| 'tile'`、`value`、`unit`、`unitPosition='suffix' \| 'prefix'`、`parts`、`animate`；500 中等字重比例数字 + 40% `ink-2` 基线单位，默认启用 `RollingNumber` 滚轮过渡 |
| `@dontsapp/ui/kit/rolling-number` *(新增)* | `RollingNumber`：基于 `@number-flow/react` 的逐位垂直滚轮数字（支持 `prefix`/`suffix`、`tabular` 与系统减动效直达） |
| `@dontsapp/ui/kit/list-row` *(新增)* | `ListPanel`（`26px` 玻璃面板）、`ListRow`（`54/66px` 行、`30px` 裸图标列、`60px` 内缩 `0.5px` 发丝线、`state='default' \| 'current' \| 'inactive'`、tabular 尾随值 + `chevron`）、`SingleRowPanel`（`24px`/`72px` 高）、`StatTile`（`24px` 统计瓦片）、`Stamps`（左/中/右三栏等宽印章） |
| `@dontsapp/ui/kit/button` | `Button`：`variant=primary/secondary/glass/ghost/danger`、`size=sm/md/lg/xl`（`xl` 50px）、`asChild`、`busy`；全胶囊，Glow `primary` 配 `#111113` 字、`secondary/glass` 为 `da-glass-chrome`、`danger` 为 `danger-solid`/`on-danger`。`IconButton`：`label`、`icon`、`size=sm/md/lg`（`lg` 桌面 40px / 移动 44px 玻璃圆钮） |
| `@dontsapp/ui/kit/input` | `Input`：`variant='default' \| 'inline'`、原生属性、`aria-invalid`；默认全胶囊半透玻璃底配琥珀光标与聚焦环，`inline` 用于无框表单行 |
| `@dontsapp/ui/kit/textarea` | `Textarea`：`rounded-da-tile`（`24px`）多行玻璃输入、琥珀光标、`aria-invalid` |
| `@dontsapp/ui/kit/combobox` | `Combobox`：`value`、`onValueChange`、`children`、`searchPlaceholder`；胶囊搜索输入 + `26px` `da-glass-chrome` 弹层 + `8px` 条目与琥珀勾选 |
| `@dontsapp/ui/kit/checkbox` | `Checkbox`：`checked`、`mixed`、`onCheckedChange`、`disabled`；选中态使用 Ink（`bg-da-primary text-da-on-primary`）保护每屏琥珀配额 |
| `@dontsapp/ui/kit/switch` | `Switch`：`checked`、`onCheckedChange`、`disabled`；胶囊轨道，选中为 `bg-da-amber` + 白色圆滑块 |
| `@dontsapp/ui/kit/badge` | `Badge`：`tone=neutral/primary/accent/warning/danger/success`；全胶囊（列表普通状态优先纯文字不用胶囊） |
| `@dontsapp/ui/kit/kbd` | `Kbd`：`8px` `bg-da-well` 等宽快捷键胶囊 |
| `@dontsapp/ui/kit/segmented` | `Segmented<T>`：`value`、`onValueChange`、`options`、`aria-label`、`size`、`fullWidth`；无框 `bg-da-well` 全胶囊轨道 + `useId()` 隔离的 `layoutId` `snappy` 滑移 `segment-thumb` 滑块 |
| `@dontsapp/ui/kit/select` | `Select`、`SelectTrigger/Value/Content/Item/Group/Label/Separator`；胶囊触发器、`26px` `da-glass-chrome` 弹层、`8px` 条目、琥珀勾选与 IME 保护 |
| `@dontsapp/ui/kit/dropdown-menu` | `DropdownMenu` 与子组件：`26px` `da-glass-chrome` 菜单、`8px` 条目、`shortcut`、`tone=danger` |
| `@dontsapp/ui/kit/context-menu` | `ContextMenu` 与子组件：右键 `26px` `da-glass-chrome` 菜单、`shortcut`、`tone=danger` |
| `@dontsapp/ui/kit/popover` | `Popover`、`PopoverTrigger/Content`：`26px` `da-glass-chrome` 浮层，`align`、`sideOffset` |
| `@dontsapp/ui/kit/tooltip` | `TooltipProvider`、`Tooltip`：`content`、`shortcut`、`side`；`rounded-full` `bg-da-float-bg` 高对比浮条 |
| `@dontsapp/ui/kit/dialog` | `Dialog` 与子组件：`DialogContent size=sm/md/lg/xl`、`showCloseButton`、可选的 `sharedOrigin`。用 `measureDialogOrigin` 读取可见来源。`28px` `da-reading-sheet`（零 `backdrop-filter` 保嵌套定位）、玻璃圆关闭钮、轻模糊遮罩 |
| `@dontsapp/ui/kit/sheet` | `Sheet` 与子组件：`SheetContent side=left/right/bottom`；`da-glass-chrome` 暴露侧 `28px` 圆角，底部模式含 `36×5px` `ink-3` 拖拽条 |
| `@dontsapp/ui/kit/toast-stack` | `ToastStack`：受控胶囊磨砂通知（`da-glass-chrome rounded-full`），配合 `apps/web/src/ui/notifications.tsx` 与 `ToastNotice` 共享通知视口 |
| `@dontsapp/ui/kit/tabs` | `Tabs`、`TabsList/Trigger/Content`：`variant=pill/underline`；`pill` 为 `well` 胶囊滑轨，`underline` 为琥珀指示条，均以 `useId()` 隔离 `layoutId` + `snappy` 弹簧滑移 |
| `@dontsapp/ui/kit/command` | `CommandDialog` 与 `Command*` 原语：`28px` `da-reading-sheet` 弹窗、无框搜索栏、选中项 `layoutId="command-active-row"` `bg-da-well` 滑移高亮 + 琥珀图标 |
| `@dontsapp/ui/kit/disclosure-body` | `DisclosureBody`：`open`、`id`、`children`；基于 `motion` + `ResizeObserver` 以 `fluid` 弹簧从当前高度展开或收起，关闭态立即设 `inert` |
| `@dontsapp/ui/kit/spinner` | `Spinner`：`16px` / `24px` 匀速四分之一圆弧转环，独立等待状态传 `label` |
| `@dontsapp/ui/kit/skeleton` | `Skeleton`：`bg-da-well` 静默呼吸占位骨架 |
| `@dontsapp/ui/kit/cn` | `cn()`：合并条件类并通配解决全部 `da-*` 颜色、圆角与阴影类冲突 |
| `@dontsapp/ui/kit/motion` | `DA_SPRINGS`、`DA_DURATIONS`、`MotionRoot`、`ContentArrival`、`useReaderTurn`、`useMediaQuery`、`usePrefersReducedMotion`、`preferredScrollBehavior`：Web 动效与媒体查询唯一事实源 |

### Flutter `apps/flutter_client/lib/ui/core/ui_core.dart`

| 模块 / 导出 | 用途与 Native 规格 |
| --- | --- |
| `DaTokens`（`da_tokens.dart`） | Light / Dark 全量 Native Token、圆角/阴影/模糊与 `uiTextStyle` / `tabularTextStyle` / `serifTextStyle` / `monoTextStyle` |
| `DaAtmosphereBackdrop` / `DaAtmosphereScaffold`（`da_atmosphere.dart`） | `DaAtmosphereVariant`（`quiet` / `scenic` / `warmScenic`）`CustomPainter` 大气背景，自动响应 `highContrast` 退回纯色 `canvas` |
| `DaGlassPanel` / `DaGlassCapsule` / `DaReadingSheet` / `DaGlassCircleButton`（`da_glass.dart`） | `DaGlassMaterial`（`glass` / `clear` / `chrome` / `reading`）；`0.5px` 顶光细边渐变、单柔影与 `enableBlur` 开关；`DaReadingSheet` 静态无模糊承载 `EditorView`；`DaGlassCircleButton` 支持 `40/44/62px` 与 `glow: true` 主圆键 |
| `DaFigure` / `DaFigurePart`（`da_figure.dart`） | `DaFigureSize`（`hero` / `panel` / `tile`）`w500` 比例主数字与 `ink2` 基线单位 |
| `DaListPanel` / `DaListRow` / `DaSingleRowPanel` / `DaStatTile` / `DaStamps`（`da_list_panel.dart`） | `26px` 玻璃列表与 `0.5px` 60pt 内缩发丝线、`54/66px` 行与 `DaListRowState`（`normal`/`current`/`inactive`）、`24px` 快捷面板与统计瓦片、三栏等宽印章 |
| `DaSegmentedControl`、`DaSlidingTrack`（水平/垂直弹簧轨道）、`DaDisclosureChevron`、`DaPanelTransition` / `DaPanelDragHandle`、`SettingsGroup` / `SettingsRow`、`DaStatusPill` / `DaDiffStatPill`、`showDaDialog(containsPlatformView: ...)` / `showDaBottomSheet` / `showDaToast` / `DaBanner`、`DaSpinner` / `DaSkeleton` / `DaDetailLoading`、`DaMotion`（`da_motion.dart`）、`DaSpringCurve` / `DaSpringController`（`da_spring.dart`）、`DaPressFeedback`（`da_press_feedback.dart`）、`DaRollingNumber`（`da_rolling_number.dart`）、`DaReflowGrid` / `DaReflowColumn`（`da_reflow.dart`）、`DaEmptyState`、`DaKbd` | 完整对齐 Web Native 弹簧物理、按压回弹、滚动数字、可见窗口重排、WebView 安全免模糊弹窗/通知与动效无障碍护栏 |

## 分区界面规则

### 外壳与移动端悬浮底栏

- **桌面端外壳（Web 与 macOS）**：根壳挂载 `AtmosphereBackdrop` / `DaAtmosphereBackdrop`（首页与登录页 `scenic`，其余 `quiet`），主内容列与顶栏保持透明。左侧常驻侧栏与右侧按需展开的详情/Agent/收集阅读/产物栏均作为 `26px` 悬浮磨砂玻璃面板与视口边缘和主列拉开空气间距，品牌区使用裸琥珀图标与系统字（去衬线与底色块），导航选中态采用 `well` 胶囊配琥珀图标；顶栏透明无底线，操作为 `36–40px` 悬浮玻璃圆钮，文档滚动后标题以小型 `da-glass-chrome` 胶囊呈现。
- **窄屏 Web** 使用[底部导航](../../apps/web/src/features/shell/mobile-nav.tsx)切换首页、收集箱与 Agent。搜索单独放在右侧圆钮中。为操作区和安全区留出底部空间，在专注模式下隐藏底栏。
- **Android** 默认进入 Agent。手机和竖向折叠屏使用顶部切换栏，宽屏设备使用左侧导航轨。断点与源码见 [Android 布局](../android.md#手机与折叠屏适配)。

### 工作区首页与活跃度

- 直接排版于 `scenic` 大气画布之上（不外包玻璃大框）：顶部为透明悬浮工具栏（移动端左侧 `44px` 玻璃上下文胶囊 + 右侧玻璃圆钮），下方依次为眉标、加载期防零闪烁的 `Figure size="hero"` 主数字与灰阶单位、`20px/600` 结论句与 `15px` 注释。
- 活跃度模块承载于首张 `28px` **`da-glass-clear` / `DaGlassPanel.clear`** 面板，展示单色琥珀平滑曲线、空心端点、带发光白环呼吸光晕的 now marker（`da-now-glow`）、`7天 / 30天 / 全部` 胶囊分段切换、可点击每日详情弹窗与底部三栏等宽 `Stamps`。
- 下方为 4 格等宽 `24px` 玻璃快捷操作瓦片（仅“新建页面”分配 1 处琥珀图标）与 `26px` `ListPanel` 最近文档/收集列表（`0.5px` `60px` 内缩发丝线）。

### 编辑页、内嵌编辑器与富文本块

- **方案 A 静谧阅读纸面**：打开文章即可编辑；只读用于历史、回收站、恢复对比与受限会话。桌面写作区外包 `28px` `da-reading-sheet`（Flutter 为静态无模糊 `DaReadingSheet(solid: true)`），保留 `680px / 900px` 宽窄偏好与账号可选衬线正文。`apps/editor-host/public/editor.css` 将 WebView 底色固定为 `--da-reading-surface-solid`（`#fbfbfa` / `#20252d`），与 Flutter 外框无缝衔接，且默认标题使用系统字、仅 `:root[data-font="serif"]` 切换衬线。
- **悬浮玻璃编辑 Chrome**：选区工具条、表格工具条为全胶囊 `da-glass-chrome` 浮条，链接卡片、斜杠命令菜单、内链候选、块菜单与查找替换条为 `24–26px` 磨砂玻璃面板；激活项采用 `well` 胶囊 + 琥珀图标，组合输入期间隐藏且 Escape 归还正文焦点。移动段落或媒体时以琥珀短描边提示，查找命中加深目标并保持可见留白。
- **正文块与富媒体**：块外框、Callout、表格、折叠块、分栏、HTML 卡片、Draw.io、图表与明暗自适应代码块统一采用 `24px`（`--da-radius-tile`）圆角与 `0.5px` `--da-hairline` 分隔（零 12–16px 卡片），选中轮廓与拖拽落点使用 `2px` `--da-amber`，图片缩放手柄为 `10px` 琥珀圆点配 `2px` 白描边；任务列表复选框保持高对比 Ink 多选态。Mermaid 在 Web `mermaid-preview.tsx` 与 `apps/editor-host/src/mermaid-entry.ts` 中通过 `createMermaidRenderer(...)` 注入 Native 明暗变量（不修改共享 `packages/editor/`），且 `editor-host` 监听 `data-theme` 实时重绘。图片查看器、HTML 编辑器、历史宽审阅与冲突恢复采用 `28px` `da-reading-sheet` Dialog；差异以 `danger-tint`（删除线）与 `success-tint` 配合明确“新增 / 移除 / 修改 / 移动”语义标签呈现。

| 操作 | 入口 |
| --- | --- |
| 撤销、重做 | ⌘/Ctrl+Z、⌘/Ctrl+Shift+Z；手机顶栏“更多” |
| 正文、标题、引用、列表、代码块 | 选区工具条“段落类型” |
| 加粗、斜体、链接、引用 | 选区工具条主按钮 |
| 下划线、删除线、行内代码、高亮、颜色、对齐、清除格式 | “更多格式” |
| 表格、图片、附件、HTML、Draw.io、Mermaid、分栏、折叠、提示块、分隔线 | 行首 `/` 插入菜单 |
| 表格增删、合并与单元格样式 | 表格工具条 |
| 复制、转换或删除整块 | Web 窄屏或触屏点段落，再点页面顶栏的「块操作」。桌面悬停显示拖柄。按 Esc 从菜单回到按钮 |
| 页面目录、引用与历史 | 窄屏打开顶栏「更多」中的「页面详情」。退出时释放遮罩和焦点限制 |
| 取消折叠并保留正文 | 折叠块的块操作菜单 |
| 查找与替换 | 编辑器内 ⌘/Ctrl+F 或顶栏“更多”。原生端选中正文后立即打开查找，查找框应填入所选文字。只放置光标时查找框为空 |
| 在光标处插入 Agent 回答 | 原生端刚移动光标就插入时，使用当前正文中的新位置。替换选区仍需校验原文 |
| 发布、导出、移动、复制链接、历史 | 顶栏“更多” |

### 收集箱

- 工作台采用 `quiet` 大气底、无衬线粗体大标题（移动 `34px` / 桌面 `28px`）、悬浮胶囊搜索框与全宽 `32px` 胶囊分段筛选（`全部 / 星标 / 已归档`）；侧栏保留整理状态、种类、来源与 `#标签` 筛选。
- 快速收集区为 `26px` 悬浮玻璃面板（支持粘贴截图、拖拽图片与非破坏性 `#标签` 提取），唯一提交按钮使用 Glow 胶囊（含 `#111113` 快捷键提示）。桌面瀑布流卡片、时间分组列表与移动端列表统一使用 `26px` 磨砂玻璃面板与 `0.5px` `60px` 内缩发丝线，以裸 `ink-2` 种类图标取代彩色字母块；桌面卡片在悬停或键盘聚焦时显示分拣操作。文字卡片为操作留出独立位置，触屏列表把时间放在摘要下方，不能让操作覆盖日期或首行正文。只有封面可叠加操作。
- 阅读详情在桌面并排为 `26px` 悬浮玻璃右栏（中窄屏 `28px` Sheet，手机整页），与 Agent 共用右栏，翻卡时仅阅读内容短暂过渡；正文保持高可读实感表面，底部阅读态突出 Glow 胶囊“用 Agent 整理”，编辑态提供取消与保存；批量多选后弹出底部居中胶囊玻璃批量条；危险删除按钮使用 `danger-solid` / `on-danger`。

### Agent 与 DesignMe Soft

- [Web 组件](../../apps/web/src/features/personal-agent/designme/theme.css)与 [Flutter 组件](../../apps/flutter_client/lib/features/agent/agent_soft_theme.dart)沿用工作区主题。左侧历史、顶部栏、右侧概览和文章内侧栏延续原来页面的背景与面板。发送、选中和焦点使用品牌琥珀色。警告、失败与成功同时用文字或图标说明。
- 系统字体用于界面与对话，等宽字体用于时间、用量与代码。输入栏保留大圆角和玻璃表面。DesignMe Soft 的层次主要体现在紧凑工具行、分组进度、折叠内容和行内操作。减少透明度、深色模式、减少动效均跟随工作区。
- 输入区集中展示附件、模型、审批模式和上下文用量。任务运行时可以停止，也可以排队新消息。Web 停止键用中性底色，排队键保留主色。原生按钮按当前动作提供辅助功能名称。首轮暂停或取消后，页头与侧栏共用同一会话的临时标题。回答正文直接排在对话流里，执行步骤和引用可按需展开。已完成的步骤减少动态提示，系统开启减少动效时保持静止。
- 宽屏可以并排看概览、产物或审批内容，窄屏使用抽屉或独立面板。工具详情、子任务、来源、文件和提案保留各自的标识。对照示例见[Agent 工作区](../agent-frontend.md)。

### 设置、站内博客管理与登录

- 模型服务商的端点单独换行，窄容器内把操作移到地址下方。执行限制按整组可用宽度切换单列和双列，四个输入框保持对齐。

- **设置页**：透明根壳位于 `quiet` 大气之上，桌面保留 `190px` 宽悬浮 `26px` 玻璃分类导航（≤840px 切换为胶囊 Select），右侧最大宽 `640px` 独立滚动；`SettingsGroup` 采用 `26px` 玻璃面板配上方 `15px/600` `ink-2` 分组标，`SettingsRow` 为 `54px` 最小高与 `0.5px` 内缩发丝线。主题缩略图反映 Native 明暗外观；`font-da-serif` 仅保留在“文章字体”的实时阅读字样示例内。
- **站内博客管理（`/publishing`）**：透明顶栏、琥珀 `underline` Tabs、`26px` 玻璃表单与文章/标签分组列表、`28px` `da-reading-sheet`（Flutter 为免模糊 `readingSurfaceSolid`）预览框、`da-glass-chrome` 吸底操作条与 Glow 发布主按钮；预览确认与未保存状态（琥珀文字）契约不变。
- **登录与设备授权**：`scenic` 大气底配居中 `28px` 悬浮玻璃卡片与全宽 Glow 登录胶囊，提交态禁用输入并保持组合输入保护。

### 浏览器扩展与工具插件

- **浏览器扩展（[popup.css](../../apps/browser-extension/src/popup/popup.css)）**：`quiet` 大气底（宽 `min(380px, 100vw)`）、透明悬浮顶栏配裸琥珀图标与系统字标题、右上 `34px` 悬浮玻璃圆钮、`24px` 玻璃快照/表单/标签/最近列表面板、`48px` 全宽 Glow 主行动胶囊（`#111113` 文字与快捷键徽标），完整支持 `prefers-reduced-transparency`、`prefers-reduced-motion` 与 `forced-colors`。
- **工具插件（Web `tool-plugin` / Flutter `tool_workspace.dart`）**：铺设 `quiet` 大气背景，采用玻璃胶囊导航/搜索、Glow 主操作与 `28px` 实感阅读纸面承载紧凑编辑。

### 样式维护与迁移边界

- `apps/web/src/features/editor/editor-content.css` 首行必须声明 `@layer theme, base, components, utilities;` 的完整层顺序，避免孤立编辑器 fixture 加载时基础表单规则覆盖控件状态；测试 fixture 显式引入 `base.css` 与所需正文入口。
- `packages/ui/src/kit/cn.ts` 通过通配规则合并所有 `da-*` 颜色、圆角与阴影类，避免新旧 token 别名并存时类名残留。
- 新增样式统一读取 `--da-*` 与 `@dontsapp/ui/kit/*`（Flutter 读取 `DaTokens` 与 `lib/ui/core/ui_core.dart`），不写裸色值或旧版暖纸/赤陶十六进制；历史文档仅作背景，不作为当前视觉或组件实现依据。
