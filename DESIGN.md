---
version: alpha
name: DontsApp Soft
description: "DesignMe Soft for a quiet writing workspace. Neutral canvas, solid surfaces, thin borders, restrained shadows and blue for action and focus."
colors:
  light:
    canvas: "#FAFAFA"
    surface: "#FFFFFF"
    reading: "#FFFFFF"
    well: "#F4F4F4"
    hairline: "#E8E8E8"
    line-strong: "#DCDCDC"
    ink: "#121212"
    ink-2: "#525252"
    ink-3: "#6A6A6A"
    accent: "#116FF8"
    accent-fg: "#155FC4"
    accent-soft: "#EAF2FF"
    action: "#0967E8"
    on-action: "#FFFFFF"
    segment-thumb: "#FFFFFF"
  dark:
    canvas: "#0C0C0C"
    surface: "#181818"
    reading: "#131313"
    well: "#262626"
    hairline: "#303030"
    line-strong: "#404040"
    ink: "#EDEDED"
    ink-2: "#A3A3A3"
    ink-3: "#909090"
    accent: "#2F80FF"
    accent-fg: "#80B4FF"
    accent-soft: "#172942"
    action: "#0967E8"
    on-action: "#FFFFFF"
    segment-thumb: "#393939"
rounded:
  track: 4px
  ribbon: 8px
  segment: 9px
  control: 10px
  tile: 12px
  panel: 16px
  hero-panel: 20px
  full: 9999px
spacing:
  unit: 4px
  inline: 8px
  group: 12px
  panel-pad: 16px
  section: 24px
  touch: 44px
---

# DontsApp Soft

[DesignMe Soft](https://designme.dev/library?style=soft&theme=light#c31) 是工作区的视觉参考。Web、Flutter、浏览器收集扩展和内嵌编辑器共享同一组选择、编辑、阅读与反馈规则。具体组件、交互约定和验证方法见[设计系统](docs/design/design-system.md)。

## 从内容开始

打开一篇文章时，第一眼看到标题和正文。侧栏内用一行说明当前位置，右侧留给按需展开的目录、历史、引用或对话。正文与工具栏之间用间距隔开。高频按钮安静地待在内容附近，悬停、聚焦或选中时再加强边界。移动端保留常用入口，其余动作放入菜单与底部面板。

- `canvas` 是整页背景，`surface` 承载分组，`reading` 承载长文。桌面上以细边界分隔工作区，手机上尽量把宽度留给文字。
- 同一组中的行共享背景，用留白和短分隔线组织。弹窗、下拉菜单等浮层才用更明显的阴影。表面不采样背后的内容，深色主题保留层次。
- `ink` 用于标题、正文和当前值，`ink-2` 用于说明、普通图标与次要操作，`ink-3` 用于占位提示、时间和单位。使用系统中文字体，正文可按偏好换衬线。代码和终端用 JetBrains Mono 与系统回退。
- 蓝色有明确用途。`accent` 指示焦点和位置，`accent-fg` 用于可读的链接、选中文字和图标，`accent-soft` 对应浅选区。主操作使用 `action` 和 `on-action`。警告、错误、成功有各自的文字、图标和语义色。

## 用形状说明用途

- 菜单行和小标签用 8px，常规按钮与单行字段用 10px。分段控件以 12px 的轨道包住 9px 的滑块，留 3px 内距。卡片用 12px，输入区和面板用 16px，大型弹窗可用 20px。圆形保留给头像、圆点与独立的圆形操作。
- 多行正文从左上角开始排。收集卡片和对话共用输入区外框，光标进入后只出现一圈焦点反馈。附件、标签和工具行可以换行，输入内容增高时边角保持不变。
- 触控操作保留至少 44px / dp 的独立命中范围。图标按钮有可访问名称，选中、禁用和忙碌时不改变位置。对话框关闭后焦点回到入口，键盘和系统返回都能退出。
- 按压、导航与展开可以被下一次操作打断。正文输入、流式回答和刷新保持稳定。系统要求减少动态效果时，直接显示当前结果并保留焦点反馈。

## 交付前核对

同一条含标签和附件的随手记，分别检查空白、聚焦、换行、保存中和失败。切换明暗、缩小窗口、放大文字并打开键盘。再从收集箱进入阅读、回到列表、继续输入，核对内容、滚动位置与焦点。复用入口见[组件对照](docs/design/component-reuse.md)。独立公开博客保留作者的阅读主题。
