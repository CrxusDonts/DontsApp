# Agent Core 设计提案：一个对话固定在一个执行端

[后端文档](../README.md) / [当前执行链路](../agent-runtime.md) / [客户端协议](../../../docs/agent-runtime.md)

提案基于 `9adc047a`，工具装配和核心库已提取，执行端接入按下文分步进行。下文的模块名和新增接口说明目标设计，源码链接指向现有实现。

**一份 Java 执行核心，两个宿主。** 用户新建对话时选择“本机”或“云端”。本机对话由桌面 Java 进程持有，云端对话由现有后端持有。每个宿主独立保存会话、消息、任务、审批、事件和断点。模型可以按现有规则更换，执行端在整个对话生命周期内固定。

## 先走一遍用户会遇到的路径

用户在 Mac 新建本机对话，选择一个目录，要求“读一下 README，找出运行测试的命令”。

1. Flutter 在首次发送前持久化本机归属、操作 ID 和待发内容。桌面执行器校验目录授权，创建本机会话和任务。整个过程无需创建云端会话。
2. 本机仅准入有授权的读工具。共享代码生成提示词、调用模型、派发 `read_file` 并流式返回答案。文件读取由本机完成。使用在线模型时，送入上下文的文件内容仍会传给模型服务，选择本机执行不等于内容只留在设备。
3. 追问“直接执行这个命令”时，由同一端受理新任务。目录读取许可不授予 Shell 执行权。若未提供该能力，界面显示不可执行。后续有命令执行能力时，按本机策略单独确认。
4. 如果第一条消息已落库但回执丢失，Flutter 向原执行端用原操作 ID 查询或重试。程序重启后从本地记录恢复。执行器不可用时保留待发状态，绝不把消息发给云端。
5. 在另一个云端对话里提出相同请求，后端只能处理用户已上传或明确授权给云端的素材。不能把 Mac 的目录路径解释为服务器路径。

本机和云端可以在一个列表里展示。首版建议本机历史仅在原设备可见，云端沿用现有多端访问。是否展示、是否调用在线模型、是否允许访问云知识库分别决定。无需增加跨端任务转移、共享队列、断点传输或两个执行端间的锁。

## 代码按什么边界拆

先在现有 `backend/agent` 内收窄依赖，桌面端真正接入时再提取共享构件。建议的最终编译依赖如下，箭头从使用方指向依赖。

```text
backend-app → agent（现有云端宿主） ──┐
                                    ├→ agent-core → common
agent-desktop（macOS 原生进程） ─────┘       └→ AgentScope、Reactor、模型 SDK
```

- **agent-core** 是 DontsApp 专用的 Java 库。保留任务修订、工具发现、提案、交付证据等产品语义。内部按现有 domain、application、infrastructure 分层。AgentScope SDK 留在框架适配层，应用层继续依赖 `AgentEngine`。提示词、模型目录及可共用的内置技能资源一并打包，按宿主能力加载。
- **agent** 沿用 Spring 装配、HTTP/SSE、Worker、身份、数据库、业务事务、E2B 和现有专用工作流。通过配置创建共享执行对象。后端继续部署一个应用。
- **agent-desktop** 是独立打包入口。普通 JVM 便于调试，同一入口用 GraalVM Native Image 构建桌面程序。只引用共享库与本机适配器。禁止把 `agent`、`backend-app`、Spring Boot、MyBatis、业务模块实体及云密钥解密组件带入桌面依赖图。

这两个实际构建目标需要不同的依赖闭包，符合 [ADR 0013](../decisions/0013-consolidate-business-modules.md) 对编译隔离收益的要求。保留 [ADR 0015](../decisions/0015-architecture-hardening-and-single-track-agent.md) 的单一 Agent 执行轨道。抽取时对共享类一次性移动并更新导入，保留一份实现和一套契约测试。第一阶段不新建空工程。

### 已验证的起点

