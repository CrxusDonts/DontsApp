# 架构现状

[首页](../../README.md) / [后端文档](README.md) / 架构与决策

> [!NOTE]
> 本文描述 `backend/` 下 Java 25 / Spring Boot 4.1.2 模块化单体的现行结构与硬边界。数据库于 2026-12-06 完成单文件基线归并，以 [V1 初始 schema](../backend-app/src/main/resources/db/migration/V1__initial_schema.sql) 初始化全新空库（后续变更从 `V2` 起增量追加）。历史取舍见 [ADR 索引](decisions/README.md)。

## 模块拓扑与职责

[父 POM](../pom.xml)聚合 10 个 Maven 模块，[ModuleTopologyTest](../backend-app/src/test/java/com/donts/backend/bootstrap/ModuleTopologyTest.java)校验模块清单。云端只有一个 Spring Boot 启动模块 `backend-app`。它把云端业务和依赖打进 `donts-backend.jar`。`agent-local` 另由 macOS 应用启动，包内带助手所需的 JVM。

图中展示主要编译依赖，箭头从使用方指向依赖。实现细节以各模块的 `pom.xml` 为准。业务域之间通过公开 `*.api.*` 契约与纯值对象协作。`agent-core` 是两个宿主直接引用的执行库。

```mermaid
flowchart LR
    App["backend-app"] --> Agent["agent"]
    App --> Blog["blog"]
    App --> Capture["capture"]
    Agent --> Core["agent-core"]
    Core --> Common["common"]
    LocalAgent["agent-local"] --> Core
    LocalAgent --> Common
    Agent --> Blog
    Agent --> Capture
    Agent --> Knowledge["knowledge"]
    Blog --> Knowledge
    Capture --> Knowledge
    Knowledge --> Asset["asset"]
    Asset --> Identity["identity"]
    Identity --> Common["common"]
```

| Maven 模块 | 当前职责 |
| --- | --- |
| `common` | 纯业务错误包（`common.error`）、共用 DTO（`ApiResponse`、`PageResult`）、统一 `JsonUtils` 与出站代理策略（`common.net`）；不依赖业务模块或 Spring |
| `identity` | 账号、登录与不透明 Bearer 会话（Sa-Token + Redisson）、设备授权、可信身份（`CurrentActor`、`ExecutionIdentity`）、账号通用偏好及跨模块咨询锁 `OwnerLockApi` |
| `asset` | 私有不可变附件元数据、归属校验、S3 预签名直传与流式下载、临时对象登记及过期清理（`AssetMaintenanceApi`） |
| `knowledge` | 原生 Tiptap v4 正文、不可变历史与检查点、页面树、收藏/最近访问、标签、双向链接、正文资源与手工附件、Markdown 交换、语义编辑（`KnowledgeEditApi`）及工作区导入导出（`exchange`） |
| `capture` | 收集模块：幂等收集卡片、扩展 DOM 快照直传或服务端 SSRF 防护抓取、私有 S3 封面转存、可选 AI 理解 SPI（`CaptureAiEnricher`）、`user`/`ai` 双源标签、轻追记时间线、回收恢复与一步转正页面 |
| `blog` | 博客站点配置、文章草稿、AI 发布资料建议、冻结预览、不可变公开快照、独立媒体清单授权、公开只读 API（含 RSS/sitemap）及 Java Thymeleaf 渲染与有界 HTML 缓存 |
| [agent-core](../agent-core/pom.xml) | 可嵌入的 Java 执行入口，共用模型与工具循环、检查点、后台分工、历史选择与压缩、额度和用量规则。仓库内只依赖 `common` |
| [agent-local](../agent-local/pom.xml) | 面向 Flutter 的私有标准管道、项目授权、文件与命令工具、逐次审批、本机记忆和 SQLite 存储 |
| [agent](../agent/pom.xml) | 云端 HTTP 与 SSE、账号和设备授权、审批与交付回执、PostgreSQL 存储、分层记忆、MCP、定时任务、分支对话、个人技能与 E2B 沙箱 |
| `backend-app` | 启动组装、Flyway 迁移、HTTP 鉴权/异常/8 MiB 请求体上限、跨模块全局搜索（`GlobalSearchService`）、工作区首页活动汇总（`WorkspaceActivityService`）、离线维护 CLI（`MaintenanceMain`）及架构与集成测试 |

