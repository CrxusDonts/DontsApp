# Agent 在 Java 后端怎样运行

[后端文档](README.md) / [一次改稿的源码导读](../../docs/internal-agent.md) / [前后端通信图解](../../docs/agent-protocol.md) / [跨端协议参考](../../docs/agent-runtime.md)

从收到消息到写入文章，有三处边界值得先看。HTTP 请求负责受理，后台任务持有执行权，业务服务有权决定一次写入能否提交。追查一条请求时，先按会话和任务找到当前状态，再沿下面的调用关系定位到负责的代码。

## 执行端与共享模块

同一对话只由创建它的执行端受理。云端由下文的 Spring 应用持有，本机由 [DesktopHost](../agent-desktop/src/main/java/com/donts/backend/desktop/DesktopHost.java) 持有。两端都使用 [AgentScopeLoop](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/AgentScopeLoop.java)、[RunToolRegistry](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/RunToolRegistry.java) 和同一套模型传输、工具发现、压缩与交互回答处理。依赖关系见 [Agent Core](designs/agent-core.md)。

例如用户想比较项目中两个方案的实测耗时。本机可用 `search_files` 定位数据，加载 `interactive-visual`，通过 `tool_search` 找到 `show_interactive`。模型拿到成功的工具发现回执后才会看到展示工具的参数。文件里出现同名字符串不会增加权限。云端同样能生成交互演示，但读取材料限于那次云端会话获准使用的资源。

## 模块结构与 AgentScope 2.1.0-beta2 接入

[agent 模块](../agent/src/main/java/com/donts/backend/agent/)和知识库、收集、博客一起运行在 Java 25 与 Spring Boot 应用里。API 和 SSE 在 `interfaces`，用例与端口在 `application`，任务状态与业务规则在 `domain`，框架、模型适配、持久化与调度在 `infrastructure`。

| 阶段 | 代码入口 | 关键职责 |
| --- | --- | --- |
| 受理 | [ConversationMessageService](../agent/src/main/java/com/donts/backend/agent/application/conversation/ConversationMessageService.java) · [CapabilityAdmission](../agent/src/main/java/com/donts/backend/agent/application/capability/CapabilityAdmission.java) | 幂等校验，确定任务可用能力，在同一事务保存用户消息与排队任务。提交后把已受理的任务交给 Durable。 |
| 调度 | [CloudTaskHandoff](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/durable/cloud/CloudTaskHandoff.java) · [CloudTaskAdapter](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/durable/cloud/CloudTaskAdapter.java) | 同一会话的输入进入同一条主线程。Durable 排队并授予执行权，业务事务核对原账号、目标修订和预算周期。 |
| 执行 | [AgentWorker](../agent/src/main/java/com/donts/backend/agent/infrastructure/execution/task/AgentWorker.java) · [TaskRunner](../agent/src/main/java/com/donts/backend/agent/application/execution/TaskRunner.java) | 准备冻结的历史与输入。普通任务进入主引擎，收集整理和文章改图等固定工作流有专门执行路径。 |
| 模型循环 | [AgentScopeEngine](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/AgentScopeEngine.java) · [HarnessFactory](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/HarnessFactory.java) · [LeaseStream](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/LeaseStream.java) | 装配 `HarnessAgent`、模型、工具和状态存储，消费 `streamEvents`，处理暂停与恢复。 |
| 写入与恢复 | [DocumentAuthoringService](../agent/src/main/java/com/donts/backend/agent/application/content/DocumentAuthoringService.java) · [ProposalDecisions](../agent/src/main/java/com/donts/backend/agent/application/approval/ProposalDecisions.java) · [ApprovalResumption](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/approval/ApprovalResumption.java) | 编译并预览改稿，固定提案，按确认结果提交或拒绝。恢复时按原工具调用 ID 回填回执。 |
| 收尾 | [TaskDelivery](../agent/src/main/java/com/donts/backend/agent/application/execution/TaskDelivery.java) | 核对引用、写入与实际交付，更新任务结果和进度。 |

[共享执行循环](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/AgentScopeLoop.java) 负责流式输出、模型重试、审批挂起与交付补做。云端仍在 AgentScopeEngine 里准备会话、材料、身份与沙箱，按运行提供 [RunBindings](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/RunBindings.java)。两端使用相同的模型请求逻辑，模型版本与密钥由各自的 ModelAccess 在宿主内解析。

### 工具如何进入模型循环

[LeaseStream](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/LeaseStream.java) 通过 [RunToolRegistry](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/RunToolRegistry.java) 组合本次运行的工具，拒绝越权注册或同名覆盖。云端由 [CloudRunTools](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/CloudRunTools.java) 提供以下两类实现。桌面构建入口独立检查工具集，可使用空集合或本机只读文件，无需注册云业务工具。远端沙箱降级为只读仍会移除整组沙箱权限。

- [AgentScopeToolBridge](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/AgentScopeToolBridge.java) 把应用层工具接入框架，由 [ToolDispatcher](../agent/src/main/java/com/donts/backend/agent/application/execution/tool/ToolDispatcher.java) 调用注册的处理器。
- [DocumentAuthoringTools](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/contentedit/DocumentAuthoringTools.java) 等直接按框架工具接口注册。[TaskExecutionMiddleware](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/TaskExecutionMiddleware.java) 在 `onActing` 检查调用，并用已交给分发器的工具名区分计费和跟踪职责，避免同一次调用重复扣减。

### 依赖与运行资源

- **依赖**由 [Maven 配置](../pom.xml)固定版本。模型适配支持无状态 OpenAI Responses 与原生 Gemini，框架使用 AgentScope Java `2.1.0-beta2` 的 Harness、Durable、模型和 E2B 扩展。当前为测试版，升级时需核对中断恢复、审批、后台任务和幂等键。