在该版本的 Agent 编译产物上用 JDK 25 的 jdeps 跟踪类引用，把内部类归并到外层类。以 `AgentEngine`、`RunControl`、`TaskFence`、`TaskBudgetStore`、`TaskStreamStore`、`ExecutionHistoryStore`、`TaskModelRequestPort`、`SkillRuntimePort`、`ToolHandler`、`ToolOutcome`、`FencedAgentStateStore`、`TaskToolCatalog` 为起点，取它们在 agent 内的传递依赖。

这 **97 个原始 Java 源文件** 加上 asset 的 [PlacementPaths](../../asset/src/main/java/com/donts/backend/asset/api/placement/PlacementPaths.java)，用 javac 独立编译通过。类路径仅有 common、AgentScope Core、Reactor Core、Reactive Streams、Commons Lang、Jackson 注解和 Lombok。范围包含契约、状态和校验逻辑，完整的模型循环仍需下面的改造。数字不表示全部可复用代码的比例。

隐藏依赖出现在 `RunInput → CapabilitySnapshot → ExecutionInputs → DeliveryTarget → PlacementPaths`。建议把跨模块共用的相对路径规范化规则提取到 common，资产位置 ID 和业务限制留在原模块，两个调用点共用同一校验实现。用户工作目录另做文件系统授权，不能用上传路径校验代替。

## 保留现有执行入口

[TaskRunner](../../agent/src/main/java/com/donts/backend/agent/application/execution/TaskRunner.java) 已经把受理、领取与模型循环隔开。[AgentEngine](../../agent-core/src/main/java/com/donts/backend/agent/application/task/port/AgentEngine.java) 的方法签名可以保留。

```java
EngineRunResult execute(
    RunInput input,
    StreamSink stream,
    RunControl control,
    Function<String, DeliveryProgress> deliveryCheck);
```

[RunInput](../../agent-core/src/main/java/com/donts/backend/agent/application/task/dto/RunInput.java) 是宿主内部构造的可信输入。Flutter 只提交用户意图和所选资源标识，不能指定 owner、运行令牌、预算余额或最终工具权限。两个宿主共用下列顺序。

| 阶段 | 共享 Java 逻辑 | 宿主提供的事实或操作 |
|---|---|---|
| 受理与领取 | 目标修订、幂等判断、能力冻结规则、运行输入校验 | 创建会话、读取历史、持久化、排队和签发本端 RunLease |
| 运行准备 | 装配初始消息、模型绑定、已完成目标与剩余预算 | 解析可见材料、模型配置、密钥、技能和工作区授权 |
| 模型循环 | Harness、工具发现、流式消费、压缩、截断恢复、子任务限额 | 模型传输配置、工具实现、追踪导出、取消信号 |
| 等待决策 | 按原 callId 暂停和恢复，阻止重复执行 | 写入提案、校验用户决定、执行获批动作并保存回执 |
| 收尾 | 刷新流边界、按证据评估、归类失败、生成终态 | 再验当前执行权，原子提交状态与事件，通知客户端 |

[EngineRunResult](../../agent-core/src/main/java/com/donts/backend/agent/application/execution/dto/EngineRunResult.java) 继续保留四种结果。Completed 只是候选答复，必须经过交付核验。PausedForDecision 等原端的决定。Failed 保留已证实的交付。OutcomeUnknown 要求先核实，不能自动重放写入。界面依据结构化状态和回执呈现审批结果，模型文字仅作解释。

## 按现有类动刀

### 1. 先让工具目录适应两个宿主

[CapabilityAdmission](../../agent/src/main/java/com/donts/backend/agent/application/capability/CapabilityAdmission.java) 从云账号配置推算可用工具。[TaskToolCatalog](../../agent-core/src/main/java/com/donts/backend/agent/application/capability/TaskToolCatalog.java) 要求普通任务包含 [10 个必选工具](../../agent-core/src/main/java/com/donts/backend/agent/domain/task/model/AgentToolNames.java)，还把四个文件工具和 publish_output 绑定为整组。[ReadOnlyPolicy](../../agent-core/src/main/java/com/donts/backend/agent/domain/task/model/ReadOnlyPolicy.java) 当前会过滤 read_file。独立测试确认，只有 read_file 的只读快照最终工具数为零，目录校验拒绝；普通空目录也被拒绝。

