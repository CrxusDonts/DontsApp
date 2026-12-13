# RSS 订阅阅读实施计划

本页记录实现与验证范围。使用方法见[订阅阅读](../../subscriptions.md)，抓取和调度规则见[服务端说明](../../../backend/docs/features/subscriptions.md)。

**目标**　在 Web、macOS 与 Android 读同一批订阅，明确选择后才进入收集箱。

**架构**　Java 25 的 capture 模块维护独立的订阅数据，按账号更新。Web 用统一鉴权客户端和 OpenAPI 生成类型，Flutter 复用原生会话与工作区导航。

**技术栈**　Spring、PostgreSQL、Jsoup、JDK XML、React 和 Flutter，沿用现有依赖。

**设计**　[订阅与阅读](../specs/2026-12-13-rss-reader-design.md)

## 共同约束

- 支持公开 RSS 2.0、Atom 1.0 和网页声明的源。首次默认最近 10 篇未读，之后约每 30 分钟检查更新。
- 阅读和星标不创建卡片，不调用模型。只在明确收集后走原有流程。桌面自动预览不改已读。
- 只新增迁移，不改基线。使用隔离测试环境。生产源文件不超过 600 行。

## 复查重点

- 同一个源经过重定向后只有一个订阅，相对链接按最终地址解析。
- 来源中一张追踪图片不应触发客户端请求。恶意 XML 和响应超限不影响已存内容。
- 文章更新后旧页面上的收集操作需要重新确认。重试已成功的保存应返回原卡。
- 两台设备并发修改时，撤销批量已读保留后续手动操作和期间新到的文章。
- 窄屏阅读返回、输入法组词和切换工作区不应丢失阅读位置或草稿。

## 一、统一协议和服务端读取

- [x] 在 `backend/backend-app/src/main/resources/static/openapi.yaml` 定义 `/api/v1/subscriptions`、来源、分组、文章、提取、收集和已读批次。运行根目录 AGENTS 所列生成命令，再用 `--check` 比对。
- [x] 在 capture 的 `infrastructure/web` 下给网页抓取器加专用响应策略。先用单测覆盖重定向、混合源、错误网页、外部实体与超限，再实现 `SubscriptionReader.discover/fetch/extract`，复用网页正文转换。
- [x] 在 `CaptureCommandService.collectSubscription` 测试并区分源正文、网页正文、摘要、书签和文字，快照使用服务端来源。

## 二、订阅状态和定时更新

- [x] 在 `backend/backend-app/src/main/resources/db/migration` 追加 V9。用隔离 HTTP 测试验证首次 12 篇产生 10 篇未读、重复添加、错账号访问、退订再订阅。
- [x] 在 capture 各层的 `subscription` 功能包实现短事务、租约、失败退避、游标和批次快照。确认退订使旧租约失效，批次撤销忽略之后的操作。
- [x] 持有账号锁时检查旧卡、文章版本，创建卡片并关联。用真实持久化验证并发和回执丢失后的重试。

## 三、两端阅读器

- [x] Web 在 `apps/web/src/features` 接入工作区导航与响应式阅读器，用模拟接口验证首次订阅、筛选、提取失败、星标、批量撤销和收集。用 Playwright 复查宽窄布局、焦点及返回。
- [x] Flutter 在 `apps/flutter_client/lib` 接入原生会话、导航和阅读器。用 widget 测试复查手机、桌面、返回、主题和阅读状态，运行静态分析和回归测试。
- [x] 核对端点、字段、错误语义，更新使用指南和后端文档。验证 Java 测试、Web 类型和测试、Flutter 测试、`corepack pnpm check:docs`、`corepack pnpm check:file-length` 及 `git diff --check`。


## 验证记录

用 8 个公开 RSS 源的实际响应和一个网页声明做了隔离回放。Java 通过临时 PostgreSQL 和 Redis 处理读写，Web 与 Flutter API 客户端分别登录同一个测试账号。一个 50 篇的源首次显示 10 篇未读，主动读完并加星标后刷新仍为 50 篇，未读 9 篇。Flutter 批量已读后撤销，接着两次收集同一篇全文，Web 打开了关联卡片。外部传输使用录制的响应，未验证生产网络、真机与物理输入法。

上线时，启用出站代理的实例需先更新[代理 Worker](../../../backend/docs/production-deployment.md#出站代理-workeropscf-proxy)。