模块划分遵循 [ADR 0013](decisions/0013-consolidate-business-modules.md)：只有具备清晰业务边界与编译期隔离收益的领域才独立成 Maven 工程；知识导入导出归 `knowledge`，账号偏好归 `identity`，全局搜索与工作区活动聚合归 `backend-app`。

## 模块内分层与架构守卫

每个业务模块按 `interfaces` / `application` / `domain` / `infrastructure` 分层，层内按具体功能分包（例如 `knowledge` 中的 `document`、`history`、`tree`、`tag`、`attachment`、`content`、`exchange`）。仅在职责真实存在时建目录，不预建空包。

[ADR 0015](decisions/0015-architecture-hardening-and-single-track-agent.md) 确立了零豁免的 ArchUnit 守卫（位于 `backend-app/src/test/java/com/donts/backend/bootstrap/`）：

- **跨模块公开契约**：跨业务模块与 `backend-app` 只能访问对方公开 `*.api.*` 接口及 `knowledge.domain.content.{model,editor.model}` 纯值类型，禁止导入内部实现、仓储或 Mapper。
- **层间依赖单向性**：`domain` 不依赖 Spring、Jackson、AgentScope 或 Reactor；`interfaces` 不依赖 `infrastructure`；持久化与基础设施层不反向依赖应用服务（仅允许依赖 `.port.` 与 `.dto.`）。
- **单模块 SQL 归属**：逐表校验业务模块 MyBatis SQL 仅访问本模块物理表，全仓业务 SQL 禁止跨模块查询 `identity_accounts` 或直接 `JOIN` 其他模块表。
- **Agent 单轨与沙箱边界**：`agent` 统一执行 `TaskKind.AGENT`，禁止启动宿主浏览器或本机容器渲染子进程（`SandboxRuntimeArchitectureTest`）。

## 共用协议、JSON 与事务边界

### 统一响应与序列化

`/api/**` 业务 JSON 接口统一由 Controller 显式返回 `common.dto.ApiResponse<T>`（固定 `{code, desc, data}`，保留真实 HTTP 状态码，无数据或失败时 `data` 显式为 `null`），不使用 `ResponseEntity` 或全局盲目包装。按页码分页的接口复用 `PageResult(items, total, page, pageSize)`，历史与全局搜索使用独立游标分页。私有附件下载、公开快照媒体、工作区 ZIP 导出通过 `void HttpServletResponse` 输出二进制，公开 RSS/sitemap 输出 XML，Agent 实时事件使用认证 SSE，健康检查与静态 `/openapi.yaml` 保持原生格式。

`common.json.JsonUtils` 维护单一不可变 Jackson 3 `JsonMapper`：拒绝未知字段、隐式标量转换与基础类型 `null`，默认省略普通 `null`（协议要求显式 `null` 的字段由字段注解保留），时间统一为 ISO 8601 UTC 字符串。`backend-app` 的 `JsonConfiguration` 在启动时用 `JsonUtils.sharedMapper()` 注册 HTTP Bean，使 HTTP 与 JSONB 持久化保持同一套规则。AgentScope、OpenAI 与 MCP SDK 的 Jackson 2 类型封装在 `agent-core` 与宿主的适配层内，跨边界仅传递公开值或 JSON 文本。

### 事务边界与咨询锁

数据库事务声明在 `application` 层的完整用例入口（`@Transactional`），Repository/Mapper 参与调用方事务，不用 `REQUIRES_NEW` 拆散原子写入。对象存储上传、网页抓取、MCP 通信与模型调用全部放在数据库事务之外。

#### 删除一个标签，谁负责清理关联