保留云端原有校验强度。把“宿主可以提供什么”和“本次任务准入了什么”拆开。

- **启动时**，每个宿主显式注册工具提供者，给出工具名、参数定义、动作级读写属性、发现方式、审批要求和创建处理器的方法。重名即启动失败。共用工具沿用 `AgentTool`、`ToolHandler` 和现有 schema。云端的十项必选和 E2B 成组校验归云端配置。
- **受理时**，用已安装能力、当前有效授权与任务限制的交集生成 `CapabilitySnapshot`。审批取允许动作中必须确认的部分。纯问答允许零工具。若用户明确要求的资源缺失，受理时提示缺失能力。只读目录可以只提供 read_file。初版禁止本机 Shell 和写权限被云端 Bypass 设置放行。
- **构建时**，共享校验检查快照、依赖分组和审批集合，宿主校验产品约束。提示词组合器消费已经校验的快照，避免再次套用云端必选集合。保留 [HarnessFactory](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/HarnessFactory.java) 构建前后核验工具集合的做法，拒绝 SDK 隐式多出的工具。
- **调用时**，冻结集合是上限。按最新授权再次校验，撤销权限立即生效，新授权要等重新准入。模型所见工具是冻结集合的子集。`tool_search` 仅展开原有定义，不能扩大执行权限。子任务继承父权限与预算的上限。

本机文件用宿主提供的显式处理器接入。现有 `sandboxEnabled` 继续表达受管沙箱语义，不拿它表示本机目录。不要通过伪造 E2B 配置、空工具或放宽所有快照校验来通过构建。

### 2. 把具体工具从模型循环移出去

[AgentScopeEngine](../../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/AgentScopeEngine.java) 有 27 个 final 字段。[EngineToolset](../../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/EngineToolset.java) 把文档、Tavily、MCP、沙箱等具体类型装进同一对象，[LeaseStream](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/LeaseStream.java) 仍然逐个调用这些实现。即使传 null，编译时仍依赖它们。

| 现有位置 | 移进共享核心 | 留给宿主 |
|---|---|---|
| AgentScopeEngine.execute / executeTracedLease | 输入校验、选模型、阶段循环、MaxTokensRecovery、补做与终止判断 | 把 demand、authorize、finish、parkIdle 和远端故障处理放进云端工作区生命周期 |
| LeaseStream.harness / unifiedToolkit / collectToolSources | 组合已准入工具、统一计时、校验精确集合、运行中间件 | 每次运行创建实际工具。云端装配文档、MCP、Tavily、E2B。本机装配用户选定目录及本地技能 |
| LeaseStream.runPhase / AgentInitialInputAssembler | 事件顺序、取消、文本合并、首轮和恢复判断 | 提供已校验的材料、输入文件与产物投影，隔离 DemandSandbox 与 OutputInputMessages 的业务读取 |
| HarnessFactory / SandboxToolBindings | 一个公共 Harness 构建流程，禁止隐式工具 | 云端负责受管文件系统的构建前配置与构建后绑定，本机不引用 ManagedSandbox |
| ModelToolCatalog / ToolSearch | 已发现工具的回执标记、排序、按需可见性 | MCP 目录、语义搜索和权限查询。把 ToolSearch.LOADED 移到共享回执契约 |

框架层新增一个按运行创建工具的扩展点。下列为建议签名，`RunToolContext` 只包含本次输入、控制句柄、视觉能力和本次调用需要的受限服务。这里沿用 SDK 的 Toolkit，业务层不依赖它。

```java
interface ToolContributor {
  Set<String> names();
  void register(RunToolContext context, Set<String> admitted, Toolkit target);
}
```

