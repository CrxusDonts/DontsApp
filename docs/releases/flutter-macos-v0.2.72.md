## 本次更新

- 全面重构并统一 Native 物理弹簧动效内核（`DaSpringCurve` / `DaSpringController`、`DaPressFeedback`、`DaRollingNumber`、`DaReflow`），覆盖导航滑块、列表/瀑布流/文档树补位、活动曲线描绘与擦洗及 Agent 折叠交互。
- 清理冗余动画时长与裸弹窗调用，修复博客发布预览弹窗内嵌 `WebView` 的平台视图包裹隔离问题，并与 Web/宿主编辑器动效体系保持一致。