[迁移 V3](../backend-app/src/main/resources/db/migration/V3__drop_db_business_logic_and_constraints.sql) 移除了业务外键、CHECK、触发器、函数和视图。判断现行行为时要同时读[基线后的迁移](operations.md#v1-数据库基线)和应用事务。数据库仍负责主键、唯一性、非空与并发控制。

比如[删除标签](features/tags.md)，应用先按账号清掉文档与标签的关联，再删除标签本身。任一步失败，事务一起回滚。只找数据库级联规则会漏掉这段逻辑。[永久删除收集卡片](features/captures.md)和[记录产物版本](features/agent-sandbox.md)也能在各自的仓储里看到写入顺序。

#### 哪些写入会互相等待

跨模块需要按账号串行化的操作通过 `identity.api.OwnerLockApi` 获取 PostgreSQL 事务级咨询锁（`pg_advisory_xact_lock(scope, ownerId)`）并核验账号存在。锁按业务作用域与账号划分。

| 锁作用域 `scope` | 负责模块与协调场景 |
| --- | --- |
| `"knowledge"` | 文档创建、页面树移动、回收恢复、局部编辑计划提交、标签替换、文档附件绑定、导入回执 |
| `"identity.device"` | 设备授权挑战与决策 |
| `"asset.direct-upload"` | 附件直传票据配额与幂等准备 |
| `"blog"` | 站点配置、草稿、预览、发布与撤回 |
| `"capture"` | 收集卡片创建与状态流转，含从订阅文章创建卡片 |
| `"capture.subscription"` | 订阅目录、来源合并、阅读状态与已读批次 |
| `"agent.memory"` | 个人记忆偏好更新与归并 |
| `"agent.mcp"` | MCP 连接登记、探测与授权变更 |

普通文档正文保存继续使用文档级 `baseRevision` CAS（`UPDATE` 同时匹配 `owner_id`、`id` 与 `revision`）。

## 正文模型、生命周期与基础设施

### 原生 Tiptap v4 正文与交换

权威正文格式为 `{ "schemaVersion": 4, "editor": ... }`（见 [ADR 0011](decisions/0011-content-node-objects.md) 与 [ADR 0012](decisions/0012-native-content-only.md)），直接保存 Tiptap 原生节点树、对象形式 `marks` 和白名单属性，避免前后端之间来回转译失真。`EditorNode` / `BlockNode` / `InlineNode` 搭配含 `code`/`desc` 的 `EditorNodeType`，在领域层直接检查每个节点的合法性并生成纯文本投影；`EditorContent` 负责全篇预算校验（深度 64、50,000 节点、1,048,576 UTF-16 单元、100 个唯一资源，表格上限 100x100）；HTTP 层再由 `RequestBodyLimit` 统一拦截超过 `8 MiB` 的 JSON 请求。

Markdown 仅作导入导出交换格式，在 `knowledge` 基础设施层通过 CommonMark 及官方删除线、GFM 表格和任务列表扩展适配，预览时明确返回结构降级告警。需要无损往返时走 `knowledge.exchange` 的 ZIP 原生导出包：导出包通过 manifest 同时保存原生 JSON、页面层级、标签、手工附件与资源引用，导入时新建内部标识并自动重映射站内链接，防止覆盖现有页面。详见 [原生富文本正文](features/rich-content.md)、[Markdown 交换](features/markdown.md) 与 [工作区交换](features/exchange.md)。

### 文档生命周期与私有附件

文档活动条件为 `trashed_at IS NULL`。创建、保存、历史恢复与软删/恢复均在单一 PostgreSQL 事务内同步写入正文、不可变历史快照（`knowledge_document_versions`）、搜索文本投影及当前/历史资源引用与块链接投影。页面树由纯领域 `DocumentTree` 维护，每账号上限 10,000 篇活动文档；软删除单篇时将其直接子节点提升为根，更深后代跟随。标签每文档上限 20 个，手工附件列表每文档上限 100 个，均不纳入正文修订与历史。

`asset` 将原始字节存入私有 S3 兼容桶，PostgreSQL 仅存归属、长度与 SHA-256 元数据。正常上传走「准备短时预签名票据 -> 浏览器条件 `PUT` 直传 S3 -> 后端核验实际长度与摘要后原子发布」三步，单文件上限 `6 MiB`。未发布临时对象由 `AssetMaintenanceApi` 与 `TemporaryAssetCleanup` 周期回收；已确认的正式 `assets` 原始字节不可变，不提供自动 GC 或永久删除。详见 [私有附件](features/assets.md) 与 [正文资源](features/content-assets.md)。

### Redis 与统一连接

Redis 统一使用单一 `RedissonClient`：承载 Sa-Token 官方 Redisson/Jackson 3 会话 DAO（30 天有效期，剩余不足 15 天自动滑动续期）、登录共享限流（`RRateLimiter` OVERALL 模式：每账号 10 次/60 秒、每直接来源地址 60 次/60 秒）与博客公开页面有界 HTML 缓存。`/health/ready` 探测 PostgreSQL 与 Redisson 连接，不探测 S3 或模型服务。详见 [Redis、会话与登录限流](features/redis.md)。

## 收集箱、个人博客与工作区聚合

[订阅阅读](features/subscriptions.md)由 `capture` 模块维护独立来源和文章。网络读取在事务外，更新时复核来源租约。用户收集时在收集账号锁内核对条目版本，创建卡片并写回关联。未收集的订阅文章不进入工作区活动统计。

- **收集箱（`capture`）**：负责管理不可变原始来源与图片尺寸，支持幂等创建卡片、`user`/`ai` 双源标签和 flomo 式轻追记，并可随时通过 `CaptureDocumentPromoter` 一步转正为知识库页面。网页快照支持扩展直传 `clientSnapshot`，也支持服务端虚拟线程（`CaptureSnapshotRunner`）后台抓取；抓取时每跳校验 DNS 并钉住公网 IP（支持可选出站代理），封面转存私有 S3 以防原站外链失效。AI 理解由 `CaptureEnrichmentRunner` 通过可选 `CaptureAiEnricher` SPI 委托下游 `agent` 执行，避免收集模块反向耦合模型运行时。详见 [收集模块](features/captures.md)。
- **个人博客（`blog`）**：按 `SiteService`、`DraftService`、`PreviewService`、`PublicationService`、`PublicBlogService` 分工，通过 `KnowledgeApi` 读取可信快照。预览冻结内容与媒体清单，确认发布生成独立不可变公开版本；源文档后续修改或删除不自动覆盖线上文章。匿名 `GET`/`HEAD` 仅开放 `/api/v1/public/blog/**` 与 `/blog/{siteKey}`，媒体按当前公开版本清单的独立 key 授权，不暴露私有 `assetId`。详见 [独立博客发布](features/publishing.md)。
- **工作区跨模块聚合（`backend-app`）** 使用 `GlobalSearchService` 组合知识与收集搜索。[WorkspaceActivityService](../backend-app/src/main/java/com/donts/backend/application/activity/WorkspaceActivityService.java) 在只读的一致性快照中编排 `KnowledgeActivityApi`、`CaptureActivityApi` 与 `AgentActivityApi`，汇总写作、收集和模型用量并按设备时区切分日期。会话活跃度和用量共用模型请求筛选条件。按日查看时，各模块返回窗口前缀切片与去重总数，在应用服务内合并排序并切片分页；即使请求页越界，响应仍携带当天总数，条目为空。

## Agent 架构与执行边界

一个会话在创建时选定云端或本机。定位执行问题时，先按执行端查受理和恢复，再看同一套 Java 执行代码。

端云共享的执行策略和宿主的存储实现各有依赖边界。[架构测试](../backend-app/src/test/java/com/donts/backend/bootstrap/ArchitectureTest.java) 约束领域规则不引用框架，持久化实现通过端口、数据对象和领域类型协作。[模块检查](../backend-app/src/test/java/com/donts/backend/bootstrap/ModuleTopologyTest.java) 解析 `agent-core`、`agent`、`agent-local` 的生产和测试源码，核对包声明与目录，并禁止两个构件声明同一个包。规则覆盖应用、领域、接口和基础设施各层。

| 从哪里跟读 | 验证什么 |
| --- | --- |
| 云端 [CloudTaskHandoff](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/durable/cloud/CloudTaskHandoff.java) → [CloudTaskAdapter](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/durable/cloud/CloudTaskAdapter.java) → [AgentScopeEngine](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/cloud/AgentScopeEngine.java) | 消息和任务先在业务事务中提交。取得执行权后核对账号、设备会话、目标修订和预算。云端宿主提供知识库工具、[MCP 授权](agent-runtime.md#经审批的外部服务操作)、交付检查与[按需 E2B 沙箱](features/agent-sandbox.md) |
| 本机 [LocalMain](../agent-local/src/main/java/com/donts/backend/agent/local/LocalMain.java) → [LocalSession](../agent-local/src/main/java/com/donts/backend/agent/local/LocalSession.java) → [LocalMainTurn](../agent-local/src/main/java/com/donts/backend/agent/local/LocalMainTurn.java) → [LocalEngine](../agent-local/src/main/java/com/donts/backend/agent/local/LocalEngine.java) | Flutter 通过私有管道发送请求。宿主核对项目目录和本次授权，在账号的 `agent.db` 记录会话、审批与回执。进程重启后，需重新取得本轮所需的凭据和目录权限才能接续 |
| 共用 [MainTurnHarness](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/durable/MainTurnHarness.java) → [AgentRuntime](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/AgentRuntime.java) → [AgentScopeLoop](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/AgentScopeLoop.java) | 核对租约和本次授权的工具。模型、预算、存储和审批能力由宿主提供。需要审批却缺少审批入口时，运行在调用模型前就会被拒绝。最小接入示例见 [AgentRuntimeTest](../agent-core/src/test/java/com/donts/backend/agent/embedding/AgentRuntimeTest.java) |

两端都由 `AgentRuntime` 调度模型和工具。供应商调用集中在服务端，本机通过[认证模型流](designs/agent-core.md#本机执行怎样请求模型)逐次请求生成。两端都，把一项受理请求从取得租约到挂起或确认结束的过程交给 [MainTurn](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/durable/MainTurn.java)。

[AgentScope Java `2.1.0-beta2`](dependencies.md#agentscope-与模型传输) 的 `DurableRuntime` 调度同一会话内串行的主回合，管理运行租约、检查点和中断接管。云端用 [PostgresBackend](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/durable/cloud/CloudRuntimeConfiguration.java)，本机在[每个会话的独立目录](../agent-local/src/main/java/com/donts/backend/agent/local/LocalState.java)使用 `LocalBackend`。恢复执行时还要核对业务回执。已批准却无法确认执行结果的写操作不会自动重放。

例如，请助手核对三份记录再写一篇报告。[SuperAgentRouter](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/superagent/SuperAgentRouter.java) 将已准入的读取任务交给 AgentScope 的 `AsyncSubagent` 和独立 Job。后台读取期间，用户可以继续提问，也可以[给指定分工追加指令或单独停止](contracts.md#个人-agent-接口)。整组结束且有可用结果时，从派发这组工作的回合恢复模型状态。即使用户已插问或原任务又派出第二批工作，主任务仍沿用已有权限和预算，写入仍需遵循本次任务的审批规则。全部停止或原任务已撤销时，不会因此发起写入。

详见[云端任务生命周期](agent-runtime.md)、[本机权限与恢复](designs/agent-core.md)和[跨端消息、任务与事件](../../docs/agent-runtime.md)。

## 当前边界与非目标

- **单用户自托管**：不提供多租户协作空间、公开注册或细粒度成员角色体系，跨账号访问一律返回 404。
- **无历史系统兼容负担**：按 [ADR 0005](decisions/0005-knowledge-first-fresh-start.md) 与 [ADR 0012](decisions/0012-native-content-only.md) 设计，不兼容历史 Nest/Pi 协议或早期原型正文格式。
- **资产保守策略**：已确认私有附件与文档历史快照不可变，当前不提供自动永久 GC；备份与恢复必须联合保存 PostgreSQL、S3 对象与加密主密钥。