一类工具走现有 [ToolDispatcher](../../agent/src/main/java/com/donts/backend/agent/application/execution/tool/ToolDispatcher.java) 和 AgentScopeToolBridge。另一类保留现在的 SDK 原生工具，统一通过扩展点注册，避免一次性重写文档与沙箱工具。每个名字只能属于一条路径。TaskExecutionMiddleware 用调度器已接管的名字排除重复计费、记账和防空转。父子运行各有自己的 Toolkit、挂起引用与流状态。

### 同一个工具要写几次

用“谁拥有这次操作的权威结果”决定实现放在哪里。一个工具只有一份协议、参数校验和展示逻辑。能共用处理器时，只替换最底层的访问接口。

| 工具 | 共享代码 | 云端提供 | 本机提供 |
|---|---|---|---|
| [show_interactive](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/interactive/InteractiveAnswerTool.java) | 整个处理器、校验器、回执恢复和答案拼装，每次运行新建实例 | 本端断点 | 本端断点，沿用 Flutter 渲染 |
| [load_skill](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/skill/SkillToolHandler.java) | 按冻结名称查找、相对路径校验、读取与截断。把 DemandSandbox 和固定挂载路径从处理器中抽走 | 实现 SkillRuntimePort，按需挂载 E2B | 同一端口读取本地冻结副本；未授权脚本不执行 |
| [read_file](../../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/sandbox/SandboxToolBindings.java) | 参数语义、输出上限、图片处理、错误分类和工具回执 | 读取该任务的远端沙箱 | 只读取授权根目录内的实际文件，拒绝路径逃逸；本机路径由宿主解析 |
| [edit_doc](../../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/contentedit/DocumentAuthoringTools.java) | 可提取工具输入、回执投影和审批状态处理 | [DocumentAuthoringService](../../agent/src/main/java/com/donts/backend/agent/application/content/DocumentAuthoringService.java) 持有文章规则、版本和事务 | 默认缺席；确有授权且公开接口能完整表达该操作时调用云端业务服务。本机文件编辑走 edit_file |
| [delegate_tasks](../../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/delegation/DelegateTasksTool.java) | 子任务预算分配、只读约束、并发限制、取消和汇总 | 从云端已准入工具派生子集 | 从本地已准入工具派生子集，子任务保持同一执行端 |

例如新增一个只处理传入文本的工具，只需在共享库实现一次 ToolHandler 并加入共用注册清单。新增一个读取 Git 工作区的工具，则把仓库访问留在桌面端。只有云端也具备相同操作语义时再抽取共同接口。

### 3. 把模型、审批和交付依赖收窄

优先保留现有小接口，只有现有依赖会把宿主实现拉进共享库时才切开。

| 依赖断点 | 具体改法 |
|---|---|
| [SelectedTaskModel](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/model/SelectedTaskModel.java) → AgentModelFactory → ModelVersions | 继续使用 TaskModelRequestPort 的请求绑定、预留、结算与结束语义。把 SDK 构建逻辑留在共享代码，模型版本与凭据解析由宿主完成。云端读现有加密设置，本机读本机凭据存储。只在构建请求时取得密钥，禁止进入快照、事件和日志 |
| SelectedTaskModel → AgentTracer → LangfuseSdkHandle → Spring 配置 | 把 SDK 初始化、导出器和设置留给宿主。共享计时和脱敏逻辑，桌面默认关闭外发追踪 |
| ToolDispatcher → ExecutionIdentity、ApprovalStore | 分别收窄为本次执行有效性校验和按调用号查历史决定。云端继续检查设备会话，本机检查当前账号、执行代次和工作区授权。共享处理已执行、待决、执行中及结果未知分支 |
| [ApprovalResumption](../../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/checkpoint/ApprovalResumption.java) → ProposalContent、KnowledgeEditApi | 共享查找待决调用、校验目标修订、按调用 ID 回填结果。各宿主把权威决定投影为已脱敏的回执。文档版本、收集卡片等业务详情由云端投影，本机文件由本机投影 |
| TaskRunner → TaskCoordinator、TaskDelivery、ObjectProvider | 抽出通用的单次运行顺序，宿主提供加载输入、验证交付、提交终态与输出清理。云端继续按现有顺序停止心跳、再验身份、关闭流并提交。固定文档工作流、引用重写和业务事实读取仍由云端装配 |

