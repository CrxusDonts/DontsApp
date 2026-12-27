# 架构与数据模型

[首页](../README.md) / [文档中心](README.md) / 架构与公开契约

## 整体拓扑

![云端的工作区、工具和公开阅读入口共用同一应用进程，分别使用数据库、缓存与对象存储](assets/system-map.svg)

Web、Flutter、浏览器扩展和 CLI 共享 [HTTP 契约](../backend/backend-app/src/main/resources/static/openapi.yaml)。[Java 应用](../backend/README.md)把身份、附件、知识库、收集、博客和 Agent 组合在一起，另由 `common` 提供公共类型、`backend-app` 负责装配。服务端部署一个可执行 JAR。

- **结构化数据**由 PostgreSQL 保存，涵盖正文、不可变版本、材料、提案与任务状态。Flyway 先初始化 V1，再应用[增量迁移](../backend/backend-app/src/main/resources/db/migration)。应用事务负责维护跨表规则和关联清理。
- **会话和缓存**使用 Redis，覆盖登录会话、限流和公开博客 HTML 缓存。**文件字节**存放在私有 S3 兼容桶。客户端拿到短时上传票据后直接传给对象存储，由 Java 核验并确认。业务凭据只发给应用服务。
- **公开阅读**和私有工作区共用应用，具有不同的读取规则。博客读取发布快照，单篇分享每次按令牌和有效期校验并读取活动文档的当前修订。Web 可由 Cloudflare Workers 或 Caddy 托管，两者都为公开阅读请求移除工作区凭据。见[生产拓扑](operations.md)。
- **外部能力**在云端对话中由 Java 后端按配置连接模型、Tavily、E2B 和 MCP。默认审批下的文章编辑经过预览、暂停、用户决策与修订校验。见[一次改稿的代码路径](internal-agent.md#一次改稿经过哪些代码)。
## 同一份 Java 代码如何在两端运行

新建会话时，客户端把请求发给所选宿主。后续消息、审批和停止都回到原宿主。共享的是 [`agent-core` 提供的执行逻辑](../backend/docs/designs/agent-core.md#在-java-宿主中执行一轮)。两端各有自己的运行时实例、数据库、模型设置和访问权限。

```mermaid
flowchart TB
  subgraph cloud["云端对话"]
    web["Web 或 Flutter"] -->|HTTP 与 SSE| service["agent · Spring Boot"]
    service --> backend["PostgreSQL · 业务记录与 Durable"]
    service --> knowledge["知识库、收集、外部连接"]
  end
  subgraph mac["本机对话"]
    local["Mac 上的 Flutter"] -->|应用私有管道| localAgent["agent-local · 内置 JVM"]
    localAgent --> sqlite["每账号 agent.db · 每会话 Durable"]
    localAgent --> project["已授权项目与签名命令服务"]
  end
  service -. 编译依赖 .-> core["agent-core · Java 库"]
  localAgent -. 编译依赖 .-> core
  core --> scope["AgentScope · Harness、Durable、Jobs"]
```

| 发生的事 | 两端共同遵守的规则 | 宿主负责的差异 |
| --- | --- | --- |
| 发送与重试 | 用操作号核对请求，冻结目标、授权与预算。服务端按账号模型档案和版本调用供应商 | 云端校验账号和已选材料。本机核对项目身份，Flutter 通过当前账号的认证连接逐次请求模型 |
| 后台分工 | 工作者只读。完成事件唤醒原主任务，沿用剩余额度。另问的问题独立执行 | 云端读文章，本机读授权目录。回执分别交给 SSE 和私有管道 |
| 等待批准 | 暂停执行，决定和结果对应原工具调用。没有可靠结果的外部操作不能自动重发 | 云端检查目标修订，在业务事务中保存。Mac 重验目录、路径、文件版本或命令摘要 |
| 中断后回来 | 只接续仍有权执行的任务。模型选取上下文与客户端翻页互相独立 | 云端可在另一设备查看。Mac 需要原账号和原资源授权 |

Apple 芯片 Mac 客户端附带由 JDK 25 裁剪的运行时。项目和外部连接仍须按轮授权。在线模型可能收到所选内容，详见[本机的数据范围](agent-local.md#哪些内容会离开这台-mac)。云端和本机都使用 AgentScope Java `2.1.0-beta2`，构建与升级验证见[后端测试说明](../backend/docs/testing.md#本机-agent-与随包-jvm)。

## 从一次操作追到负责的模块

| 你想追的流程 | 客户端先做什么 | 服务端在哪里确认结果 |
| --- | --- | --- |
| [从订阅文章创建卡片](subscriptions.md) | 提交当前阅读版本和选定内容来源 | [订阅服务](../backend/docs/features/subscriptions.md)核对旧关联及版本，原子创建独立卡片 |
| [保存一条网页摘录](captures-api.md) | 提交原始输入与操作号 | `capture` 返回卡片 ID，随后再提取主文和摘要 |
| [连续保存两次](document-save.md) | 先保护当前编辑会话的草稿 | `knowledge` 条件更新正文和关联数据，返回新修订 |
| [插入一张图片](assets-api.md) | 领取票据，直传字节 | `asset` 确认附件，`knowledge` 保存正文引用 |
| [让 Agent 改一段话](agent-protocol.md) | 发送消息、订阅事件、核对提案 | `agent` 读取知识库写入回执，继续执行原任务 |
| [在 Mac 改一个文件](agent-local.md) | 选择项目、核对预览、允许一次 | `agent-local` 复核目录和版本，记录文件操作结果 |
| [把文章发给读者](personal-blog.md) | 选择实时分享或发布定稿 | `blog` 分别读取当前文章或已发布快照 |

## 客户端与共享包职责

| 目录 / 包 | 负责什么 |
| --- | --- |
| `apps/web` | React 19 / Tiptap 3 完整工作区，支持 Cloudflare Workers 边缘托管与 Caddy 自托管 |
| `apps/flutter_client` | 统一的 macOS 桌面与 Android（含折叠屏）原生客户端，承接系统安全存储、分享队列、应用内更新和全部业务工作区 |
| `apps/editor-host` | 供 Flutter macOS（WKWebView）与 Android（WebView）嵌入的 Tiptap 块级编辑器宿主，通过 Pigeon 桥接并对齐 Native 外观 |
| `apps/browser-extension` | Chromium MV3 扩展，用设备授权连接后端，提供当前页 DOM 快照直传收集与离线重试队列 |
| `apps/cli` | 面向外部 Agent 与脚本的 `dontsapp` 命令行工具，内置 5 项 Skills、局部变更与自更新 |
| `packages/ui` | `@dontsapp/ui/kit/*` 公共原语与 Native 令牌定义（`theme.css`），供 Web 和扩展复用，不直接调业务 API |
| `packages/editor` | 编辑器本地模型（版本 10）、结构校验、Markdown/HTML 转换和富块渲染器，显式适配 Java `schemaVersion=4` 传输契约 |
| `packages/api-client` | 存放 Java OpenAPI 镜像（`backend-openapi.yaml`）与生成的 TypeScript 类型，统一业务包络并保留二进制下载例外 |
| `packages/sdk` | 通过 `@dontsapp/sdk` 导出 `createClient`，为 CLI、浏览器扩展等端提供认证会话与可恢复写入能力 |
| `backend/blog/frontend` | 公开博客前端静态资源（`@dontsapp/blog`），随 Java JAR 打包并复用 `@dontsapp/editor/browser/*` 的富块渲染器 |

## Web 模块组织与依赖方向

`apps/web/src/features/` 按一起演进的业务域组织，不按文件后缀拆全局目录，让改一个功能时相关代码尽量挨在一起：

| Feature | 内部功能组 |
| --- | --- |
| `editor` | `clipboard`、`menus`、`toolbars`、`node-views`、`selection`、`insertion` |
| `documents` | `editing`、`history`、`references`、`tags`、`creation` |
| `captures` | `composing`、`listing`、`detail`、`workflow` |
| `personal-agent` | `conversation`、`runtime`、`settings`、`approval`、`composer`、`messages`、`proposals`、`code`、`designme`、`workspace` |
| `workspace` | `tree`、`panels`、`navigation`（页面入口与常驻外壳放在根部） |

跨 feature 引用必须登记在 `apps/web/feature-boundaries.json` 中，由 `corepack pnpm test:tooling` 守卫，防止功能间随意互相渗透。`platform/` 只提供网络传输、存储作用域、认证锁与离开生命周期钩子，不反向导入 `app/`、`features/` 或 `ui/`。

文档页按 `workspace → documents` 单向装配。[页面入口](../apps/web/src/features/workspace/document-page.tsx)保留常驻外壳，切换文章时按文档 ID 重建[编辑会话](../apps/web/src/features/documents/editing/use-document-editing-session.ts)。工作区处理路由、面板和离开请求，文档模块决定能否编辑、保存、恢复或离开。文档模块不导入工作区，类型和懒加载也遵守这个方向。

例如在正文里删除一条内部链接，[工作区](../apps/web/src/features/workspace/workspace-shell-regions.tsx)把当前文章的实时正文传给[引用摘要](../apps/web/src/features/documents/references/references-summary.tsx)，撤销后计数立即恢复。切换到另一篇文章时，只接收文档 ID 匹配的正文。面包屑和引用面板共用[文档树查询](../apps/web/src/features/documents/use-document-tree.ts)，只有[侧栏树](../apps/web/src/features/workspace/tree/use-page-tree.ts)需要拖拽移动与失败回滚。

`apps/web` 与 `apps/editor-host` 共享 `@dontsapp/editor` 的编辑命令与校验逻辑；浏览器专用代码按需从 `@dontsapp/editor/browser/*` 导入。只读正文与 Agent Markdown 代码块复用同一套 `MermaidPreview` 与受控富块渲染。

## 首页活动统计口径（Workspace Activity）

Web 和 Flutter 首页共用后端两个只读接口：区间概览 `GET /api/v1/workspace/activity?range=7d|30d|all&timeZone=<IANA>`，以及点击某一天时按需拉取的 `GET /api/v1/workspace/activity/day?date=YYYY-MM-DD&timeZone=<IANA>&page=1`。

- **自然日窗口**：`7d` 和 `30d` 都包含今天，按设备 IANA 时区划分自然日；`all` 从账号最早可见活动开始算。接口只返回有活动的日期，日历上将写作/收集与 Agent 两行按日期对齐。
- **写作与收集**：依据现存可访问文档的保存历史和收集创建时间统计。同一篇文档一天内保存多次只点亮当日一次，跨多天保存在区间「编辑页面」总数里也只算一篇；「活跃天数」统计有保存或新增收集的自然日数。
- **Agent 用量**合并账号在两端的模型请求。云端任务预留预算后计一次，本机请求由服务端校验并受理后计一次。活跃会话、日期热图与会话明细只包含云端可打开的会话。只用 Mac 项目时，模型请求可能有数值，云端活跃会话仍为零。「已记录 Token」累加已结算请求的输入与输出（缓存命中的输入已包含在内）。如果 86 次请求中有 2 次用量未知，其余合计 34,000 Token，Web 和 Flutter 都显示已记录的 34,000。全部未知时小计为 `null`，两端隐藏这一项。无请求时显示 `0`。
- **当天明细**：每页最多 50 项，按当天最近活动倒序返回当前账号可打开的文档、收集卡片与会话，点选后按各端原有路由直达。

## 草稿、保存与审批边界

[保存时序与事务边界](document-save.md)用两次连续输入说明保存顺序。同一个账号可以同时在多处编辑，客户端还要分清哪一份本机数据可以清理。

- **Web 本机草稿**按文档和编辑会话分开保存。收到服务器回执时只清理匹配的草稿。遇到未来版本时保留原件。[存储与版本检查](../apps/web/src/features/documents/editing/draft-store.ts)
- **Flutter 本机草稿与队列**由不同存储负责。[文档草稿](../apps/flutter_client/lib/data/document_draft_store.dart)按服务地址、账号和文档分开持久化，编辑会话与草稿共享[不可变正文快照](../apps/flutter_client/lib/data/document_snapshot.dart)。本机写入失败时保留当前编辑并暂停提交，基准修订变化时保留冲突草稿，发现更高的封装或正文版本时原样保留文件。[Agent 待受理请求](../apps/flutter_client/lib/features/agent/agent_submission_store.dart)按服务地址、账号和会话隔离，根据回执核对后清除。Android 系统分享也会保留未收到创建回执的本地内容。
- **Agent 写入边界**由宿主按实际回执确认。文章和收集写入要经过归属与修订校验。云端 MCP 写入即使自动批准，也要等外部操作执行器取回结果。Mac Shell 批准范围包含命令调用的脚本。停止已执行的动作无法回滚磁盘变更。详见[Agent 运行协议](agent-runtime.md)。
