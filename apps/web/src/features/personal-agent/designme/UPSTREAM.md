# Agent 的 DesignMe Soft 组件

[DesignMe 组件库](https://designme.dev/library)提供可复制的 React 源码。[公共组件层](../../../../../../packages/ui/src/kit/designme-soft.css)适配 Composer、Search Input、Segmented Control 与 Toast。本目录沿用工作区主题，把组件接到 DontsApp 的真实任务上。上游参考为 2026-12-13 读取的 [Composer 注册项](https://designme.dev/r/shadcn/composer.json)及同一注册表的下列组件。按组件名替换 URL 末尾的 `composer` 即可核对相应的 CSS 和 TSX。运行时无需访问 DesignMe。

| 上游交互 | 本地入口与行为 |
| --- | --- |
| Composer、Attachment Tray、Model Picker、Context Meter | [输入区](../composer/agent-composer.tsx)持有草稿和输入法状态。运行中仍可排队，选择模型和压缩上下文均等待实际回执。 |
| Live Answer、Answer Action Bar、Citation Hover Card、Source Stack | [消息](../messages/)按任务合并流式内容。引用保留原序号与材料标识，工作区链接和证据分别处理。 |
| Thinking、Reasoning Trail、Agent Run Timeline、Parallel Agents、Trace View | [执行轨迹](trace-view.tsx)显示服务端记录的步骤与时长。可公开的模型摘要与工具输入输出分开，子任务用独立的状态和操作。 |
| Decision Prompt、Permission Gate、Inline Text Diff | [提案](../proposals/)区分答题、授权和写入。文字差异可以切换视图，决定始终绑定整份提案及其版本。 |
| File Explorer、Terminal Stream | [工作区](../workspace/)以完整路径选择文件，终端展示任务留下的命令和结果。预览继续使用原有的附件鉴权与沙箱。 |
| Team Memory、Tool Connections、Recurring Jobs | [设置](../settings/)只管理当前账号的记忆和授权范围。[计划目录](../schedules/)使用服务端的版本号暂停、恢复。 |

[主题](theme.css)只在 `.designme-agent` 和相应浮层里引用工作区颜色和字体。对话沿用系统字体，面板和输入区随工作区切换明暗。输入框、命令列表、分段选择、对话框及焦点管理复用 [共享组件](../../../../../../packages/ui/src/kit/)。Flutter 在 [AgentSoftTheme](../../../../../flutter_client/lib/features/agent/agent_soft_theme.dart) 下用原生控件实现相同的阅读顺序与操作。更新时一并核对浅色、深色、减少动效、键盘移动、输入法组合输入与窄屏布局。

## 随包许可

- [DesignMe MIT](../../../../public/licenses/DesignMe-MIT.txt)与[保留的第三方授权声明](../../../../public/licenses/third-party-notices.txt)随应用分发。构建时 Vite 另行生成依赖清单。
- 等宽拉丁字形取自 Fontsource Variable 的 [JetBrains Mono 5.3.1](../../../../public/licenses/jetbrains-mono-OFL.txt)。Web 使用本地 WOFF2，Flutter 打包相应的 TrueType 字体。中文使用系统回退字体。
