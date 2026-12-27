# 共享组件库与设计 Token（`@dontsapp/ui`）

[项目首页](../../README.md) · [文档中心](../../docs/README.md) · [Soft 设计系统](../../docs/design/design-system.md) · [DESIGN.md](../../DESIGN.md)

> Web 工作区和浏览器扩展共用的 React 19 UI 组件库，也是全仓 Soft设计系统 CSS 变量的单一事实源。本包只放无业务依赖的样式变量与基础交互组件，不发业务请求，也不承担公开博客的主题样式。

## 常用命令

在仓库根目录执行：

```bash
corepack pnpm --filter @dontsapp/ui check
corepack pnpm --filter @dontsapp/ui build
```

## 导出入口与基本用法

`package.json` 暴露了样式入口和组件原语：

| 导出路径 | 说明 |
| --- | --- |
| `@dontsapp/ui/tailwind.css` | Tailwind CSS v4 入口：加载 `theme`、`utilities` 与 `kit/theme.css`，并按 `[data-theme="dark"]` 切换暗色变体 |
| `@dontsapp/ui/kit/theme.css` | Soft 全部 `--da-*` 亮暗变量，覆盖中性画布、实色面板、蓝色交互状态、明暗自适应代码块与语法高亮、圆角及阴影 |
| `@dontsapp/ui/kit/cn` | 基于 `clsx` 和 `tailwind-merge` 的类名合并函数 |
| `@dontsapp/ui/kit/motion` | `usePrefersReducedMotion()` 订阅系统减少动效设置 |
| `@dontsapp/ui/kit/transitions.css` | 由 `theme.css` 引入，统一控制选中指示器、浮层、共享元素和加载动效 |
| `@dontsapp/ui/kit/*` | 基于 Radix UI 和 Tailwind v4 的基础原语（如 `glass-panel`、`atmosphere`、`figure`、`list-row`、`button`、`dialog`、`sheet`、`popover`、`command`、`combobox`、`select`、`segmented`、`tabs`、`toast-stack` 等） |

在消费端全局样式和组件中使用：

```css
@import "@dontsapp/ui/tailwind.css";
```

```tsx
import { Button } from '@dontsapp/ui/kit/button';
import { GlassPanel } from '@dontsapp/ui/kit/glass-panel';

export function ExamplePanel() {
  return (
    <GlassPanel>
      <Button variant="primary">保存更改</Button>
    </GlassPanel>
  );
}
```

## 核心约定与边界

- 跨端变量同源：`src/kit/theme.css` 与 Flutter 端的 `apps/flutter_client/lib/ui/core/da_soft_palette.dart` 维持 1:1 字段和色值映射，内嵌编辑器与浏览器扩展也同步镜像同一套变量。
- [Soft 控件](src/kit/designme-soft.css)适配 DesignMe 的 Composer、Search Input、Segmented Control 与 Toast。主要动作使用 `action` 和 `on-action`，强调文字使用 `accent-fg`，正文和输入区采用实色表面。
- 刻意跳过 Tailwind Preflight：`src/tailwind.css` 不加载 Preflight 重置，只补零宽边框基线与按钮光标样式，避免冲掉 Tiptap 正文排版默认值。
- 减少动态效果：`src/tailwind.css` 内置 `prefers-reduced-motion: reduce` 降级保护，取消过渡与延迟。卡片或图片打开时，`DialogContent` 可通过 `sharedOrigin` 接受 `measureDialogOrigin` 读到的起始位置。详见[交互动效](../../docs/design/design-system.md#交互动效)。
- 博客边界与本地画廊：公开个人博客（`backend/blog/frontend`）采用独立阅读风格，不依赖本包；启动 Web 开发服务后，打开无需登录的 `/dev/design-system` 即可预览两种主题下的控件和布局。

## 相关文档

- [Soft 设计系统规范](../../docs/design/design-system.md)
- [Soft 视觉母本（DESIGN.md）](../../DESIGN.md)
- [Web 工作区](../../apps/web/README.md)
- [Flutter 客户端](../../apps/flutter_client/README.md)