应用层保留 [ToolCall](../../agent-core/src/main/java/com/donts/backend/agent/application/execution/dto/ToolCall.java) 的 callId、inputHash、截止时间和授权上下文。对本机写入，提案还需绑定工作区授权、目标文件、编辑前内容摘要与拟执行变更。批准时发现文件已变化就重新预览。若写入后进程退出、回执未提交，先核对实际内容；无法证明结果的操作进入 OutcomeUnknown。任意命令不能依靠重跑确认结果。

### 4. 只在宿主内实现持久化

| 现有契约 | 云端 | 本机建议 |
|---|---|---|
| RunLease、TaskFence、RunControl | 数据库租约、会话锁、心跳、撤销信号 | 每个对话串行调度，持久化运行代次。取消、改目标、恢复时更新代次，在事务内拒绝迟到写入。运行代次与目标修订分别校验 |
| TaskStreamStore、ExecutionHistoryStore | 原有批次、事件存储与 SSE | 本地事务写增量、执行记录和事件序号，提交后通过进程管道通知。断线按游标补读，缺口超出保留范围就重取快照 |
| TaskBudgetStore、TaskModelRequestPort | 云端请求绑定与用量账本 | 本地限额与请求账本，按 requestId 幂等预留和结算。用量未知时保留未决记录 |
| AgentStateStore、FencedAgentStateStore | [现有 JDBC 存储](../../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/AgentEngineConfiguration.java) | 原型可用已验证的 JSON 文件。正式版建议与本地任务记录一起落 SQLite，单独验证原生驱动、事务边界与异常恢复 |
| SkillRuntimePort、PersonalMemoryStore | 云端技能版本和账号记忆 | 本机冻结技能内容和版本，本地记忆按用户隔离。默认不把本机材料写入云端记忆 |

不要求桌面实现完整 TaskStore、ConversationStore 和 ApprovalStore。先用窄接口覆盖对话、任务、流、提案、用量以及断点这条路径。云端保留现有数据结构。本地库按本机需要建表，不复制服务端迁移。JSON 原型只能说明断点可读写；若它和任务状态分开提交，启动时必须检查二者是否一致，未核实前禁止重放副作用。SQLite 与 Native 的整套组合仍待验证。

## Flutter 怎样共用一套界面

[AgentController](../../../apps/flutter_client/lib/features/agent/agent_controller.dart)、[AgentOutboxCoordinator](../../../apps/flutter_client/lib/features/agent/agent_outbox_coordinator.dart) 和 [AgentConversationObserver](../../../apps/flutter_client/lib/features/agent/agent_conversation_observer.dart) 当前直接持有 ApiClient。把它们实际用到的会话、提交、观察、取消、审批和模型选择方法抽到 Dart 接口 `AgentClient`，保留非 Agent 业务的现有客户端。