- **序列化与日志隔离**：框架、OpenAI 与 MCP SDK 使用的 Jackson 2 留在 `agent` 基础设施层；产品 HTTP 与 JSONB 保持统一 Jackson 3（`common.json.JsonUtils`）。`application.yaml` 将 `io.agentscope`、`io.modelcontextprotocol` 与 `org.apache.hc.client5.http.{wire,headers}` 日志级别固定为 `OFF`，避免原始上游错误正文或凭据进入日志。
- **提示词**在[资源目录](../agent-core/src/main/resources/agent-prompts/)。先读[主提示词](../agent-core/src/main/resources/agent-prompts/core.md)，再按场景读能力片段、交付检查与固定工作流。资源在启动时加载，见[维护与验证](features/agent-prompts.md)。
- **Langfuse 可观测性**：`infrastructure.engine.observability` 维护独立受管的 `OpenTelemetrySdk`（`LangfuseSdkHandle`，不注册全局 OTel）、`AgentTracer` 与最外层中间件 `LangfuseAgentMiddleware`（`order = 20000`），覆盖主对话、L2 自动压缩、派生子 Agent、固定文档工作流与 4 类后台/辅助模型入口；通过 `MeasuredAgentTools` 按 Reactor `ContextView` 与 `callId` 在工具 Span 精准记录 `dontsapp.tool.actual_duration_ms`（并行批次不污染父 Agent Span），`ToolSuspendException` 挂起记为 `LEVEL_DEFAULT` + `awaiting_approval`（不误报错误），按互斥分桶拆分缓存与推理 Token，异常与凭据安全剥离，未配置或导出失败自动降级。

## 后台调度、租约、并发与数据库事务

### 后台 Worker 与并发槽位

[CloudRuntimeConfiguration](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/durable/cloud/CloudRuntimeConfiguration.java) 把主任务与后台分工注册到同一个 `DurableRuntime`，共用 `PostgresBackend`。会话键由账号和对话 ID 组成。同一个对话的 `main` 线程按顺序处理用户任务和后台唤醒，分工则由各自的 Job 独立执行。以下组件默认启用，测试可用 `backend.agent.worker-enabled=false` 关闭后台运行。

| Worker 组件 | 并发与轮询策略 | 职责 |
| --- | --- | --- |
| [CloudRuntimeLifecycle](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/durable/cloud/CloudRuntimeLifecycle.java) | 每进程共享 8 个框架执行槽，同一主线程串行 | 启停 Durable，提交后交接新输入，每秒补送未确认的输入并检查提案是否到期 |
| `ExternalActionWorker` | 每进程最多 `2` 个虚拟线程槽位；`500ms` 轮询 | 领取已批准或 Bypass 自动入队的 `agent_external_operations` 并执行远程 MCP 写入 |
| [AgentSchedulePoller](../agent/src/main/java/com/donts/backend/agent/infrastructure/execution/schedule/AgentSchedulePoller.java) | 每轮结束后间隔 1 秒再轮询 | 锁定到期计划，投递触发消息与普通任务，推进计划状态 |
| [MemoryEmbeddingWorker](../agent/src/main/java/com/donts/backend/agent/infrastructure/execution/embedding/MemoryEmbeddingWorker.java) | 空闲时每 5 秒轮询，支持唤醒 | 为启用语义检索的账号建立记忆与情景索引，清理已撤销记忆的向量 |
| `MemoryReviewWorker` | 默认每 `5s` 领取，同账号连续输入静默合并 `30s`（最多等 4 个窗口），`1m` 维护补扫，单轮执行上限 `60s` | 后台审阅对话原话与偏好观察，归并、修正或物理清理个人记忆 |
| `SandboxRecoveryWorker` | 持久 `expiring` 领取（30 秒后可重领） | 在任务行锁复核后于事务外清理已过期临时工作区检查点与孤立远端沙箱 |

### 交接、重启与写入安全

以“核对第三章并改写标题”为例。HTTP 受理时，用户消息、任务和 `durable_pending` 标记在同一业务事务提交。若进程在提交后立即退出，下次启动会按会话补送。任务 ID 和预算周期组成受理键，框架已收到的输入会返回原回执。某个会话交接失败时，它后面的消息保留原顺序，其他会话可以继续。框架在 [V13](../backend-app/src/main/resources/db/migration/V13__agent_durable_runtime.sql) 创建的表中保存队列、执行权和检查点。

- **核对材料时进程退出。** Durable 负责 30 秒租约的续期和失效接管。每次接管只接受更高的 `durable_epoch`，并递增业务 `fence`，旧运行不能再提交。框架保留工作进度，[DurableCheckpoint](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/checkpoint/DurableCheckpoint.java) 仅恢复匹配任务和目标修订的原生状态。
- **标题修改等待确认。** 主回合保留在队首并释放执行权。用户确认后，业务事务写入标题和回执，原回合收到恢复信号，按工具调用 ID 使用已确认的结果。重复交接不会再次改标题。若写操作已开始却没有可确认的结果，任务会报告 `external_outcome_unknown`，禁止自动重放。可安全重读的查询和带幂等凭据的委派可以重试。
- **设备退出或预算耗尽。** [AgentRunGuard](../agent/src/main/java/com/donts/backend/agent/infrastructure/execution/task/AgentRunGuard.java) 每秒检查当前执行权、设备会话和剩余预算，触发取消后停止模型流。业务侧只在框架给出的有效期延长时同步运行记录。提交结果前再次核对执行权。

