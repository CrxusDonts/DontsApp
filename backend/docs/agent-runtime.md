# Agent 在 Java 后端怎样运行

[后端文档](README.md) / [一次改稿的源码导读](../../docs/internal-agent.md) / [前后端通信图解](../../docs/agent-protocol.md) / [接口与事件](../../docs/agent-runtime.md)

用户让助手核对采摘、装箱和冷藏三份记录，再保存一篇《青梅采后流转记录》。首答已经显示 `completed`，分工仍在读原文，知识库也还没有新文章。怎样判断任务走到了哪一步？

先看**消息受理回执**里的 `taskId`，再查这项任务的分工状态和待审提案。只有**写入回执**里的文章 ID 和修订号能说明哪一版已经保存。下面沿着[三份记录的例子](../../docs/designs/agent-subagents.md)追踪这几步。

## 执行端与共享模块

一段对话固定在创建它的执行端。云端 [agent 模块](../agent/src/main/java/com/donts/backend/agent/)在 Java 25 与 Spring Boot 应用中运行，与知识库、收集和博客通过业务接口协作。Mac 本机由随应用运行的 JVM 和 [LocalHost](../agent-local/src/main/java/com/donts/backend/agent/local/LocalHost.java) 接收私有管道请求。两端共用 [Agent Core](designs/agent-core.md)，分别保管工作区授权和业务记录。模型供应商凭据只由服务端解析。

| 同一个问题 | 云端 | Mac 本机 |
| --- | --- | --- |
| 三份记录在哪里 | 账号有权读取的知识库、收集或会话引用 | 原 Mac 上用户授权的项目目录 |
| 哪一端能写入 | 主任务可向知识库提交新建或编辑提案 | 具备编辑权限的主任务可申请创建或修改文件 |
| 进度如何返回 | HTTP 快照与 SSE，其他已登录客户端可打开同一对话 | 本机管道事件与 SQLite 历史，重开对话时在原账号下恢复 |
| 中断后从哪里继续 | PostgreSQL 业务记录和 Durable 的 `PostgresBackend` | 账号的 `agent.db` 保存业务记录，按会话隔离的 `LocalBackend` 保存 Durable 检查点 |