- `CloudAgentClient` 调用原有 HTTP 和 SSE。所有旧云对话、旧待发记录继续走云路径，沿用原有存储键。
- `DesktopAgentClient` 启动随应用分发的 Java 子进程，经私有 stdin/stdout 发送逐行 JSON 请求、响应和事件。增加协议版本握手、请求关联 ID、消息大小限制和取消。stdout 专供协议，诊断写脱敏 stderr。首版随桌面应用退出，无人值守定时任务仍由云端提供。
- 一次新建操作先选择绑定好的客户端。获得会话 ID 后，用包含执行端、用户范围和会话 ID 的引用索引快照、任务流和导航。云端范围含服务 origin，本机范围含本机用户资料 ID。新对话尚无 ID 时，待发记录先按端、用户范围和创建操作 ID 索引。首次创建、重试、分支、取消、批准和重连都从原记录取路由。
- [AgentSubmissionStore](../../../apps/flutter_client/lib/features/agent/agent_submission_store.dart) 当前按 origin、owner、conversation 隔离；本机记录使用独立命名空间。[AgentTaskStreamHub](../../../apps/flutter_client/lib/features/agent/agent_task_stream_hub.dart) 当前按 taskId 缓存，改为端和用户隔离的实例或复合键。切换账号后不能把旧任务挂入新账号。
- 复用 [现有事件语义与快照处理](../../../docs/agent-protocol.md)，本地管道只替换传输。保留有序增量、boundary、操作去重和任务终态。不要把 SDK 的 AgentEvent、Java 对象、数据库主键组合或 RunInput 直接作为前端协议。

如果本机对话需要查询云知识库，给本机提供独立的授权工具，调用既有公开查询 API。登录失效时只影响这个工具。以后开放云文档写入时，仍须通过服务端鉴权、版本检查、审批和权威回执。现有公开接口未覆盖的能力先不开放，不能让本机伪造服务端执行身份。整个过程只由本机运行模型循环。

## 实施顺序与验收

| 步骤 | 本步完成的改动 | 退出条件 |
|---|---|---|
| 1. 保持云行为，先拆工具准入 | 分开宿主约束和快照校验，从 LeaseStream 提出工具注册，先在现有模块测试两个装配 | 云端快照、提示词、工具 schema、审批和计量与当前一致。本地零工具、仅 read_file 可运行。重复注册、越权、隐式工具与失效授权被拒绝 |
| 2. 提取 Java 库 | 先移动已独立编译的契约和通用规则，再按依赖断点迁移模型、循环、审批恢复与运行收尾。云端继续使用原 Worker | 核心和桌面构建不依赖云模块；ArchUnit 检查核心无反向依赖。原有云端专用用例继续在 agent 模块运行 |
| 3. 做一个完整本机会话 | 本机模型配置、授权目录只读、流式回复、取消、同端重启恢复、Flutter 首条消息与重试 | 同一输入分别跑 JVM 和 Native，核对工具、事件顺序、回执和用量。关闭云后端仍可通过已配置的在线模型完成本机读文件。关闭本机进程不影响云任务 |
| 4. 再开放副作用 | 本地审批和文件编辑，之后独立评估命令、MCP、云知识库工具与子任务 | 目录逃逸、符号链接替换、审批后文件变化、执行中崩溃、重复批准、账号切换、旧代次输出都有自动化用例。未验证的权限默认关闭 |

回归优先复用 [CapabilityAdmissionTest](../../agent/src/test/java/com/donts/backend/agent/CapabilityAdmissionTest.java)、[ModelToolCatalogTest](../../agent-core/src/test/java/com/donts/backend/agent/infrastructure/engine/ModelToolCatalogTest.java)、[ToolDispatcherAndLoopGuardTest](../../agent/src/test/java/com/donts/backend/agent/v2/ToolDispatcherAndLoopGuardTest.java)、[SelectedTaskModelBoundaryTest](../../agent/src/test/java/com/donts/backend/agent/infrastructure/engine/SelectedTaskModelBoundaryTest.java)、[CheckpointReuseTest](../../agent/src/test/java/com/donts/backend/agent/CheckpointReuseTest.java) 和 [ApprovalResumptionAuditTest](../../agent/src/test/java/com/donts/backend/agent/ApprovalResumptionAuditTest.java)。为两个宿主新增相同的运行契约用例，并在客户端测试本地首发丢回执、同名任务 ID 隔离及原端不可用。原生构建用真实模型补测关键路径，避免只测 JVM。

第一份改动只需证明一件事：在保持现有云能力和权限不变的前提下，同一个 AgentEngine 能以真正的本机只读工具集合运行。后续每增加一种能力，都先检查共享规则和宿主实现是否各自只有一份。