任务状态、提案、回执和会话事件在业务事务中通过账号、任务、目标修订与 `fence` 校验。模型调用、S3 上传和 MCP 网络访问在事务外执行。框架检查点独立提交。若业务结果已落库而框架尚未确认完成，接管时读取已有终态并完成框架提交，跳过模型和工具。

### 消息入口、队列与实时 SSE

`POST /api/v1/agent/conversations/{id}/messages` 为唯一对话与任务受理入口：

- `auto` / `new_task`：在同一数据库事务内写入用户消息并原子入队（返回 HTTP 200，`resolution = task_created`），事务提交后由 `CloudTaskHandoff` 交接给 Durable。成对传入 `replaceTaskId` 与 `replaceTaskRevision` 时由 `MybatisTaskReplaceStore` 在同一会话锁事务内完成最近一轮准入校验、`waiting_confirmation` 提案作废与 `fence` 递增、软标记 `superseded_by_task_id`、待回顾记忆与旧情景向量清理、首轮占位标题与 `auto_titled_task_id` 重置，并返回 `resolution = task_replaced` 与 `supersededTaskId`（单会话未替换上限 100、总任务行硬上限 300）。
- `status_query`：零副作用直接返回 `status_reply`。
- `steer` / `resume`：核验目标任务与 `goalRevision` 后推进修订或创建新预算轮次；同 `operationId` 指纹冲突返回 `409 operation_conflict`。
- 队列操作通过 `POST /api/v1/agent/tasks/{id}/queue-action`（`withdraw` 移除等待项、`apply` 将文字补入指定运行中任务）管理；运行中任务停止通过 `POST /api/v1/agent/tasks/{id}/cancel` 先置 `stopping`，框架确认停止后置 `cancelled`。

SSE 端点 `GET /api/v1/agent/conversations/{id}/events` 输出 `Cache-Control: no-cache, no-transform` 与 `X-Accel-Buffering: no`。`ConversationEvents` 在业务事务提交后通过进程内 `EventSignal` 通知已注册观察者（回滚不通知），客户端先读快照再按 `sequence` 续传。[事件控制器](../agent/src/main/java/com/donts/backend/agent/interfaces/http/conversation/AgentEventsController.java)按 `24s` 轮换连接（空闲等待 `15s` 发送心跳，无积压时首包立即写入 `heartbeat`），最多 `64` 个并发观察者；增量事件保留 `7` 天，越界或未来游标返回 `409 agent_resync_required`。

## 预算模型与超时分层

### 执行预算与部署硬上限

新任务或显式「继续任务」的新预算轮次在受理时冻结不可变策略快照（`agent_tasks.attributes.executionPolicies` 按 `budget_epoch` 取值，见 [TaskMapper](../agent/src/main/java/com/donts/backend/agent/infrastructure/persistence/task/TaskMapper.java)）。用户可通过 `GET/PUT /api/v1/agent/execution-settings` 在部署上限内调整个人默认额度；超出部署硬上限的字段会被裁剪并在响应的 `limitedFields` 中标出：

| 预算维度 | 个人默认额度（`ExecutionLimits.defaults`） | 部署默认硬上限（`ExecutionPolicyBounds`） | 配置键（`backend.agent.execution-bounds.*`） |
| --- | --- | --- | --- |
| 主动执行时间 | `3,600,000 ms`（1 小时） | `14,400,000 ms`（4 小时） | `active-millis` |
| 模型请求次数 | `128` | `512` | `model-requests` |
| 工具调用扣减 | `512` | `2,048` | `tool-calls` |
| 输出 Token 额度 | `1,048,576` | `4,194,304` | `output-tokens` |
| 单候选内容修复 | `16` | `16` | 代码固定 |
| 单目标累计修复 | `64` | `64` | 代码固定 |

预留与结算规则：

- 模型请求与工具调用在派发前持久预留；模型生成工具参数期间的 `preparing:<tool>` 仅作展示进度，不预留额度。
- 等待审批（`waiting_confirmation`）期间主运行释放租约。后台分工从首次预留模型请求计至结束，最长计至分工截止时间。并行区间与主运行重叠的部分只算一次，所有任务都在等待的时间不扣额度。例如主任务用了 10 秒，分工从第 5 秒执行到第 30 秒，合计消耗 30 秒。MCP 写入仍按单独的预留和退款计量。
- Gemini 协议在收到完整终态原始用量且口径一致时幂等结算（输出计入候选输出与 thinking）；Responses 协议在 SDK 归一化用量缺失原始字段或存在不确定性时保留整笔预留并标注来源，不以零冒充消耗。
- 思考增量（`thinking_delta`）按独立 `thinking_bytes` 预算跨恢复累计，单任务上限 `65,536` UTF-8 字节，超限仅停止记录后续思考，不中断任务。

### 超时与重试分层

| 环节 | 超时上限 | 关键行为与源码入口 |
| --- | --- | --- |
| 会话模型并发闸门等待 | `45s` | `SelectedTaskModel.MODEL_GATE_WAIT_TIMEOUT`，超时按受阻或子任务 `MODEL_GATE_TIMEOUT` 分类 |
| 单次模型调用 | `min(配置 requestTimeoutSeconds, 剩余 activeMillis)` | 默认 `180s`，官方客户端部署上界 `600s`；剩余主动时间不足 `30s` 不再派发；事件空闲默认 `90s`；Gemini 连接 `15s` / 写超时 `30s`（`AgentModelFactory`），`GeminiVisualFormatter` 在 `reasoningSummary=true` 时注入 `ThinkingConfig.includeThoughts(true)` 实时思考流保活；SDK `maxRetries=0`，`SelectedTaskModel` 仅在 `!emittedAnyChunk` 且遇 524/502/503/429/连接超时时以全新 `requestId` 最多指数退避重试 `2` 次（`2s`、`5s`） |
| 任务内 L2 自动压缩 | `90s` | `ContextCompactionMiddleware.COMPACTION_CALL_TIMEOUT`，单次摘要输出上限 `8,192` tokens |
| 手动会话压缩 | 闸门 `15s` + 调用 `min(72s, requestTimeoutSeconds)` | `AgentConversationCompactionSummarizer` |
| 派生子 Agent | `min(父剩余时间, clamp(requestTimeoutSeconds * 2, 300s, 600s))` | 从分工首次开始计时，[CloudSuperAgentHost](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/delegation/CloudSuperAgentHost.java) 每次接管复核剩余额度，单项最多 12 次模型请求 |
| 受控 MCP 写入 | 单次后台派发预留 `60s` | `ExternalActionWorker`，明确未派发才释放时间预留 |
| MCP 目录发现 | 整体 `15s` | 最多 `20` 页、`256` 工具、累计 `1 MiB`、单响应 `512 KiB` |
| 后台记忆归并 | 单轮 `60s` | `MemoryReviewWorker` |