本机的主任务、分工和摘要都通过[账号推理接口](designs/agent-core.md#本机执行怎样请求模型)请求模型。服务端只负责这一次生成。本机继续管理历史、工具、预算和审批。项目授权、模型恢复和存储边界见[本机数据库和执行检查点](designs/agent-core.md#本机数据库和执行检查点)。

## 模块结构与 AgentScope 2.1.0-beta2 接入

云端的 `interfaces` 接收 HTTP 和事件请求，`application` 组织用例，`domain` 定义业务状态与限制，`infrastructure` 连接框架、数据库和外部服务。[Maven 配置](../pom.xml)固定 AgentScope Java 测试版 `2.1.0-beta2`。升级时需要一起验证模型传输、工具调用、挂起恢复和后台作业。

| 从哪里开始读 | 这一层做什么 |
| --- | --- |
| [ConversationMessageService](../agent/src/main/java/com/donts/backend/agent/application/conversation/cloud/ConversationMessageService.java) · [CapabilityAdmission](../agent/src/main/java/com/donts/backend/agent/application/capability/cloud/CapabilityAdmission.java) | 校验操作号、归属和输入，冻结本次任务的能力，原子保存用户消息与排队任务。 |
| [CloudTaskHandoff](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/durable/cloud/CloudTaskHandoff.java) · [CloudTaskAdapter](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/durable/cloud/CloudTaskAdapter.java) | 将已提交的输入交给 Durable。取得执行权后，按原会话、目标修订与预算周期绑定运行。 |
| [MainTurnHarness](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/durable/MainTurnHarness.java) · [MainTurn](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/durable/MainTurn.java) | 两端注册主回合和后台 Job。每次取得租约后，按当前操作恢复检查点。宿主先写业务回执，核心再提交等待或终态。 |
| [AgentWorker](../agent/src/main/java/com/donts/backend/agent/infrastructure/execution/task/AgentWorker.java) · [TaskRunner](../agent/src/main/java/com/donts/backend/agent/application/execution/cloud/TaskRunner.java) | 准备历史与工作材料。普通任务进入模型循环，收集整理和文章改图走各自的固定工作流。 |
| [AgentScopeEngine](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/cloud/AgentScopeEngine.java) · [LocalEngine](../agent-local/src/main/java/com/donts/backend/agent/local/LocalEngine.java) | 宿主提供这轮可访问的材料、模型、工具和审批记录，云端还可提供已授权的沙箱。 |
| [AgentRuntime](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/AgentRuntime.java) · [AgentScopeLoop](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/AgentScopeLoop.java) | 核验租约与能力快照，恢复框架上下文，处理模型流、工具结果、审批暂停、后台接续和交付检查。 |
| [DocumentAuthoringService](../agent/src/main/java/com/donts/backend/agent/application/content/DocumentAuthoringService.java) · [ProposalDecisions](../agent/src/main/java/com/donts/backend/agent/application/approval/ProposalDecisions.java) · [TaskDelivery](../agent/src/main/java/com/donts/backend/agent/application/execution/cloud/TaskDelivery.java) | 云端生成待审稿，按用户决定提交或拒绝，核对写入、引用与交付记录后再结束任务。 |

### 工具如何进入模型循环

[AgentEngineConfiguration](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/cloud/AgentEngineConfiguration.java) 在启动时组装持久化端口、模型工厂和工具依赖。`CloudTools` 持有可复用的工具实现。`AgentScopeEngine` 每轮只绑定当前任务的材料、模型访问、沙箱、审批和交付检查。会话授权、目录句柄和模型请求状态不会进入这些共享实例。

1. 宿主通过 [RunBindings](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/RunBindings.java) 提供本轮上下文、工具与审批处理。两端使用同一个账号模型目录。供应商凭据仅在服务端解析，本机由 Flutter 通过[认证模型流](designs/agent-core.md#本机执行怎样请求模型)请求生成。共享运行入口见[在 Java 宿主中执行一轮](designs/agent-core.md#在-java-宿主中执行一轮)。
2. [LeaseStream](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/LeaseStream.java) 让宿主向 [RunToolRegistry](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/RunToolRegistry.java) 注册工具，拒绝越权注册和同名覆盖。云端的 [CloudTools](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/cloud/CloudTools.java) 同时接入应用层工具和 [DocumentAuthoringTools](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/contentedit/DocumentAuthoringTools.java) 等框架原生工具。
3. 无论是否使用沙箱，均由 [HarnessFactory](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/HarnessFactory.java) 构建主任务的 `HarnessAgent`。它先比对业务工具与能力快照，再核验框架补入文件工具后的完整目录。云端沙箱提供文件环境、路径校验和同步回调，本机工具不能借此取得云端能力。
4. [AgentScopeToolBridge](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/cloud/AgentScopeToolBridge.java) 把应用层调用送往 [ToolDispatcher](../agent/src/main/java/com/donts/backend/agent/application/execution/cloud/tool/ToolDispatcher.java)。[TaskExecutionMiddleware](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/TaskExecutionMiddleware.java) 在执行前检查权限，按分发器已接管的工具名划分计费和追踪职责，避免一次调用扣两次额度。

模型提出写入文章的请求后，主循环可能因等待决定而挂起。恢复时，[ApprovalResumption](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/approval/ApprovalResumption.java) 先查业务回执，按原工具调用号向检查点提交结果。实际写入只在审批处理路径执行。若外部操作已经发出却没有确定结果，保留 `external_outcome_unknown` 供用户核对，不再经分派器重试或重复计费。

### 依赖与运行资源

- **模型与序列化**。OpenAI Responses 和 Gemini 的官方 SDK 只随 `agent` 部署。`agent-core` 定义模型流和回执，`agent-local` 通过已登录的客户端发起请求。框架和部分 SDK 使用 Jackson 2，产品 HTTP 与 JSONB 通过 `common.json.JsonUtils` 使用 Jackson 3。依赖边界见[运行依赖](dependencies.md)。
- **提示词**。从[主提示词](../agent-core/src/main/resources/agent-prompts/core.md)进入[资源目录](../agent-core/src/main/resources/agent-prompts/)，核对能力片段、交付检查和固定工作流。[提示词维护与验证](features/agent-prompts.md)说明加载顺序和验证入口。
- **云端追踪**。可选的 Langfuse 使用独立 `OpenTelemetrySdk`。主循环、自动压缩、子任务、固定工作流和后台模型调用各有追踪记录。核对并行工具耗时看对应调用号的 `dontsapp.tool.actual_duration_ms`。正常审批挂起标为 `awaiting_approval`，追踪不可用时业务仍可运行。[服务配置](../backend-app/src/main/resources/application.yaml)关闭框架、MCP 与 HTTP 原始报文日志，避免记录敏感参数。

## 后台调度、租约、并发与数据库事务

### 后台 Worker 与并发槽位

[CloudRuntimeConfiguration](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/durable/cloud/CloudRuntimeConfiguration.java) 将主任务和后台分工注册到同一个 `DurableRuntime`，使用 `PostgresBackend`。账号与对话 ID 共同确定框架会话。同一会话的 `main` 线程串行处理用户任务与后台接续，独立 Job 可以并行读取资料。云端每进程共享 8 个框架执行槽。模型请求另受并发限制。

[CloudRuntimeLifecycle](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/durable/cloud/CloudRuntimeLifecycle.java) 在业务提交后唤醒交接，每轮间隔一秒补送未确认的输入并检查到期提案。停机时最多等待 15 秒让正在执行的回合结束。框架负责领取、续租和中断后的接管，以下组件各自处理专门的业务工作。

| 云端组件 | 何时运行 | 负责什么 |
| --- | --- | --- |
| [ExternalActionWorker](../agent/src/main/java/com/donts/backend/agent/infrastructure/execution/externalaction/ExternalActionWorker.java) | 每 500 毫秒检查一次，每进程最多 2 项 | 领取已批准或自动获准的 MCP 外部操作，复核授权后派发 |
| [AgentSchedulePoller](../agent/src/main/java/com/donts/backend/agent/infrastructure/execution/schedule/AgentSchedulePoller.java) | 每轮间隔 1 秒 | 领取到期计划，向原会话提交任务并推进计划 |
| [MemoryEmbeddingWorker](../agent/src/main/java/com/donts/backend/agent/infrastructure/execution/embedding/MemoryEmbeddingWorker.java) | 可主动唤醒，空闲间隔 5 秒 | 为同时开启个人记忆和语义检索的账号更新偏好与情景索引，清理撤销项 |
| [MemoryReviewWorker](../agent/src/main/java/com/donts/backend/agent/infrastructure/execution/memory/MemoryReviewWorker.java) | 默认每 5 秒检查，连续输入先等待 30 秒静默窗口 | 审阅偏好、归并重复记忆并维护记录 |
| [SandboxRecoveryWorker](../agent/src/main/java/com/donts/backend/agent/infrastructure/execution/sandbox/SandboxRecoveryWorker.java) | 每轮间隔 2 秒 | 回收过期运行和临时工作区检查点，保留已发布作品 |

本机由 [LocalSession](../agent-local/src/main/java/com/donts/backend/agent/local/LocalSession.java) 持有会话的 Durable 运行环境。[LocalHost](../agent-local/src/main/java/com/donts/backend/agent/local/LocalHost.java) 同时允许四段会话执行。尚缺模型或连接授权的冷会话不占名额。审批已交回执行权且没有活跃分工时，也会让出名额。用户做决定时重新检查名额。取消与读取仍可用。

### 交接、重启与写入安全

**云端先记下已受理的请求。** 例如青梅任务的用户消息、任务和 `durable_pending` 标记在同一个业务事务里提交。进程若在交给框架之前退出，重启后会补交。普通回合用任务 ID 和预算周期组成受理号。框架已经接收过的相同输入会返回原回执。某个会话的交接失败时，该会话后续输入保留原顺序，其他会话继续。

**执行权有明确的有效期。** [TaskLeaseCoordinator](../agent/src/main/java/com/donts/backend/agent/infrastructure/persistence/task/TaskLeaseCoordinator.java) 将框架授予的执行权与产品任务绑定。云端租约为 30 秒，框架续租时业务记录沿用新的有效期。接管要求更高的 `durable_epoch`，同时递增业务写入校验号 `fence`，旧运行无法提交结果。[AgentRunGuard](../agent/src/main/java/com/donts/backend/agent/infrastructure/execution/task/AgentRunGuard.java) 每秒复查执行权、设备会话和剩余预算。任务结束前再核验一次。

**恢复时先查业务记录。** 两端通过 [DurableTurns](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/durable/DurableTurns.java) 受理回合、发送决定通知或取消。[MainTurn](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/durable/MainTurn.java) 负责提交检查点对应的业务结果。[DurableCheckpoint](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/checkpoint/DurableCheckpoint.java) 只恢复同一任务、同一目标修订的框架状态。模型请求、对象存储上传和远程工具调用都在业务事务外进行，框架检查点单独提交。

**框架要求结束时，先结束业务。** 例如云端已生成一份提案，但尚未交还租约就发生故障。允许恢复时，仍可挂回原审批。若框架已停止重试，云端只能为收尾重领待批任务，作废未执行的提案并记下受阻原因。已经发出却没有可靠回执的操作标为待核实。业务写入若被租约校验拒绝，本次执行者不能替框架确认结束。可对照[强制收尾测试](../agent/src/test/java/com/donts/backend/agent/infrastructure/engine/durable/cloud/CloudTaskAdapterTest.java)和[PostgreSQL 任务测试](../backend-app/src/test/java/com/donts/backend/integration/AgentQueueSignalIT.java)。

| 哪一步中断 | 接管后怎么判断 |
| --- | --- |
| 查询材料时 | 已确认的进度从检查点继续。安全查询可重新读取，分工交接沿用原调用号。 |
| 文章等待确认时 | 主回合留在队首并交还执行权。恢复后仍需等待用户决定。确认事务已提交时，按原调用号取回写入回执。 |
| 命令或外部写入已经开始，缺少可靠结果 | 先核对原操作。云端报告 `external_outcome_unknown`，禁止自动重发。 |
| 业务结果已落库，框架尚未确认结束 | 读取已记录的终态，补做框架确认，跳过模型和工具。 |

### 消息入口、队列与实时 SSE

云端通过 `POST /api/v1/agent/conversations/{id}/messages` 受理消息。客户端原样重试时复用 `operationId`。同一操作号换了内容，会收到 `409 operation_conflict`。

| 用户意图 | 云端处理 |
| --- | --- |
| `auto` 或 `new_task` | 返回 HTTP 200 和 `task_created`，同会话已有任务时按顺序排队。 |
| 修改最近一次消息 | 同时提交 `replaceTaskId` 与 `replaceTaskRevision`。[替换事务](../agent/src/main/java/com/donts/backend/agent/infrastructure/persistence/task/MybatisTaskReplaceStore.java) 核验最近一轮、作废未决提案并标记旧任务。成功返回 `task_replaced` 和 `supersededTaskId`，已经提交的业务修改仍有效。详见[替换条件](../../docs/agent-runtime.md#修改最近一次消息)。 |
| `status_query` | 返回 `status_reply`，无需启动模型或创建执行任务。 |
| `steer` | 对指定任务补充目标，核验并推进 `goalRevision`，沿用已有预算。 |
| `resume` | 仅允许继续的受阻任务可以显式恢复。保留已有进度和回执，开启新的预算周期。 |

`POST /api/v1/agent/tasks/{id}/queue-action` 支持 `withdraw` 移出等待项，或用 `apply` 将文字补入指定运行中任务。`POST /api/v1/agent/tasks/{id}/cancel` 请求停止运行中的任务，状态先变为 `stopping`，确认停止后为 `cancelled`。关闭页面只会断开监听。

客户端先读快照，再从 `sequence` 续读 `GET /api/v1/agent/conversations/{id}/events`。[ConversationEvents](../agent/src/main/java/com/donts/backend/agent/infrastructure/persistence/conversation/ConversationEvents.java) 只在事务提交后通知观察者。[事件控制器](../agent/src/main/java/com/donts/backend/agent/interfaces/http/conversation/AgentEventsController.java) 禁用缓存转换和代理缓冲，每进程最多 64 个观察者。连接约 24 秒轮换，无积压时先发心跳，空闲约 15 秒再发。`message_delta` 事件保留 7 天。收到 `409 agent_resync_required` 时重新加载快照和游标。事件合并示例见[前后端通信图解](../../docs/agent-protocol.md)。

## 预算模型与超时分层

### 执行预算与部署硬上限

云端新任务和显式继续任务在受理时冻结当期策略。按 `budget_epoch` 可在 `agent_tasks.attributes.executionPolicies` 找到对应配置。通过 `GET /api/v1/agent/execution-settings` 查看个人默认额度和 `limitedFields`，用同一路径的 `PUT` 在部署范围内修改。

| 预算维度 | [个人默认额度](../agent-core/src/main/java/com/donts/backend/agent/domain/task/model/ExecutionLimits.java) | [部署默认硬上限](../agent/src/main/java/com/donts/backend/agent/application/task/cloud/ExecutionPolicyBounds.java) | `backend.agent.execution-bounds.*` |
| --- | --- | --- | --- |
| 主动执行时间 | 1 小时 | 4 小时 | `active-millis` |
| 模型请求次数 | 128 | 512 | `model-requests` |
| 工具调用次数 | 512 | 2,048 | `tool-calls` |
| 输出 token | 1,048,576 | 4,194,304 | `output-tokens` |
| 单候选内容修复 | 16 | 16 | 代码固定 |
| 单目标累计修复 | 64 | 64 | 代码固定 |

**如何计算时间。** 假设青梅任务的主回答用了 10 秒，分工从第 5 秒做到第 30 秒。[云端计时](../agent/src/main/java/com/donts/backend/agent/infrastructure/persistence/task/TaskBudgetMapper.java)合并重叠时段，合计 30 秒。分工从首次预留模型请求起计，最晚计至自己的截止时间。只剩人工等待时，主任务不消耗主动时间。外部 MCP 写入单独计量。

本机任务从[首次受理](../agent-local/src/main/java/com/donts/backend/agent/local/Conversation.java)起有 15 分钟的绝对期限，等待审批期间仍会走时。[LocalModels](../agent-local/src/main/java/com/donts/backend/agent/local/LocalModels.java) 限制原任务最多 24 次模型请求、80 次工具调用。每次生成取账号模型档案、剩余时间与本次请求中更严格的限制。重启、审批恢复和分工接续都沿用原期限和已用额度。

**如何计算用量。** 两端都在派发前预留请求和工具额度。`preparing:<tool>` 表示正在生成工具参数，尚未扣减工具额度。[共享预算规则](../agent-core/src/main/java/com/donts/backend/agent/application/task/port/TaskBudgetStore.java)为主回答保留最后一次完整模型请求，后台分工和任务内自动压缩都受这项限制。用量未确认时保留预留值。

两端都按服务端核验的供应商用量结算。Gemini 输出包含候选内容和思考用量。Responses 缺少可靠原始用量时保留预留并记录来源。用于展示的 `thinking_delta` 另有每任务 65,536 个 UTF-8 字节的记录上限，超出后任务继续。

### 超时与重试分层

| 环节 | 时间或次数限制 | 到达限制时 |
| --- | --- | --- |
| 主模型请求 | 等待模型名额最多 45 秒。单次调用取配置与剩余时间的较小值，默认 180 秒，配置上限 600 秒 | 剩余时间不足 30 秒时不再派发。流空闲时限随配置在 90 至 240 秒之间调整，且不超过当次请求期限。见[模型执行选项](../agent-core/src/main/java/com/donts/backend/agent/application/model/dto/ModelExecutionOptions.java)。 |
| 任务内自动压缩 | 最多 90 秒，单次摘要输出上限 8,192 token | 无可用额度时给主回答留出机会。 |
| 手动会话压缩 | 等待名额最多 15 秒，调用最多 72 秒，仍受模型配置约束 | 摘要未成功提交时沿用原历史。 |
| 云端分工 | 模型请求超时的两倍，限制在 300 至 600 秒内，同时受父任务剩余时间约束 | [CloudSuperAgentHost](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/delegation/cloud/CloudSuperAgentHost.java) 每次接管复核剩余额度，原截止时间仍有效。 |
| 云端 MCP | 目录发现最多 15 秒，外部写入每次预留 60 秒主动时间 | 写入只有明确未派发时才释放时间预留。 |
| 后台记忆审阅 | 单轮最多 60 秒 | 结束本轮分析，不阻塞对话。 |

[SelectedTaskModel](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/model/SelectedTaskModel.java) 只在尚未发出任何分片、错误属于可重试的连接故障或 HTTP `429`、`502`、`503`、`524` 且剩余额度足够时自动重试。默认最多两次，分别等待 2 秒和 5 秒，每次使用新的 `requestId`。已经输出分片后中断时，保留原进度。输出达到模型上限后的续写由主循环另行判断。

## 工具目录、无状态文档直写与单跳审批

### 按任务限制工具和动作

云端受理时把账号可用的工具、审批范围、作品能力、MCP 范围和技能版本写入 `CapabilitySnapshot`。恢复沿用同一份授权。[TaskToolCatalog](../agent-core/src/main/java/com/donts/backend/agent/application/capability/TaskToolCatalog.java) 核对目录与能力是否相符，[ModelToolCatalog](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/ModelToolCatalog.java) 稳定排列当前可见的工具和嵌套字段，减少[请求前缀差异](features/agent-prompts.md#同一个任务为什么工具定义要保持稳定)。

`tool_search` 可以让已经获准的工具按需出现在下一次模型请求中。例如加载 `interactive-visual` 后，模型可查找 `show_interactive` 来演示箱数和总重的关系。只有有效的发现回执能使工具定义可见，资料里出现工具名称不会改变权限。

普通云端任务可按下表查找工具。具体集合取决于账号配置、输入和任务类型。

| 需要做什么 | 工具与使用条件 |
| --- | --- |
| 查原文 | `search` 按关键词查文档、收集与会话引用。[read_doc](features/agent-prompts.md#从搜索结果读到一段正文)支持概览、章节、关键词、大纲、Markdown 或单块读取。`read_ref` 用句柄、收集 ID 或文档 ID 分页读取材料，保留可用的 `sourceUrl`。 |
| 新建或修改文章 | `write_doc` 提交完整新稿。`edit_doc` 支持 `replace_text`、`replace_block`、`insert_after`、`insert_before`、`delete_block` 和 `edit_table`。 |
| 澄清与分工 | `ask_user` 等待用户回答，`delegate_tasks` 提交只读分工。 |
| 管理业务对象 | [按需发现](features/agent-prompts.md#管理工具怎样按需加载) `capture`、`manage_doc`、`manage_blog`、`workspace` 和 `manage_schedule`。可处理收集、文档版本和标签、发布分享、工作区偏好与计划。定时触发的任务不开放计划管理。 |
| 联网查证 | 配置 Tavily 后提供 `web_search` 与 `web_fetch`。抓取每批最多 3 个 URL，返回的材料带来源。 |
| 使用技能和记忆 | 有已冻结技能时提供 `load_skill`，读取 `SKILL.md` 和附带文件清单。开启个人记忆后可以发现 `memory`，支持 `save`、`correct`、`forget`、`list` 和 `recall`。 |
| 生成图表或文件 | 具备渲染和资产保存能力时可用 `render_diagram` 检查 Mermaid、draw.io 或 HTML。启用 E2B 沙箱后可用 `read_file`、`write_file`、`edit_file`、`execute` 和 `publish_output`。见[沙箱与作品](features/agent-sandbox.md)。 |
| 调用外部连接 | 账号有活跃 MCP 连接或任务已有授权时可发现目录，实际调用由 `mcp_call` 再核对范围。 |

云端 `executionInputs.readOnly` 优先于 Bypass。[ReadOnlyPolicy](../agent-core/src/main/java/com/donts/backend/agent/domain/task/model/ReadOnlyPolicy.java) 明列可用查询。[ToolActionSchema](../agent-core/src/main/java/com/donts/backend/agent/application/execution/tool/ToolActionSchema.java) 把混合工具限制到允许的动作，例如可以查标签、查版本，不能改标签或恢复版本。派发时再次检查参数，提案存储也会核验任务状态。这类任务不参与记忆回顾。指定[交付清单](../../docs/agent-protocol.md#同一份调研两种不同的要求)时，恢复后核对同一任务、同一目标已取得的证据。

### 从待审稿到一次写入

框架对已核验的工具设置 `ALLOW`。是否可以执行具体动作由业务服务决定。需要用户确认时，工具先保存不可变提案，再抛出 `ToolSuspendException`，由框架挂起原调用。

青梅文章的预览和保存共用同一份已编译内容。`DocumentAuthoringService` 核验材料引用、已发布图片的私有资产 ID、图表和 HTML 块，把 Markdown 编译成带版本的 Tiptap JSON。新增 Mermaid 语法有误时返回错误位置，无法使用远端校验时给出告警。收集整理和文章改图工作流也复用这条路径。

编辑已有文章时，[操作参数](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/contentedit/DocumentOperationSchema.java)随操作变化。删除匹配文字要显式传 `newText: ""`。仅改标题可用 `title` 和 `operations: []`。插入正文要给出位置。匹配不唯一返回 `ambiguous_match`，`baseRevision` 过期返回 `revision_conflict` 和 `currentRevision`，两种情况都不会改正文。

账号默认审批模式由 `/api/v1/agent/approval-settings` 管理。`PUT /api/v1/agent/conversations/{id}/approval-mode` 切换会话模式并产生 `approval_mode_changed` 事件。任务受理时冻结模式，原提案的审批经过仍可查询。

| 云端操作 | 默认模式 | Bypass 模式 |
| --- | --- | --- |
| 新建或编辑文章 | 审阅 `document_create` 或 `document_edit` 提案，确认后提交 | 自动批准并保存，仍校验修订号 |
| 收集、文档管理、工作区和博客的可逆修改 | 审阅 `system_action` 提案后执行 | 自动执行并返回正式回执 |
| 发布博客、创建分享 | 显式确认 | 仍需显式确认 |
| MCP 外部写入 | 确认 `mcp_action` 后交给后台 | 自动批准后交给同一个后台执行器，等待实际结果 |
| `ask_user` 提问和 MCP 权限申请 | 等待用户回答或授权 | 仍需用户回答或授权 |

云端 [ApprovalResumption](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/approval/ApprovalResumption.java) 的 `pending` 按账号、任务、目标修订和调用号查找未决提案。`resolve` 按检查点中的调用顺序回填结果。已应用的提案缺少应有的正式回执时会报冲突。确认文档后，模型可从回执和 `approvalHistory` 核对修订号、提案时间与确认时间。自动批准会留下 `auto_approved` 记录。读取新版应使用新句柄，旧句柄仍绑定原修订。

本机 [LocalApprovals](../agent-local/src/main/java/com/donts/backend/agent/local/LocalApprovals.java) 先记录用户决定，重新取得执行权后用原调用号和摘要复核操作。同一批需要多次确认时，收齐决定后按原顺序回填。重启后需重新绑定项目和模型才能重建预览。已用过的审批号返回 `approval_expired`。

知识库文章误改后可通过 `POST /api/v1/documents/{id}/versions/{revision}/restore` 恢复所选版本。沙箱文件另有工作区检查点，写入或执行批次结束时同步增量与 `outputs/`，暂停和结束时由 `SandboxExecution.finish` 收尾。

## 上下文与跨任务状态

### 工具输出和摘要

云端首次执行某一目标修订时，[TaskLeaseOrchestrator](../agent/src/main/java/com/donts/backend/agent/application/task/cloud/TaskLeaseOrchestrator.java) 在同一事务中读取候选历史，冻结历史窗口和工作集。审批恢复、重新取得租约或收到分工结果时，沿用已冻结的内容。本机收到分工结果后，[LocalEngine](../agent-local/src/main/java/com/donts/backend/agent/local/LocalEngine.java) 从 Durable 检查点接回原任务，不再读取插问后的 SQLite 会话尾部。

先限制每次工具返回的内容，再决定是否压缩。文件文本默认每页 16 KiB，材料和网页片段最多 32 KiB。沙箱命令保留开头 4 KiB 和结尾 12 KiB。内联图片超过 16 张时缩减至最近 4 张。

- [ContextCompactionMiddleware](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/context/ContextCompactionMiddleware.java) 在主模型请求前估算输入。超过有效输入窗口的 80% 时尝试压缩较早轮次，保留配对的工具调用和结果。云端与 Mac 本机在推理和断点恢复时共用当前模型窗口，复用 AgentScope Harness 预检。预检或上游报告超窗时，只有在本次推理尚未输出内容、未开始工具调用时才允许一次应急压缩重试。仍超窗则返回 `scope_required`。
- [ConversationCompactionService](../agent/src/main/java/com/donts/backend/agent/application/conversation/cloud/ConversationCompactionService.java) 处理云端手动 `/compact`，本机通过 `compact` 管道请求发起。空闲时生成摘要，提交前复核历史。两端复用[摘要生成器](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/context/AgentConversationCompactionSummarizer.java)。原文留在会话历史中，后续模型请求读取摘要和较新的轮次。

页面分页和模型上下文分别读取历史。计算方法见[上下文压缩](../../docs/designs/agent-context-compaction.md)与[本机历史窗口](designs/agent-core.md#页面和模型分别读取哪些历史)。

### 派生子 Agent

青梅任务调用 `delegate_tasks`，立即拿到按输入顺序排列的受理回执。[SuperAgentJobs](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/superagent/SuperAgentJobs.java) 使用 AgentScope Router 和异步子 Agent 启动独立 Job。每次 1 至 3 项，同一目标修订累计最多 9 项，每项最多 12 轮。

**谁可以读什么。** 云端子任务只允许 `search`、`read_doc`、`read_ref`，还须与原任务的工具目录取交集并排除需要额外确认的工具。本机只开放已授权的目录列表、搜索和读取。每项有独立的目标、角色与背景，不能写入、运行命令或继续委派。

**用户在这时问了另一件事。** 主回答已经送达，冷藏核对仍在进行。用户先发来「冷链是什么意思」。[BackgroundCompletionDelivery](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/durable/cloud/BackgroundCompletionDelivery.java) 在原会话锁内先交接已经入库的用户输入，再把后到的后台接续交给同一个主线程。前面的任务若在等待审批，后面的任务不能越过它。

**最后一项结束。** [BackgroundCompletion](../agent-core/src/main/java/com/donts/backend/agent/application/task/dto/BackgroundCompletion.java) 等尚未消费的分工全部结束，且至少有一项成功并带回证据。两端以原始顺序中最后一项的 ID 派生稳定受理号，完成先后不影响顺序。失败和单停会保留在结果里。若没有可用证据，就不启动新一轮。

**原任务接着写文章。** [TaskWake](../agent/src/main/java/com/donts/backend/agent/infrastructure/persistence/task/TaskWake.java) 在云端复核原设备会话、任务状态、目标修订和预算周期，记录该组结果已被接纳。[BackgroundInput](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/context/BackgroundInput.java) 向原主循环加入一次后台通知。若主线程已处理另一问题，按 `wakeFrom` 找到派发分工的成功回合，从已结算的检查点取回原任务的完整模型状态。若检查点无法核实，停止该次接续。压缩后保留最近一次已接纳的批次标识。后续可以读资料、再分工、拟稿和申请写入，仍使用原任务的权限和余额。

| 接续时客户端看到什么 | 怎样关联 |
| --- | --- |
| 云端保留此前的答复 | 按原完成时间保存 `role=assistant`、`kind=background_reply` 的消息。`message` 事件同时带上最新任务，`wakeStartedAt` 标出新一轮的进度与审批起点。 |
| 本机收到 `wake` 事件 | 同一个 `taskId` 使用新的 `operationId`，原答保留，续答只有助手消息。按操作号定位决定或停止请求。 |

两端都不会多出一条用户消息。重复通知不能再开启同一组接续。父任务受阻、取消、原设备会话失效或目标修订改变后，宿主关闭受影响的分工。已发出的请求仍可按原请求号结算，不能再开始新的读取或唤醒原目标。完整顺序见[后台分工怎样唤醒原任务](../../docs/agent-protocol.md#后台分工怎样唤醒原任务)。

| 云端控制 | 行为 |
| --- | --- |
| `GET /api/v1/agent/tasks/{id}/delegated/{childId}` | 用 `afterStep` 读取增量步骤。结论超过 4,000 个 Unicode 码点时看截断标记和可用的全文引用。 |
| `POST /api/v1/agent/tasks/{id}/delegated/{childId}/steer` | 传入 UUID 格式的 `operationId` 和 1 至 4,096 个字符的非空白 `content`。原样重发只追加一次，已结束的分工拒绝新指令。 |
| `POST /api/v1/agent/tasks/{id}/delegated/{childId}/cancel` | 只停止指定分工，已派发的请求仍可结算原预留。 |
| `POST /api/v1/agent/tasks/{id}/cancel` | 首答送达后仍有分工或待执行的完成通知时，保留已交付答复，停止其余分工并阻止旧通知唤醒。全部结果处理完后，取消不会改写完成状态。 |

原任务被替换、目标更改、预算周期切换或设备会话失效后，旧结果不能启动新运行。见[队列与接续测试](../backend-app/src/test/java/com/donts/backend/integration/AgentQueueSignalIT.java)和[跨端分工示例](../../docs/designs/agent-subagents.md)。

### 分层记忆、定时任务与分支对话

- **分层记忆**。工作记忆来自当前会话。云端情景检索使用终态任务和交付记录。偏好有待审核、生效和撤销状态，模型请求只临时装入允许范围内的偏好。两端共用主题、正文去重和更正规则。云端后台归并时保护手工修改，本机按账号与项目隔离。云端向量检索在网络调用前核对资格，返回后重新检查，网络等待期间释放数据库事务。见[分层记忆](../../docs/designs/agent-layered-memory.md)和[本机长期记忆](designs/agent-core.md#本机长期记忆)。
- **云端定时计划**。`manage_schedule` 在原会话创建单次或五段 cron 计划，时区使用 IANA 标识。到期任务核对创建或恢复时绑定的设备会话，采用触发时的模型、预算和审批设置，不继承原任务的临时收集授权或 MCP 快照。
- **云端分支**。`POST /api/v1/agent/conversations/{id}/forks` 按 `operationId` 和消息锚点保存截至该位置的可见文字与压缩边界。原会话的提案、收集授权与任务回执留在原处。

## 经审批的外部服务操作

云端的 `tool_search` 和 `mcp_call` 只在账号获准的业务范围内工作。远端 `readOnlyHint` 仅提供提示，实际权限由本端校验。

1. 用 `tool_search` 查目录和已授权工具的参数。缺少访问范围时，`mcp_call(mode="request_access")` 等待用户选择连接和范围。GitHub 按批准的仓库校验，自定义服务按连接校验。
2. `mcp_call(mode="action")` 固定端点、工具契约、完整参数与摘要。默认模式等待人工确认。Bypass 自动批准后，任务进入等待状态时同时登记 `agent_external_operations`。
3. `ExternalActionWorker` 在领取和实际派发前复核账号、设备会话、连接和授权，发送前预留一次工具调用与主动时间。连接失效会阻止派发。
4. 已经派发后若响应丢失、工具报错或运行中断，保留 `unknown`，由用户去远端核实。GitHub `issue_write` 的结果链接必须匹配获准的仓库和目标。

本机 MCP 仅允许读取。目录发现与实际查询分别确认，重启后先核对原配置、调用号与预览摘要，批准后再核验远端定义。见[本机 MCP](designs/agent-core.md#本机-mcp)。

## MCP部署配置与密钥

内置 GitHub 连接使用官方托管 MCP 服务。自定义连接支持公开 HTTPS 的 Streamable HTTP 或显式配置的 SSE 端点。直连时校验公开 IP 和原域名证书，禁止自动重定向。部署也可通过 `backend.agent.mcp.profiles` 预置固定端点和 `read-tools`、`write-tools` 白名单。

| 变量 | 作用 |
| --- | --- |
| `BACKEND_AGENT_MCP_MASTER_KEY_V1` | Base64 编码的 32 字节主密钥，缺省使用 `BACKEND_AGENT_CREDENTIAL_MASTER_KEY`。轮换时用 `backend.agent.mcp.master-keys.<ver>` 按密钥版本解密已保存的凭据。 |
| `BACKEND_AGENT_MCP_OAUTH_CALLBACK_URL` | 公网可访问的 OAuth 回调地址 |
| `BACKEND_AGENT_MCP_GITHUB_CLIENT_ID` 与 `BACKEND_AGENT_MCP_GITHUB_CLIENT_SECRET` | GitHub OAuth App 凭据，也可通过个人访问令牌接入 |
| `BACKEND_AGENT_MCP_GITHUB_OAUTH_SCOPES` | GitHub OAuth 权限，默认 `public_repo` |

OAuth 校验一次性 `state` 和 PKCE S256，支持供应商提供的刷新令牌。授权与撤销见[连接设计](../../docs/designs/agent-mcp-connections.md)。

## 应用配置项、出站代理与持久化表结构

### 服务端配置项汇总

模型端点、模型名、API Key、Tavily、E2B 和出站代理在应用内按账号管理。见[个人模型服务设置](features/model-settings.md)与[工具服务设置](features/tool-service-settings.md)。以下部署参数负责加密、并发与服务边界。

| 环境变量 / 属性键 | 默认值 | 含义 |
| --- | --- | --- |
| `BACKEND_AGENT_CREDENTIAL_MASTER_KEY` | 配置个人密钥时必填 | Base64 32 字节 AES-256-GCM 主密钥，加密账号模型与工具服务 Key（按 AAD 命名空间隔离），须跨部署保留 |
| `BACKEND_AGENT_SANDBOX_STATE_MASTER_KEY` | 空（启用 E2B 必填） | 独立 32 字节主密钥，加密 E2B 沙箱运行状态，不得复用模型密钥 |
| `BACKEND_AGENT_ALLOW_LOOPBACK_HTTP` | `false` | 仅受控测试允许字面量 `127.0.0.1` / `[::1]` 的 HTTP 模型地址 |
| `backend.agent.worker-enabled` | `true` | 控制 Durable 与 Agent 后台服务启停，隔离测试可以关闭 |
| `backend.agent.execution-bounds.*` | 见上表 | 部署者可下调的 `active-millis` / `model-requests` / `tool-calls` / `output-tokens` 硬上限 |
| `backend.agent.memory-review.*` | `poll-delay=5s`, `quiet-period=30s`, `maintenance-interval=1m` | 后台分层记忆审阅轮询与静默窗口参数（`quiet-period` 上限 `5m`） |
| `backend.agent.skills.allow-loopback-http` | `false` | 仅集成测试允许从回环 HTTP 导入技能 URL |
| `LANGFUSE_BASE_URL`、`LANGFUSE_PUBLIC_KEY`、`LANGFUSE_SECRET_KEY` | 未配全时关闭 | 可选 OTLP/HTTP 追踪，也可使用 `BACKEND_AGENT_LANGFUSE_*`。开关为 `BACKEND_AGENT_LANGFUSE_ENABLED`，环境名可用 `LANGFUSE_TRACING_ENVIRONMENT`。 |

### 出站代理路由（`OutboundProxyResolver`）

按账号和服务启用 `outbound_proxy` 后，可使用 `ops/cf-proxy` 提供的两条路径。

- `/proxy?url=...` 用于 Gemini、Tavily、远程 MCP、E2B 控制面和会话传输。代理凭据随 `X-Proxy-Authorization` 请求头传递。
- `/fetch?url=...` 用于技能 URL 导入和收集模块的只读网页抓取。凭据随 `Authorization` 请求头传递。

OpenAI Responses 使用[官方客户端构建入口](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/model/provider/AgentModelFactory.java)的默认传输，`store=false`，直接访问受控端点。

### 按问题找持久化记录

下面列出云端排查时常用的表。字段和查询条件见[持久化代码](../agent/src/main/java/com/donts/backend/agent/infrastructure/persistence/)与[数据库结构](../backend-app/src/main/resources/db/migration/)。按账号、会话和任务定位，区分目标修订、预算周期与运行号。不要把模型凭据、审批正文或外部参数放入排查日志。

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

从 `backend/` 目录运行。先用[同一组业务契约](../agent-core/src/test/java/com/donts/testing/agent/ConversationContract.java)对照[本机 SQLite](../agent-local/src/test/java/com/donts/backend/agent/local/LocalConversationContractTest.java)和[云端 PostgreSQL](../backend-app/src/test/java/com/donts/backend/integration/AgentConversationContractAcceptanceIT.java)。核对重发、分页和压缩、审批与取消、交错提问后的原任务接续和预算。数据库测试使用本次专用环境，按[测试说明](testing.md)准备依赖。

```bash
./mvnw -pl agent,agent-local -am test
python3 scripts/test_agent.py --scenario delegation --skip-browser
```

模型替身可以检查状态和回执。要核对真实模型能否在分工结束后继续调用写入工具，按[云端专项](testing.md#agent-端到端与专项场景test_agentpy)或[本机专项](testing.md#真实模型与审批恢复)准备凭据与运行环境。实际调用会产生费用。

```bash
python3 scripts/test_agent.py --scenario real-core --real-provider openai --real-delegation-only
python3 scripts/test_local_capabilities.py --provider gemini --capability delegation
```

云端检查青梅文章审批前没有落库、审批后只有一篇且正文与预览一致。本机检查三个来源的代号按序出现在 `review.md`，旧审批重放不会再次写入。两个脚本都可以选择 `openai` 或 `gemini`。要排查在途请求中断、交错问题、追加指令或单停，按测试说明选对应场景。
