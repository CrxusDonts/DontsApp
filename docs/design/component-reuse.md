# Web 交互组件选型与客户端对照

[设计系统](design-system.md) / [测试与环境](../testing-and-environments.md)

检查范围包括 `apps/web/src`、`packages/ui`、共享编辑器和原生客户端中的对应入口。按用户操作查找键盘处理、焦点管理、定位、手势、拖放、表单和列表逻辑。下表记录两端已接入的能力和回归入口。独立公开博客和浏览器扩展有各自的入口。

## 两端共用的行为

| 操作 | Web | 客户端与验收要点 |
| --- | --- | --- |
| 切换视图、主题与阅读偏好 | [单选组](../../packages/ui/src/kit/radio-group.tsx) 用 [Radix Toggle Group](https://www.radix-ui.com/primitives/docs/components/toggle-group) 移动焦点。[分段控件](../../packages/ui/src/kit/segmented.tsx)和主题卡片复用同一规则 | [Flutter 单选项](../../apps/flutter_client/lib/ui/core/da_radio_choice.dart) 用 [RadioGroup](https://api.flutter.dev/flutter/widgets/RadioGroup-class.html) 和 RawRadio。方向键跳过禁用项并循环，Tab 离开整组，再点已选项保持选择。收集卡内切换阅读视图不应跳卡 |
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