模型流在零输出前遇到 HTTP `524`/`502`/`503`/`429` 或瞬态连接超时时，由 `SelectedTaskModel` 释放旧请求并以全新 `requestId` 与独立 Langfuse `GENERATION` Span 最多重试 2 次；一旦已发射任意有效分片即禁止自动重试（避免重复流输出）。超时或流中断时保留既有进度，且只要沙箱无致命故障仍热保活 `parkIdle`（3 分钟），方便用户点击「继续任务」秒级复用原沙箱。

## 工具目录、无状态文档直写与单跳审批

### 按任务限制工具和动作

任务受理时由 `CapabilityAdmission` 按账号实际配置冻结工具目录、审批角色、作品能力、MCP 范围与可用技能版本，后续恢复沿用同一快照，不隐式扩权。工具名、显示信息和准入校验分别由 `AgentToolNames`、`AgentToolCatalog` 和 `TaskToolCatalog` 维护。

[ModelToolCatalog](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/ModelToolCatalog.java) 在模型调用前给已准入的工具和嵌套字段固定顺序，减少不同进程生成的[请求前缀差异](features/agent-prompts.md#同一个任务为什么工具定义要保持稳定)。每轮只给模型发送当前可见的工具定义，保留字段约束与数组顺序。管理工具[按需加载](features/agent-prompts.md#管理工具怎样按需加载)，注册表与任务权限不随加载而变化。

`executionInputs.readOnly` 优先于 Bypass。准入时或收紧权限时，`CapabilitySnapshot` 只保留 `ReadOnlyPolicy` 允许的查询。[ToolActionSchema](../agent-core/src/main/java/com/donts/backend/agent/application/execution/tool/ToolActionSchema.java) 从允许的查询动作生成混合工具的只读参数表，`AgentScopeToolBridge` 发布该视图，`ToolDispatcher` 在执行前独立复核参数。只读限制随任务持久化，提案存储层再检查任务状态，记忆回顾也排除这些任务。以下目录描述普通任务。

- **核心工具（默认准入 13 个，定时触发任务移除 `manage_schedule` 后剩 12 个）**：
  - 文档读写：[`read_doc`](features/agent-prompts.md#从搜索结果读到一段正文)（默认概览，可按目录、章节、关键词、Markdown、大纲或单块读取）、`write_doc`（无状态一步建文）、`edit_doc`（6 种局部编辑原语 `replace_text`/`replace_block`/`insert_after`/`insert_before`/`delete_block`/`edit_table`）。
  - 知识与引用：`search`（按非空关键词检索文档、收集卡片和会话引用，返回 `handle` 及可用的 `sourceUrl`）、`read_ref`（按 `handle`/`captureId`/`documentId` 32 KiB 分页读取并透传 `sourceUrl`）。
  - `tool_search` 支持按名称或用途发现管理工具和已授权的外部工具。以上 5 个工具，加上 `tool_search`、`ask_user`、`delegate_tasks`，构成首轮可见的 8 个核心工具。
  - 按需加载的管理工具包括下列 4 个以及 `manage_schedule`。
    - `capture`：收集箱只读查询（`list`/`stats`/`get`/`list_tags`）与 11 项可逆写操作（`create`/`update`/`add_entry`/`update_entry`/`delete_entry`/`add_tag`/`remove_tag`/`trash`/`restore`/`promote`/`refresh_snapshot`）。
    - `manage_doc`：文档树/标签/双向链接/版本/回收站/附件只读查询（`tree`/`tags_list`/`doc_tags`/`links`/`versions`/`version_detail`/`attachments_list`/`trash_list`）与 11 项可逆写操作（`move`/`create_tag`/`rename_tag`/`set_tags`/`checkpoint`/`restore_version`/`favorite`/`trash`/`restore`/`attach_asset`/`detach_asset`）。
    - `manage_blog`：博客与分享只读查询（`list`/`get`/`tags_list`/`share_list`）、3 项可逆内部写操作（`unpublish`/`update_meta`/`share_revoke`）与 2 项高敏对外操作（`publish`/`share_create`，强制人工显式确认）。
    - `workspace`：工作区只读查询（`activity`/`navigation`/`preferences_get`/`skills_list`/`conversations_list`/`references_list`/`schedules_list`）与 2 项可逆写操作（`preferences_update`/`skill_save`）；`activity` 经由 `WorkspaceActivityPort` 与 `backend-app` 适配器解耦，严禁暴露认证/会话/凭据/审批模式切换。
  - `manage_schedule` 管理本会话的定时计划。
- **条件挂载（最多 11 个）**
  - `render_diagram`：仅账号配置 E2B 且 `AssetUploadApi` 可用时挂载；离线渲染 Mermaid / draw.io / HTML 并优先复用任务当前活跃沙箱，返回 `ImageDownscaler` 缩放预览图（长边 ≤ 1280px，≤ 150 KB）与永久私有资产 ID（不再作为写文强制前置闸门）。
  - 沙箱工作区（5 个，仅 `sandboxEnabled=true` 挂载）：`read_file`（自动识别图片并缩放为 `ImageBlock`，文本 16 KiB 分页）、`write_file`、`edit_file`、`execute`（保留输出的头 4 KiB 和尾 12 KiB，见[工具与代码如何组合](features/agent-prompts.md#在同一轮任务中使用工具和代码)）、`publish_output`。
  - 联网检索（2 个，仅账号配置 Tavily 挂载）：`web_search`、`web_fetch`（批量最多 3 URL，单份材料返回至多 32 KiB并冻结带 `sourceUrl` 的任务材料；已彻底下线 `tavily_crawl` 与异步 `tavily_research`）。
  - `load_skill`：仅 `snapshot.skills()` 非空时挂载；由 `SkillToolHandler` 一次返回 `SKILL.md` 与附带文件清单，沙箱任务同步经 R2 预签名 URL 拉取校验解压到 `/home/user/workspace/skills/<name>/` 并幂等落库 `agent_tasks.activated_skills`，路径访问兜底防并行竞态。
  - `memory`：仅账号开启个人记忆时准入，通过 `tool_search` 加载，按 `action`（`save`/`correct`/`forget`/`list`/`recall`）统一路由。
  - `mcp_call` 仅在账号存在活跃 MCP 连接或任务授权时挂载，此时 `tool_search` 也提供外部目录。

普通对话按实际操作记录交付。指定[交付清单](../../docs/agent-protocol.md#同一份调研两种不同的要求)时，恢复执行前会核对同任务、同目标的历史证据。只读模式下，混合工具从同一组动作规则生成查询参数和解码器，派发前再校验权限。

### 无状态 `DocumentAuthoringService` 与统一 `ALLOW` + `ToolSuspendException` 审批

Harness v3 彻底废除 `document_candidates` / `document_artifacts` 多步草稿状态机与 `PermissionBehavior.ASK` 双跳恢复，全量工具统一配置 `PermissionBehavior.ALLOW`，需要人工确认时在业务层完成编译校验与不可变提案落库后统一抛出 `ToolSuspendException("awaiting_approval")` 单跳挂起：

- **无状态文档直写与编辑（`DocumentAuthoringService`）**：`write_doc` / `edit_doc` 自动将 `[文字](dontsapp-material:<id>)` 替换为已核验材料 `sourceUrl`，引用已发布 `outputs/` 图片零沙箱直读 `WorkspaceOutputStore` 的 `assetId`，保留原生 `diagram` / `htmlEmbed` 节点，经 `CjkEmphasisNormalizer` + CommonMark 编译为 `schemaVersion=4` Tiptap JSON，校验新增 Mermaid（语法错误硬拒绝带行号，E2B 未配/不可用软降级带告警）与 `dontsapp-*` 扩展块；`edit_doc` 校验唯一匹配（多处命中零写入返回 `ambiguous_match`）与 `baseRevision` CAS（过期返回 `revision_conflict` + `currentRevision`）。固定工作流 `CaptureArticleWorkflow` 与 `ArticleDiagramWorkflow` 复用同一编译入口。
- **工具入参**  [DocumentOperationSchema](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/contentedit/DocumentOperationSchema.java) 按操作选择字段。替换时漏传 `newText` 会在预览前失败，删除匹配文字需要显式传 `""`。仅改标题时传 `title` 和 `operations: []`。涉及正文的插入必须指明前后锚点、父容器或文末，避免把拼错的锚点默认为追加。
- **审批模式分流**：账号默认审批模式由 `GET/PUT /api/v1/agent/approval-settings` 管理，单会话可通过 `PUT /api/v1/agent/conversations/{id}/approval-mode` 切换并广播 `approval_mode_changed` SSE，受理时冻结进 `CapabilitySnapshot.approvalMode`：

| 写入或交互类型 | `default` 模式（单跳 `ToolSuspendException`） | `bypass` 免审批模式 |
| --- | --- | --- |
| 文档新建 / 编辑（`write_doc`、`edit_doc`） | 冻结不可变 `document_create` / `document_edit` 提案后抛 `ToolSuspendException` 挂起，等待用户确认 | 单事务调用 `ApprovalService.createAutoApprovedCreate/Edit` 自动落库，标记 `auto_approved=true` 并直接返回 `{status:"applied", documentId, revision, ...}`；仍严格执行 `baseRevision` CAS，冲突零写入 |
| 通用系统可逆写操作（`capture`、`manage_doc`、`workspace` 及 `manage_blog` 撤回/元信息/撤销分享） | 冻结 `system_action` 提案并抛 `ToolSuspendException` 挂起，经 `SystemActionExecutorRegistry` 确认后原子落库 | 单事务调用 `ApprovalService.createAutoApprovedSystemAction` 自动执行落库，标记 `auto_approved=true` 并返回权威 `OperationReceipt` |
| 高敏对外系统操作（`manage_blog` 的 `publish` 与 `share_create`） | 冻结 `system_action` 提案（`riskLevel=high`、`requiresExplicitApproval=true`）并挂起等待确认 | **保持挂起**，`ProposalDecisions.createAutoApprovedSystemAction` 服务端硬校验拒绝自动批准，永不绕过人工确认 |
| 受控 MCP 写操作（`mcp_call(mode="action")`） | 冻结 `mcp_action` 提案并挂起，确认后入队后台执行 | 标记 `auto_approved=true` 并挂起交由任务切换事务自动入队 `agent_external_operations`，由 `ExternalActionWorker` 执行 |
| 向用户提问（`ask_user`）与 MCP 权限申请（`mcp_call(mode="request_access")`） | 抛 `ToolSuspendException` 挂起等待用户回复或授权 | **保持挂起**，永不绕过人工决定 |

例如，用户在 Web 发起文档修改，随后在 Flutter 确认。服务端恢复时，按账号、任务、目标修订和断点里的工具调用 ID 找回回执。模型收到最终修订号和 `approvalHistory`，其中 `waiting_confirmation` 对应提案创建时间，`user_confirmed` 对应确认事务记录的时间。提案标记为已应用却缺少正式回执时，恢复会报冲突，避免误报写入成功。保存后如需复读，使用写入回执里的新句柄。旧句柄仍绑定原修订，用它读取新版会收到 `revision_conflict`。长文分段编辑时，恢复只取断点对应的调用，最终交付核对会覆盖当前目标的全部分段回执。

切换会话审批模式不会改写审批经过。Bypass 直写会立即返回结果。若恢复时读到自动批准的文档提案，审批经过仅含 `auto_approved`。收集操作还可能使用设备授权，模型收到的收集回执不附加文档审批经过。

改前恢复与回合级沙箱检查点：每次自动或人工确认的文档编辑均记录 `baseRevision` 与新 `revision`，支持通过 `POST /api/v1/documents/{id}/versions/{revision}/restore` 一键恢复。沙箱检查点不再在每次 `write_file`/`edit_file`/`execute` 逐次全量上传，而在 `TaskExecutionMiddleware.onActing` 的沙箱写/执行批次 `doOnComplete` 统一执行 1 次基于内容指纹的增量 Checkpoint 并同步 `outputs/`，任务暂停或结束时由 `SandboxExecution.finish` 收口。

## 上下文与跨任务状态

### 工具输出和摘要

优先在工具返回时限制输出量，减少反复修改已有输入。文本读取默认 16 KiB，材料和网页片段上限为 32 KiB，命令结果保留开头 4 KiB 和结尾 12 KiB。内联图片超过 16 张时会批量缩减至最近 4 张。

- [ContextCompactionMiddleware](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/context/ContextCompactionMiddleware.java) 在主模型请求前估算输入。超过有效窗口的 80% 时尝试摘要较早轮次，保留完整的工具调用与结果配对。上游在可见输出前报告超窗时最多再做一次应急压缩重试。
- [ConversationCompactionService](../agent/src/main/java/com/donts/backend/agent/application/conversation/ConversationCompactionService.java) 处理手动 `/compact`。会话空闲时生成摘要，提交前再确认历史没有变化。原始消息保留，后续请求从最近锚点加载摘要和较新的对话。

窗口计算、执行项、图片占位和表盘统计见[上下文压缩](../../docs/designs/agent-context-compaction.md)。

### 派生子 Agent

例如用户要求核对第三章的两处引用。主任务通过 [DelegateTasksTool](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/delegation/DelegateTasksTool.java) 派发两项只读核对，立即收到按输入顺序排列的受理回执。此时可以先回复用户，分工会在后台继续。每批允许 1 到 3 项，同一目标修订累计最多 9 项。

[SuperAgentJobs](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/superagent/SuperAgentJobs.java) 使用 AgentScope 的 Router 和异步子 Agent 启动独立 Job。[V14](../backend-app/src/main/resources/db/migration/V14__agent_background_jobs.sql) 在业务记录上保存派发和 Job 标识，重启后可以按原操作继续交接。每项只读取自己的说明和上下文。云端工具仅限 `search`、`read_doc`、`read_ref`，还要与父任务冻结权限求交，并排除要求额外确认的工具。执行绑定原设备会话、目标修订和预算周期，给主回答预留额度。

- **跟进进度。** 主会话快照和 SSE 展示摘要。通过 `GET /api/v1/agent/tasks/{id}/delegated/{childId}?afterStep=` 读取增量步骤。超过 4,000 字的内容按详情中的截断标记和全文引用核对。
- **追加或停止。** 在同一子任务路径上调用 `POST …/steer`，传入 UUID 格式的 `operationId` 和 1 到 4,096 个字符的非空 `content`。相同操作和原文重试只追加一次，已完成的分工拒绝新指令。`POST …/cancel` 只停止指定分工，已发请求仍可结算原预留。
- **停止整个任务。** 主答复完成后，如果仍有分工在运行或完成通知尚未执行，`POST /api/v1/agent/tasks/{id}/cancel` 会保留已交付的答复，停止其余分工并阻止旧通知继续修改正文。所有结果都已处理完时，重复取消不会改变已完成的状态。
- **接续原任务。** 两项核对都结束后，[BackgroundCompletionDelivery](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/durable/cloud/BackgroundCompletionDelivery.java) 检查账号、设备、目标修订和预算周期，将尚未消费的结果按序合并。若用户已发来下一个问题，它会先进入主线程。全部失败或取消、原任务被替换、目标变更或设备失效都不会启动旧任务。
- **完成修改。** 若原要求还包括改写标题，主循环可继续读取、编辑、再委派并走原审批流程。确认一次就只提交一次修改。原任务 ID、授权和预算不变。[V16](../backend-app/src/main/resources/db/migration/V16__agent_background_resume.sql) 记录已接纳的分工组，重复通知不会多开一轮。上一次主答复按原完成时间保存为同一任务的 `assistant` 消息，`kind` 为 `background_reply`。同一条 `message` 事件同时携带这条答复与最新的 `task`，从 `wakeStartedAt` 开始展示新一轮进度和审批，没有额外的用户消息。

### 分层记忆、定时任务与分支对话

- **分层记忆**：工作记忆取当前会话冻结窗口；情景记忆基于 PostgreSQL 终态任务与交付检索；待审核、已生效和已撤销的偏好分别对应 `agent_memories.status` 的 `pending`、`active` 和 `revoked`，通过统一 `memory` 工具（`MemoryToolHandler`）操作，每次模型调用按账号与范围临时装入有界偏好，不写框架持久副本。`MemoryReviewWorker` 按静默窗口后台归并并支持用户手工修改保护，详见 [分层记忆设计](../../docs/designs/agent-layered-memory.md)。
- **原会话定时任务**：主 Agent 通过 `manage_schedule` 创建单次或五段 cron 计划（带 IANA 时区），客户端可经会话或账号级接口分页查看与 CAS 修改。`AgentSchedulePoller` 通过数据库锁幂等领取到期项，绑定创建/恢复时的设备会话；到期任务按执行当时的模型、预算与审批模式运行，不继承创建任务的临时收集授权或 MCP 快照，且定时触发的任务禁止再建新计划。
- **分支对话**：`POST /api/v1/agent/conversations/{id}/forks` 按幂等 `operationId` 与消息锚点冻结截至该位置的可见文字到新会话的 `agent_fork_messages`（保留 `message_kind` 以继承压缩分割边界），源会话的提案、收集授权与任务回执不跨越到分支。

## 经审批的外部服务操作

受控远程工具由 `ToolSearch`（`tool_search`）与 `McpCallToolHandler`（`mcp_call`）统一承载，所有远端写入与查询均受服务端业务 ACL 约束（远端 `readOnlyHint` 仅作提示，不授予只读权限）：

1. 任务通过 `tool_search({"query":"list_issues","kind":"read"})` 等调用 查看账号活跃连接并按意图获取已授权只读/写入工具原生参数 Schema；缺少范围时经 `mcp_call(mode="request_access")` 抛 `ToolSuspendException` 挂起等待用户选择连接与业务范围（GitHub 按批准仓库校验，自定义服务器按连接校验）。
2. `mcp_call(mode="action")` 冻结端点、工具契约、完整原生参数及防篡改摘要并抛 `ToolSuspendException` 挂起；`default` 模式需人工确认，`bypass` 模式自动标记并在任务进入 `WAITING_CONFIRMATION` 时同事务入队 `agent_external_operations`。
3. `ExternalActionWorker` 领取租约后在确认、领取与实际 HTTP 派发边界逐次复核账号、设备会话、连接状态与授权范围；发送前预留 1 次工具调用与最多 `60s` 主动时间。
4. 响应丢失、工具报错或运行中断均保留 `unknown` 状态，绝不自动重派写请求，由用户在远端核实。GitHub `issue_write` 缺失标准资源链接时，仅将匹配已批准仓库与目标的真实返回 URL 映射为可打开链接。

## MCP部署配置与密钥

内置 GitHub 连接指向官方托管 MCP 服务；自定义连接支持公开 HTTPS Streamable HTTP（或显式配置 SSE）端点，底层经 `PinnedMcpHttpClient` / `BoundedMcpHttpClient` 固定解析后的公开 IP、验证原域名证书并禁止自动重定向（支持走账号出站代理）。部署也可在 `backend.agent.mcp.profiles` 中预置固定端点与 `read-tools` / `write-tools` 白名单。

| 环境变量 / 配置项 | 说明 |
| --- | --- |
| `BACKEND_AGENT_MCP_MASTER_KEY_V1` | Base64 32 字节加密主密钥（对应 `backend.agent.mcp.master-keys.v1`），默认回退 `BACKEND_AGENT_CREDENTIAL_MASTER_KEY`；轮换时通过 `backend.agent.mcp.master-keys.<ver>` 保留旧版本 |
| `BACKEND_AGENT_MCP_OAUTH_CALLBACK_URL` | 公网可访问的 OAuth 回调地址（`backend.agent.mcp.oauth.callback-url`） |
| `BACKEND_AGENT_MCP_GITHUB_CLIENT_ID` / `SECRET` | GitHub OAuth App 凭据（未配置时可使用个人访问令牌接入） |
| `BACKEND_AGENT_MCP_GITHUB_OAUTH_SCOPES` | GitHub OAuth 权限范围，默认 `public_repo` |

OAuth 使用一次性 `state`（`agent_mcp_connections.oauth_state` 与 `oauth_state_hash`）、PKCE S256 与短时回调，支持供应商签发的 refresh token，详见 [连接与授权设计](../../docs/designs/agent-mcp-connections.md)。

## 应用配置项、出站代理与持久化表结构

### 服务端配置项汇总

模型端点、模型名、API Key，以及 Tavily、E2B（含模板 ID）与出站代理（`outbound_proxy`）均在应用内按账号加密配置，不读取旧部署环境变量（详见 [个人模型服务设置](features/model-settings.md) 与 [工具服务设置](features/tool-service-settings.md)）。部署层面仅管理以下基础设施密钥与运行边界：

| 环境变量 / 属性键 | 默认值 | 含义 |
| --- | --- | --- |
| `BACKEND_AGENT_CREDENTIAL_MASTER_KEY` | 无（配置个人密钥必填） | Base64 32 字节 AES-256-GCM 主密钥，加密账号模型与工具服务 Key（按 AAD 命名空间隔离），须跨部署保留 |
| `BACKEND_AGENT_SANDBOX_STATE_MASTER_KEY` | 空（启用 E2B 必填） | 独立 32 字节主密钥，加密 E2B 沙箱运行状态，不得复用模型密钥 |
| `BACKEND_AGENT_ALLOW_LOOPBACK_HTTP` | `false` | 仅受控测试允许字面量 `127.0.0.1` / `[::1]` 的 HTTP 模型地址 |
| `backend.agent.worker-enabled` | `true` | 控制 Durable 与 Agent 后台服务启停，生产保持开启，仅特定测试显式关闭 |
| `backend.agent.execution-bounds.*` | 见上表 | 部署者可下调的 `active-millis` / `model-requests` / `tool-calls` / `output-tokens` 硬上限 |
| `backend.agent.memory-review.*` | `poll-delay=5s`, `quiet-period=30s`, `maintenance-interval=1m` | 后台分层记忆审阅轮询与静默窗口参数（`quiet-period` 上限 `5m`） |
| `backend.agent.skills.allow-loopback-http` | `false` | 仅集成测试允许从回环 HTTP 导入技能 URL |
| `LANGFUSE_BASE_URL` / `LANGFUSE_PUBLIC_KEY` / `LANGFUSE_SECRET_KEY` | 空（未配全即关闭） | 可选 Langfuse Cloud OTLP/HTTP（`/api/public/otel/v1/traces`，`x-langfuse-ingestion-version: 4`）全链路追踪配置，亦支持 `BACKEND_AGENT_LANGFUSE_*` 与 `LANGFUSE_TRACING_ENVIRONMENT` / `BACKEND_AGENT_LANGFUSE_ENABLED`；独立 `OpenTelemetrySdk` 异步直连上报主/子 Agent 与全部后台模型调用，非法或异常自动降级为 `no-op` 不阻断业务，凭据不进入 Span 与日志 |

### 出站代理路由（`OutboundProxyResolver`）

当账号在工具服务设置中启用 `outbound_proxy`（配合 `ops/cf-proxy` Cloudflare Worker）时，`common.net.OutboundProxyConfig` 提供两条受控出站路径：

- **通用 API 中继（`/proxy?url=...`，鉴权头 `X-Proxy-Authorization: Bearer <token>`）**：用于按服务商显式启用代理的 **Gemini** 模型传输（`AgentModelFactory` 受控 OkHttp 拦截器）、**Tavily** 联网工具（`TavilyClient`）、远程 **MCP** 连接（`McpGateway`），以及 **E2B** 沙箱控制面与会话传输（`E2bControlClient` / `E2bRuntime` 的 `E2bProxyRelayInterceptor`）。
- **只读网页抓取（`/fetch?url=...`，鉴权头 `Authorization: Bearer <token>`）**：用于技能 URL 导入（`AgentSkills`）与收集模块安全抓取（`SafeWebFetcher`）。
- **直连说明**：OpenAI Responses 协议沿用官方 `OpenAIResponsesChatModel` 公开 Builder 默认传输（`ADR 0014`），固定 `store=false`，不经过此出站代理。

### 按问题找持久化记录

数据库从 [V1 基线](../backend-app/src/main/resources/db/migration/V1__initial_schema.sql)开始，之后依次应用[增量迁移](../backend-app/src/main/resources/db/migration/)。例如替换消息用到的 `superseded_by_task_id` 来自 V4。下面列出排查时常用的表，完整字段以迁移和 [Mapper](../agent/src/main/java/com/donts/backend/agent/infrastructure/persistence/) 为准。

| 问题 | 主要记录 |
| --- | --- |
| 发送后看不到这轮对话 | `agent_conversations`、`agent_conversation_messages`、`agent_tasks`、`agent_idempotency_operations` |
| 收不到进度，或恢复后出现重复内容 | `agent_events`、`agent_stream_messages`、`agent_execution_items`、`agent_execution_results` |
| 任务是否已交接，重启后从哪里继续 | `agent_tasks.durable_pending`、`agent_tasks.durable_epoch`、`agent_tasks.wake_id`、`agent_runs`、`durable_records`、`durable_parts`、`durable_work` |
| 工具、模型调用和子任务用了多少预算 | `agent_model_calls`、`agent_tool_calls`、`agent_delegated_tasks`，结合任务的 `budget_epoch` 查看 |
| 正在等谁审批，写入有没有完成 | `agent_proposals`、`agent_external_operations`、`agent_task_deliveries` |
| 回答用了哪些材料 | `agent_task_materials`、`agent_task_material_reads`、`agent_conversation_document_reads`、`agent_conversation_references` |
| 本次使用了哪版配置 | `agent_account_settings`、`agent_model_profiles`、`agent_model_profile_versions`、`agent_model_providers`、`agent_model_provider_versions`、`agent_tool_service_versions` |
| 任务能使用哪些外部服务 | `agent_mcp_connections`、`agent_mcp_business_grants`、`agent_task_mcp_business_access` |
| 文件从哪里来，旧版是否还在 | `agent_sandbox_runs`、`agent_workspace_checkpoints`、`agent_workspace_outputs`、`agent_workspace_output_versions`、`agent_skills` |
| 为什么跨会话想起某条信息 | `agent_memories`、`agent_memory_reviews`、`agent_memory_embeddings`、`agent_episode_embeddings` |
| 对话接续的起点在哪里 | `agent_fork_messages`、`agent_conversation_compactions`、`agent_schedules` 及其触发的普通任务 |

## 验证入口

从 `backend/` 目录执行。完整验收的构建前提、场景清单与隔离要求见[测试与可测性](testing.md)。

```bash
./mvnw -pl agent -am test
python3 scripts/test_agent.py --client-root "$(cd .. && pwd)" --scenario conversation
python3 scripts/test_agent.py --client-root "$(cd .. && pwd)" --scenario delivery
```

所有数据库验收均创建本次专用 PostgreSQL / Redis / S3 并显式注入 `TEST_DATABASE_URL`，不读取日常 `.env` 或生产凭据。
