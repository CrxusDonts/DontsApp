# Web 交互组件选型与客户端对照

[设计系统](design-system.md) / [测试与环境](../testing-and-environments.md)

检查范围包括 `apps/web/src`、`packages/ui`、共享编辑器和原生客户端中的对应入口。按用户操作查找键盘处理、焦点管理、定位、手势、拖放、表单和列表逻辑。下表记录两端已接入的能力和回归入口。独立公开博客和浏览器扩展有各自的入口。

## Soft 控件的来源

Web 在[共享样式](../../packages/ui/src/kit/designme-soft.css)中适配 DesignMe 的 MIT 源码，将独立示例的固定颜色、字体和阴影接到[工作区主题](../../packages/ui/src/kit/theme.css)。现有库继续处理键盘、焦点、弹层定位和拖动。Flutter 复用 Material、Shadcn 与 [ui/core](../../apps/flutter_client/lib/ui/core/ui_core.dart)，按相同的操作和视觉状态实现，不在原生壳内加载 React。运行时无需请求上游。

| DesignMe 注册项 | Web 入口 | Flutter 对应实现 |
| --- | --- | --- |
| [Composer](https://designme.dev/r/shadcn/composer.json) | `da-soft-composer` 统一随手记和对话输入区，输入法、草稿、附件由各业务控制器管理 | `DaTokens.composerDecoration`，外框统一绘制焦点 |
| [Search Input](https://designme.dev/r/shadcn/search-input.json) | [SearchInput](../../packages/ui/src/kit/search-input.tsx) 统一列表筛选和清空操作。侧栏 `da-soft-search` 打开命令面板，`cmdk` 接管候选导航 | [DaSearchField](../../apps/flutter_client/lib/ui/core/da_search_field.dart) 共用焦点、清空和输入法组字状态。命令面板保留独立的候选导航与快捷键提示 |
| [Segmented Control](https://designme.dev/r/shadcn/segmented-control.json) | [Segmented](../../packages/ui/src/kit/segmented.tsx) 和 [Tabs](../../packages/ui/src/kit/tabs.tsx) 共用轨道与滑块，保留 Radix 各自的角色语义 | [DaSegmentedControl](../../apps/flutter_client/lib/ui/core/da_segmented_control.dart) 与 `DaSlidingTrack` |
| [Toast](https://designme.dev/r/shadcn/toast.json) | `da-soft-toast` 与现有通知队列，保留撤销操作和超时策略 | [原生提示](../../apps/flutter_client/lib/ui/core/da_toast.dart) |

[Agent 组件说明](../../apps/web/src/features/personal-agent/designme/UPSTREAM.md)记录对话特有的来源与适配。[Web 许可](../../apps/web/public/licenses/DesignMe-MIT.txt)和[Flutter 许可](../../apps/flutter_client/licenses/DesignMe-MIT.txt)随应用分发。

## 两端共用的行为

| 操作 | Web | 客户端与验收要点 |
| --- | --- | --- |
| 切换视图、主题与阅读偏好 | [单选组](../../packages/ui/src/kit/radio-group.tsx) 用 [Radix Toggle Group](https://www.radix-ui.com/primitives/docs/components/toggle-group) 移动焦点。[分段控件](../../packages/ui/src/kit/segmented.tsx)和主题卡片复用同一规则 | [Flutter 单选项](../../apps/flutter_client/lib/ui/core/da_radio_choice.dart) 用 [RadioGroup](https://api.flutter.dev/flutter/widgets/RadioGroup-class.html) 和 RawRadio。方向键跳过禁用项并循环，Tab 离开整组，再点已选项保持选择。收集卡内切换阅读视图不应跳卡 |
| 编辑多行内容和长表单 | 使用字段外的名称与关联输入框，聚焦后保留名称 | [表单字段](../../apps/flutter_client/lib/ui/core/da_labeled_field.dart)与[可滚动对话框正文](../../apps/flutter_client/lib/ui/core/da_scroll_edges.dart)保留名称、标题和操作栏。用键盘移动到附件后仍可确认所在表单 |
| 区分前缀相同的文件 | [FileName](../../packages/ui/src/kit/file-name.tsx)用于附件、来源、预览标签和文件树。文件树保留扩展名，用完整路径区分同名文件 | [DaFileName](../../apps/flutter_client/lib/ui/core/da_file_name.dart)根据可用宽度和系统字号决定省略位置，读屏保留完整名称，见[附件测试](../../apps/flutter_client/test/ui/core/da_file_name_test.dart) |
| 切换一批输出文件 | [ScrollableTabsList](../../packages/ui/src/kit/tabs.tsx)沿用 Radix 手动激活模式，方向键先移动焦点，Enter 或空格选中 | [横向栏](../../apps/flutter_client/lib/ui/core/da_horizontal_strip.dart)跟踪实际可用宽度，窗口变化后仍能看到当前项。用 Tab 切换焦点，回车打开 |
| 点选区工具条的留白，再编辑链接 | [选区弹窗](../../apps/web/src/features/editor/toolbars/selection-popover-trigger.tsx)沿用 Radix，输入时保留原文高亮 | [两端共享的选区定位](../../packages/editor/src/browser/selection-target.ts)保护选中的文字。表格和段落菜单按[完整行高](../../packages/editor/src/browser/fit-menu-rows.ts)收起超出屏幕的操作，向下滚动可以继续浏览 |
| 在文末打开编辑菜单 | [文字工具栏](../../apps/web/src/features/editor/toolbars/selection-toolbar.tsx)使用 Tiptap BubbleMenu，按工作区可用宽度折叠 | [正文和表格工具栏](../../apps/editor-host/src/toolbar-controls.ts)沿用 BubbleMenu，子菜单和[块操作](../../apps/editor-host/src/block-toolbar.ts)复用链接预览的 [Floating UI 定位](../../packages/editor/src/browser/anchored-panel.ts)。底部空间不足时向上展开，收窄窗口后仍能点到最后一项，见[选区测试](../../apps/editor-host/tests/selection-toolbar.spec.ts) |
| 输入标签 | 文档和收集详情复用[标签输入](../../apps/web/src/ui/tag-suggestion-input.tsx)。[Floating UI 虚拟焦点](https://floating-ui.com/docs/uselistnavigation)让候选滚动时输入焦点仍在文本框，筛选、去重和保存由各自业务处理 | [收集详情](../../apps/flutter_client/lib/features/captures/capture_detail_annotations.dart)保留可点选的标签和系统输入法。用方向键选中再回车，或直接点候选。Esc 只收起候选。输入例子见[收集卡片](../capture-cards.md) |
| 点击正文链接，预览引用页面 | [链接卡片](../../apps/web/src/features/editor/toolbars/link-hover-card.tsx)和[页面预览](../../apps/web/src/features/editor/page-preview.tsx)根据实际内容尺寸定位 | [内嵌链接卡片](../../apps/editor-host/src/link-card.ts)和[页面预览](../../apps/editor-host/src/internal-reference-preview.ts)共用[定位规则](../../packages/editor/src/browser/anchored-panel.ts)。视口变窄或校验出错后重新计算位置，空间不足时卡片内部可滚动。滚动外部正文会收起预览，编辑地址期间保留输入 |
| 编辑一段含加粗文字的链接 | 两端用 Tiptap 的 [getMarkRange 封装](../../packages/editor/src/browser/link-range.ts)查找连续且属性相同的链接 | 修改整个链接，保留加粗格式与相邻的另一条链接。地址无效时停在编辑框，Esc 返回正文 |

验证入口包括 [Web 控件夹具](../../apps/web/tests/e2e/component-system-fixture.spec.ts)、[触屏链接夹具](../../apps/web/tests/e2e/rich-media-fixture.spec.ts)、[内嵌链接测试](../../apps/editor-host/tests/link-card.spec.ts)、[Flutter 分段控件测试](../../apps/flutter_client/test/ui/core/da_motion_test.dart)和[收集测试](../../apps/flutter_client/test/features/captures/captures_screen_test.dart)。

## 桌面布局、候选列表和手势

| 操作 | Web 实现 | 客户端与验收要点 |
| --- | --- | --- |
| 调整详情和 Agent 预览宽度 | [工作区右栏](../../apps/web/src/features/shell/app-shell.tsx)和 [Agent 预览](../../apps/web/src/features/personal-agent/workspace/use-workspace-pane-resize.tsx)共用[分隔条](../../apps/web/src/ui/use-right-panel-resize.tsx)。[@use-gesture/react](https://use-gesture.netlify.app/docs/options/) 识别拖动，沿用现有布局与开合动画，保持正文选区和阅读位置 | [Flutter 工作区](../../apps/flutter_client/lib/features/agent/agent_workspace_pane.dart)用 GestureDetector。拖动中按 Esc 回退，松手保存本机偏好，双击重置。方向键每次 16 像素，Home 最宽，End 最窄。窄屏使用抽屉 |
| 搜索页面、输入 `@` 或 `/` | [页面选择器](../../packages/ui/src/kit/combobox.tsx)和 [Agent 快捷候选](../../apps/web/src/features/personal-agent/composer/composer-quick-menu.tsx)用 [Floating UI 列表导航](../../packages/ui/src/kit/virtual-options.tsx)。焦点留在输入框，定位由原有容器负责 | [导入位置](../../apps/flutter_client/lib/features/documents/document_transfers.dart)可搜索完整路径，根目录仍用空 ID。两端 [Agent 候选](../../apps/flutter_client/lib/features/agent/agent_quick_menu.dart)跳过不可用项。输入法组词时不确认，候选还在加载时回车不发送草稿 |
| 查看图片 | [图片查看器](../../apps/web/src/features/media/image-viewer.tsx)用 use-gesture 识别捏合和鼠标拖移。单指仍可自然滚动，滚轮和触控板保留缩放与平移的区分 | [收集图片](../../apps/flutter_client/lib/features/captures/capture_images.dart)与 [Agent 位图](../../apps/flutter_client/lib/features/agent/agent_workspace_image.dart)复用 InteractiveViewer 和[双击缩放](../../apps/flutter_client/lib/ui/core/da_image_gestures.dart)。双击后点击处的内容保持在原位置，再双击回到适应窗口。图片授权、原生 SVG 与下载流程保持独立 |
| 拖入一批文件 | [快速收集](../../apps/web/src/features/captures/composing/quick-capture-bar.tsx)与 [Agent 附件](../../apps/web/src/features/personal-agent/composer/use-composer-attachments.ts)共用 [React Dropzone 接收逻辑](../../apps/web/src/ui/use-attachment-drop.ts)。保留原有上传队列、粘贴与内部文档拖放，禁止递归展开目录 | 桌面沿用 desktop_drop，选择文件沿用 file_selector。[逐个读取](../../apps/flutter_client/lib/platform/local_attachment.dart)时按文件申请和释放 macOS 访问权限。空文件、超限或不可读条目按文件名提示，其余有效附件可继续使用。Web 快速收集只收图片，原生收集保留普通文件 |
| 选择订阅摘录 | [摘录弹窗](../../apps/web/src/features/subscriptions/subscription-excerpt-dialog.tsx)使用分段控件切换方式，Radix Toolbar 管理段落焦点，保留多选列表语义 | [原生摘录](../../apps/flutter_client/lib/features/subscriptions/subscription_excerpt_dialog.dart)使用相同的模式和起止标记。上下键移动焦点，回车或空格确认，允许从后向前选。见[反向摘录示例](../subscriptions.md#从星标到收集) |

桌面面板已由 ReadingFrame 和 InlineSidePanel 负责占位、折叠和动效。引入 react-resizable-panels 还需要迁移布局容器及宽度持久化。这里将拖动交给图片查看器已使用的手势库，两处宽度偏好仍按原键独立保存。

回归入口包括 [Web 交互测试](../../apps/web/tests/e2e/interaction-parity.spec.ts)、[正文选区与位置](../../apps/web/tests/e2e/workspace-reading-motion.spec.ts)、[Flutter 图片与摘录](../../apps/flutter_client/test/ui/core/interaction_parity_test.dart)和 [Agent 桌面工作区](../../apps/flutter_client/test/features/agent/agent_quick_menu_widget_test.dart)。

## 适合保留的实现

- [全局命令](../../apps/web/src/features/shell/command-palette.tsx)、[数字过渡](../../packages/ui/src/kit/rolling-number.tsx)、[页面树](../../apps/web/src/features/workspace/tree/sortable-page-tree.tsx)已经使用 cmdk、NumberFlow、dnd kit 与 Headless Tree。正文块的拖移还涉及 Tiptap 选区、块标识与撤销。
- [通知](../../apps/web/src/ui/notifications.tsx)需按主题替换、失败重试并与撤销回执分离。保留 ToastStack，避免引入第二个 Sonner 通知队列。[离开确认](../../apps/web/src/ui/confirm-action.ts)已用浏览器原生模态框。
- [CSV 预览](../../apps/web/src/features/personal-agent/workspace/previewers/csv-table-preview.tsx)最多展示 200 行、50 列。TanStack Table 适合以后引入交互排序、筛选或分组时使用。Markdown 表格与正文编辑仍遵循内容格式。
- [计划任务](../../apps/web/src/features/personal-agent/schedules/schedule-receipt.tsx)使用本地日期时间输入。只有日期范围、多选日历等需求才需要 DayPicker。当前登录流程没有分格验证码输入场景。
- [订阅阅读位置](../../apps/web/src/features/subscriptions/subscription-reader-position.ts)和 [Agent 对话滚动](../../apps/web/src/features/personal-agent/conversation/use-conversation-viewport.ts)分别依赖阅读锚点、历史加载和流式输出。引入列表虚拟化之前先测量长列表开销，并验证恢复位置与文本选择。
