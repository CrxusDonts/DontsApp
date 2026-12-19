## 本次更新

- 全面重构并统一 Native 物理弹簧动效内核（`DaSpringCurve` / `DaSpringController`、`DaPressFeedback`、`DaRollingNumber`、`DaReflow`），覆盖导航滑块、列表/瀑布流/文档树补位、活动曲线触控擦洗及 Agent 折叠交互。
- 清理冗余动画时长与裸弹窗调用，确保 Android 端内嵌编辑器及 `WebView` 宿主零透明度/缩放/裁切包裹，并与桌面及 Web 端动效体系保持一致。
