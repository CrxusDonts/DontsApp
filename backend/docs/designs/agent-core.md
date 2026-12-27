# Agent Core 与固定执行端

[后端文档](../README.md) / [架构决策](../decisions/0016-agent-runtime.md) / [云端执行链路](../agent-runtime.md) / [Mac 操作指南](../../../docs/agent-local.md)

`agent-core` 是可嵌入的 Java 25 执行库。服务器和 Mac 各自在自己的 JVM 里调用 [AgentRuntime](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/AgentRuntime.java)，共用主回合、模型与工具调用、后台分工和上下文规则。库本身不启动 HTTP 服务，也不持有业务数据库连接。

**对话创建时确定执行端，之后只回到原处。** 主任务、子任务、审批、历史与待发消息都属于创建会话的宿主。两端可以选相同的模型，各自在本地核对身份和资源。离线、重启和切换侧栏都不会转交任务。

[工程锁定的版本](../../pom.xml)是 AgentScope Java `2.1.0-beta2`，属于预发布版。框架的持久化范围是同一宿主的同一会话。应用保留用户权限、预算和已发生操作的业务凭证。调试时先分清是在等执行租约、等用户决定，还是等已派发操作的实际结果。

## 一次文件修改如何完成

假设用户在 Mac 选择「春季计划」项目，请助手把 `note.md` 里的周二改成周三。

1. [Flutter 本机控制器](../../../apps/flutter_client/lib/features/agent/local/local_agent_controller.dart)在选目录后启动继承本次授权的子进程，取得目录身份。用户选「可编辑」后点击发送，客户端先把操作号、会话号、模型、项目路径、目录身份、权限与消息写入独立的待发记录。
2. [LocalHost](../../agent-local/src/main/java/com/donts/backend/agent/local/LocalHost.java)重新检查目录身份，核对操作号，先保存本轮再应答。即使还没创建会话，选目录和首次发送之间发生的同名替换也会被拒绝。同一操作号和原始输入只返回原任务号。
3. [LocalEngine](../../agent-local/src/main/java/com/donts/backend/agent/local/LocalEngine.java)冻结本轮能力，交给共享循环。模型先调用 `read_file`，再提交 `edit_file` 的唯一匹配替换。客户端从审批事件显示原文、替换内容与相对路径。
4. [LocalApprovals](../../agent-local/src/main/java/com/donts/backend/agent/local/LocalApprovals.java)把审批号、工具调用号、操作摘要和文件版本存入当前轮，向 AgentScope 请求挂起。[LocalSession](../../agent-local/src/main/java/com/donts/backend/agent/local/LocalSession.java)等 Durable 提交 `WAITING` 后才展示确认卡片。等待期间释放本次执行租约和模型资源。点击后，宿主先确认原回合能收到通知，再在同一把会话锁内保存决定。只有「允许一次」能触发写入。[WorkspaceEditor](../../agent-local/src/main/java/com/donts/backend/agent/local/workspace/WorkspaceEditor.java)还要复核目录、目标路径和文件版本，变更后回读。预览后文件发生变化时，不能使用这次批准。
5. 回答、工具记录和用量在原对话可查。若执行器已开始派发操作，退出时还没有记录确定结果，重开后该项显示“结果待核实”。下轮模型会看到上轮状态。用户可以先只读核对 `note.md`，系统不会替用户重放写入。已完成的磁盘操作不会因为取消而回滚。

同一句话发在云端，宿主只能用那段云端对话有权访问的材料。编辑知识库文章仍走文章修订、提案与写入回执。服务器无法凭项目路径读取这台 Mac。

## 三个 Java 模块

```text
backend-app → agent ────────┐
                            ├→ agent-core → common
              agent-local ┘
```

| 模块 | 负责什么 | 入口 |
| --- | --- | --- |
| `agent-core` | 直接依赖 `common` 与外部库。共享 AgentScope 主循环、Durable 检查点、Super Agent 后台分工、模型输入和流式事件处理、上下文、工具发现、技能、交互演示、偏好召回、MCP 传输与调用校验、重试和预算规则 | [AgentRuntime](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/AgentRuntime.java)、[LeaseStream](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/LeaseStream.java)、[HistoryMessages](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/HistoryMessages.java) |
| `agent` | 云端 Spring 宿主。独占供应商 SDK 和密钥，处理 HTTP、SSE、身份、框架租约与任务投影、提案、PostgreSQL、知识库和外部服务 | [AgentScopeEngine](../../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/cloud/AgentScopeEngine.java)、[CloudTools](../../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/cloud/CloudTools.java) |
| `agent-local` | 使用随包 JVM 的 Java 25 独立进程。负责私有管道、账号目录、工作区、单次批准和 SQLite 存储 | [LocalMain](../../agent-local/src/main/java/com/donts/backend/agent/local/LocalMain.java)、[LocalEngine](../../agent-local/src/main/java/com/donts/backend/agent/local/LocalEngine.java)、[LocalModels](../../agent-local/src/main/java/com/donts/backend/agent/local/LocalModels.java) |

### 一个 Java 包只属于一个构件

以任务为例，共享 [RunLease](../../agent-core/src/main/java/com/donts/backend/agent/application/task/dto/RunLease.java) 和 [TaskStatus](../../agent-core/src/main/java/com/donts/backend/agent/domain/task/model/TaskStatus.java) 描述两端都认识的身份和状态。服务端专有的 [TaskCoordinator](../../agent/src/main/java/com/donts/backend/agent/application/task/cloud/TaskCoordinator.java) 位于 `application.task.cloud`，[AgentTask](../../agent/src/main/java/com/donts/backend/agent/domain/task/cloud/model/AgentTask.java) 位于 `domain.task.cloud.model`。本机持有账号私有的 [Conversation](../../agent-local/src/main/java/com/donts/backend/agent/local/Conversation.java)。处理同一概念时，宿主通过公开端口引用核心，不能跨 JAR 访问包内实现。

[ModuleTopologyTest](../../backend-app/src/test/java/com/donts/backend/bootstrap/ModuleTopologyTest.java) 解析三个构件生产和测试源码中的包声明，核对目录和归属。测试可以与同一个构件的实现放在同一包。宿主使用公开端口调用核心，不能借测试类的位置访问另一个构件的包内成员。在 `backend/` 执行 `./mvnw -pl backend-app -am test -Dtest=ModuleTopologyTest -Dsurefire.failIfNoSpecifiedTests=false` 即可检查。

### 桌面宿主从哪里进入

| 要处理的问题 | 负责的代码 | 必须满足的条件 |
| --- | --- | --- |
| 应用收到消息、查询快照或做决定 | [LocalHost](../../agent-local/src/main/java/com/donts/backend/agent/local/LocalHost.java) 和 [LocalSession](../../agent-local/src/main/java/com/donts/backend/agent/local/LocalSession.java) | 管道先核对账号资源，随后由会话串行接纳。重新连接读到的快照要与唤醒、审批和下一次接受决定的顺序一致 |
| 重启后恢复哪个任务 | [LocalTaskBindings](../../agent-local/src/main/java/com/donts/backend/agent/local/LocalTaskBindings.java) | 本机只绑定模型版本、项目及外部工具。先核对模型、连接与项目授权，再为对应操作恢复绑定。需要多组授权时，未凑齐之前不启动执行器 |
| 框架把哪一轮交给模型 | [LocalMainTurn](../../agent-local/src/main/java/com/donts/backend/agent/local/LocalMainTurn.java) 和 [LocalEngine](../../agent-local/src/main/java/com/donts/backend/agent/local/LocalEngine.java) | 取得主线程租约才进入共享模型循环。推理和工具执行不占用会话准入锁 |
| 一次操作能否继续写入 | [LocalRun](../../agent-local/src/main/java/com/donts/backend/agent/local/LocalRun.java) 和 [LocalJournal](../../agent-local/src/main/java/com/donts/backend/agent/local/LocalJournal.java) | 回合对象核对原操作、取消和截止时间，账本提交 SQLite 变更并按序发事件。旧操作的回调不能覆盖续答 |
| 正文、工具轨迹和分工如何同时更新 | [LocalOutput](../../agent-local/src/main/java/com/donts/backend/agent/local/LocalOutput.java)、[LocalExecution](../../agent-local/src/main/java/com/donts/backend/agent/local/LocalExecution.java)、[LocalChildren](../../agent-local/src/main/java/com/donts/backend/agent/local/LocalChildren.java) | 各自管理本轮投影，复用同一把回合锁。主答完成后仍允许原任务合法的分工进度和计量结算 |

### 在 Java 宿主中执行一轮

用[最小宿主测试](../../agent-core/src/test/java/com/donts/backend/agent/embedding/AgentRuntimeTest.java)看完整装配。它使用内存检查点和可控模型，独立于 Spring、MyBatis、PostgreSQL 与 Flutter。下面摘出只读场景的调用方式，变量由宿主提供。`input` 必须包含与本次 `lease` 一致的任务、执行策略和已冻结的授权。

```java
var ports = EnginePersistencePorts.builder()
    .fence(fence)
    .budgets(budgets)
    .history(history)
    .streams(streams)
    .build();
var runtime = AgentRuntime.builder()
    .lease(lease)
    .control(control)
    .models(requests)
    .factory(factory)
    .gate(gate)
    .ports(ports)
    .build();
RunBindings host = () -> RunBindings.Host.LOCAL;
var result = runtime.execute(input, output, state, host);
```

在 `backend/` 执行 `./mvnw -pl agent-core -am test -Dtest=AgentRuntimeTest -Dsurefire.failIfNoSpecifiedTests=false`。用例从公开入口执行纯问答和只读工作区任务，逐项核对模型收到的工具、提示和历史。缺少审批实现、工具超出授权或注册不完整的任务，在请求模型前就会被拒绝。测试还检查云端切成只读时移除沙箱工具，以及多次工具调用的回执按顺序进入下一次模型请求。

| 宿主提供什么 | 用途和边界 |
| --- | --- |
| `lease`、`control` | 本次获准运行的身份、是否仍可继续。按业务 `RunLease` 装配，不能跨任务共享实例。同一进程因审批恢复重新取得 Durable 执行权时，可以复用原任务绑定，重新校验执行权并加载检查点 |
| `requests`、`factory`、`gate` | 按账号绑定模型、预留和结算用量、创建 SDK 模型并限制并发。派生工作用 `delegatedModel` 继承主模型的约束 |
| [EnginePersistencePorts](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/EnginePersistencePorts.java) | 必须提供租约校验、任务预算、进度记录与回答流控制。可另接记忆召回、有界调度器和追踪。默认使用有界调度器，追踪关闭 |
| `input`、`output`、`state` | 本轮冻结输入、增量输出接收器与原始 `AgentStateStore`。核心在提交模型检查点时包上 [FencedAgentStateStore](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/checkpoint/FencedAgentStateStore.java) |
| [RunBindings](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/RunBindings.java) | 指定执行端，可提供附加材料、已授权工具、外部工具分派、审批、交付检查或沙箱。缺少任务要求的审批、交付检查，或沙箱与授权不一致时，拒绝进入模型循环 |

### 谁构造模型循环

云端启动时，[AgentEngineConfiguration](../../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/cloud/AgentEngineConfiguration.java) 组装共享存储端口、模型工厂和 [CloudTools](../../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/cloud/CloudTools.java)。来自具体请求的凭据、租约、沙箱和交付检查按回合绑定。桌面宿主在本机核对授权并绑定项目或工具。两端都通过 [SelectedTaskModel](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/model/SelectedTaskModel.java) 取得本轮模型，首次执行和恢复遵循同一套请求计量规则。

1. [LocalEngine](../../agent-local/src/main/java/com/donts/backend/agent/local/LocalEngine.java) 和 [AgentScopeEngine](../../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/cloud/AgentScopeEngine.java) 将各自的任务与资源交给 `AgentRuntime.execute`。核心检查宿主、任务号、目标修订和租约，构造一次运行的上下文与追踪范围。
2. [HistoryMessages](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/HistoryMessages.java) 选择初始消息或恢复检查点。[RunToolRegistry](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/RunToolRegistry.java) 与 [TaskToolCatalog](../../agent-core/src/main/java/com/donts/backend/agent/application/capability/TaskToolCatalog.java) 核对授权快照、审批分类与真实工具。文件内写出工具名不会扩权。
3. [AgentScopeLoop](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/AgentScopeLoop.java) 和 [HarnessFactory](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/HarnessFactory.java) 统一组装主模型、系统提示、工具、中间件与 `HarnessAgent`。云端启用 E2B 时，`RunBindings.Sandbox` 只提供受控环境、工作区工具、检查点前校验、健康检查、批次收尾和文件绑定。宿主无需另建 Harness。
4. [LeaseStream](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/LeaseStream.java) 消费框架事件。审批时先问绑定的 `pending` 是否还需用户决定，恢复时用 `receipts` 将已有结果按调用号配回。`EngineRunResult` 只返回候选答复、等用户决定或失败。操作是否已执行由业务回执判断。缺少确定结果时保留阻断原因，不能靠重新执行一遍来补回执。

例如 `show_interactive` 两端共用参数校验和展示格式。新增通用工具时，应把可复用的参数、提示和回执语义留在核心。对于同名的 `edit_file`，云端操作会话沙箱，本机需要核对原目录和读过的文件版本。实际读写由各自宿主执行。

## 消息、接续与审批

两端先用 [MessageAdmission](../../agent-core/src/main/java/com/donts/backend/agent/application/conversation/MessageAdmission.java) 核对操作号和冻结输入。同一操作重投只取原任务号，换了内容则拒绝。用户追问和后台接续都由 [DurableTurns](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/durable/DurableTurns.java) 交给原会话的主线程。

1. [MainTurnHarness](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/durable/MainTurnHarness.java) 注册主线程、后台 Job 和完成通知。在框架授予执行权后解码输入。普通执行与框架指定的收尾共用这个入口。
2. 每次领取生成一个 [MainTurn](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/durable/MainTurn.java)。宿主核实任务归属、预算和授权，核心按当前租约关联检查点。云端还把框架的运行编号和截止时间投影到 PostgreSQL。本机直接使用原操作号和当前授权。
3. 宿主把结果写入业务库。核心按 [TaskStatus](../../agent-core/src/main/java/com/donts/backend/agent/domain/task/model/TaskStatus.java) 确认等待、完成、取消或失败。若已失租，业务写入没有成功，原执行者不能确认终态。框架要求强制收尾时，待批回合只能处理已有事实并作废未执行的提案，不能再次调用模型。
4. 只有挂起提交成功，桌面才向用户发送审批事件。如果本轮已经完成且分工先返回，宿主在交还租约前将接续请求交给原队列。投递暂时失败时，重领只补投递，沿用原操作号。

### 主问题与中途提问如何分开

[会话业务契约](../../agent-core/src/test/java/com/donts/testing/agent/ConversationContract.java) 用同一段脚本跑两个宿主。三条记录按用户实际看见的顺序保存。

| 轮次 | 所属任务 | 对话内容 | 请求计入哪里 |
| --- | --- | --- | --- |
| A | 原任务 | “在后台核实蓝本并告诉我结果” → “已交给后台核实” | 原任务 |
| B | 新任务 | “会议几点开始” → “会议十点开始” | 新任务 |
| C | 原任务 | 只有助手续答“已确认 GW-907” | 原任务，沿用 A 的授权和余额 |

A、B、C 的 `operationId` 各不相同。C 的模型输入包括 A 的目标、初次答复和分工结果，不能把 B 的问答混进原工作。随后压缩整个会话时，三轮按展示顺序进入摘要，A 的问题只出现一次。重投 A 只能取回已受理的任务。

本机创建 C 时，[LocalTaskBindings](../../agent-local/src/main/java/com/donts/backend/agent/local/LocalTaskBindings.java) 复核项目授权，再由 [LocalJournal](../../agent-local/src/main/java/com/donts/backend/agent/local/LocalJournal.java) 在同一笔事务中关闭 A 的待汇报标记并写入 C。事务失败时，原绑定和结果仍可用于重试。提交后才释放 A 的绑定。如果此时模型装配失败，C 收到一次失败回执，A 的回答保持不变，用户可以继续提问。[接续测试](../../agent-local/src/test/java/com/donts/backend/agent/local/LocalRecoveryTest.java) 分别在队列提交、事务提交和模型装配时注入故障。

**如果主 Agent 在第一次接续时又派出一批工作呢？** 以“先核对蓝本编号，再查签发月份”为例，第一批交回 `GW-907`，主 Agent 回答“已收到第一项，等待第二项”。用户插问船期并得到答复。第二批交回 `2024-03` 时，上一条可见答复和当前线程的最新上下文都不足以还原这项工作。

1. `MainTurn.finish` 在成功回合的输出中只记已结算检查点的位置。每次接续使用新的 `operationId`，`wakeFrom` 指向这次派发所属的操作。
2. [DurableCheckpoint](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/checkpoint/DurableCheckpoint.java) 优先复用当前任务的状态。若线程已被船期问题推进，就按原操作的受理回执查找成功回合，校验框架版本、任务、目标修订、结算和未决操作后读入原生状态。核对不通过时停止接续，主线程不回滚。
3. [BackgroundInput](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/context/BackgroundInput.java) 将第二批证据交给原任务。模型同时看到编号和月份，不会收到船期问答。压缩时摘要正文保留最近的批次号，检查点元数据保留同一标记。重启后读取同一通知不会再次添加证据。
4. [ModelInstructions](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/ModelInstructions.java) 从本次执行的 `RuntimeContext` 读取已核实的 `BackgroundCompletion`，在发给模型的系统指令里确认这个批次已结束。分工内容和结果仍作为资料传入。审批恢复时重新生成当轮指令，下一次用户提问不会继承确认。

[BackgroundCompletion](../../agent-core/src/main/java/com/donts/backend/agent/application/task/dto/BackgroundCompletion.java) 表达有序结果。主 Agent 可以继续阅读、提出写入、再派任务或结束。后台请求只占原任务的额度，不能接管主回合的控制权。进程退出后重新取得执行权，由宿主核对当前目标和授权，再按相同的操作号处理已有工作。

### 本机审批怎样让出执行名额

`note.md` 的预览必须等到 Durable 成功进入 `WAITING` 才能发给客户端。新进程恢复时，仍按原调用号和已保存的决定核对。图中的批准只对应这次编辑。

```mermaid
sequenceDiagram
    participant UI as Flutter
    participant Host as LocalSession
    participant App as agent.db
    participant Core as MainTurnHarness / MainTurn
    participant D as AgentScope Durable
    participant FS as 项目目录
    Host->>App: 保存调用号、文件版本、摘要与待决定状态
    Host->>Core: 返回本轮待审批状态和原截止时间
    Core->>D: 提交检查点与等待条件
    D-->>Core: WAITING，交回本次执行租约
    Core-->>Host: 原任务与操作可以展示审批
    Host-->>UI: 展示可核对的修改预览
    Note over UI,D: 这时可以切换对话，重启后需重新核对原授权
    UI->>Host: 允许一次，附原审批号
    Note over Host,D: 以下确认和保存共用会话锁
    Host->>D: 提醒原操作重读审批记录
    D-->>Host: 信号已受理
    Host->>App: 记录用户决定
    D-->>Core: 授予新的执行权
    Core->>Host: 接续同一个操作
    Host->>App: 读取本次操作的决定和回执
    Host->>FS: 复核项目、路径和文件版本
    alt 核对通过
        Host->>App: 登记开始派发
        Host->>FS: 修改并回读
        Host->>App: 记录执行结果
    else 文件已变化
        Host->>App: 记录冲突，保留磁盘内容
    end
    Host-->>UI: 返回执行记录和后续回答
```

[LocalApprovals](../../agent-local/src/main/java/com/donts/backend/agent/local/LocalApprovals.java)直接实现 `RunBindings.Approvals`。挂起时核对当前租约和工具调用号，恢复时按原调用顺序返回已记录的回执。首次提出请求时，工具通过 `ToolSuspendException` 交回控制权。`MainTurn.finish` 在挂起时只消费本轮开始前已观察到的信号。`DurableTurns.notifyDecision` 发送独立的通知号和轮次序号，通知不含批准决定。`LocalSession` 的会话锁保证恢复入口不能在写入决定之前开始处理。

- 通知失败时不保存决定。若通知已送达而 SQLite 写入失败，原预览仍可重试。恢复时只有持久化的决定能让工具继续。重新授权也不能替用户批准。
- 同批有多项待审时，先收齐决定，再按调用顺序执行或取回结果。没有运行中的分工时，等待确认的会话让出执行名额。更换目录需要重启共享进程，必须等当前工作结束。

[ApprovalState](../../agent-core/src/main/java/com/donts/backend/agent/domain/approval/ApprovalState.java) 约束决定、派发和结算。宿主负责保存证据。

- **本机。** 对同一审批号只接受一次决定，重复决定会过期。重新授权后，未决定的操作重新生成预览。已登记派发却无结果的文件、命令和外部请求保留“结果待核实”。文件系统与 SQLite 不能组成单个事务，不能把缺失回执当作尚未执行。
- **云端。** [ApprovalResumption](../../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/approval/ApprovalResumption.java) 用 `pending` 和 `resolve` 接入同一审批契约。文章修改与回执可以同事务提交，重发同一决定可读取原回执。MCP 写入仍要等待外部结果。[云端提案的处理顺序](../agent-runtime.md#从待审稿到一次写入)

## Flutter 路由和管道

[工作区](../../../apps/flutter_client/lib/features/agent/agent_screen_execution.dart)把两端历史按时间排列，以执行位置和会话号定位原宿主。读取侧栏只列出本机摘要。打开会话后才核对待恢复操作。新对话可选位置，已有对话的位置菜单创建空白对话，两个位置的草稿彼此独立。本机会话号不进入云端对话接口。

[LocalAgentStorage](../../../apps/flutter_client/lib/features/agent/local/local_agent_storage.dart)按服务地址和账号 ID 的摘要隔离本机数据。两端使用同一个模型目录。待发记录只保存公开的模型引用、请求参数和本次操作所需的业务输入。外部工具凭据留在单独的钥匙串条目中。

### 本机执行怎样请求模型

以读取 `note.md` 再申请修改为例，本机先组装本次消息、必要历史和可用工具声明。模型若要求读取，只有本机能按项目授权执行。下一次生成才会包含读到的文本。选择目录本身不会上传目录。**正式客户端不持有用于推理的供应商密钥，Mac 包不含供应商 SDK。**

```mermaid
sequenceDiagram
    participant J as Mac Java 执行器
    participant F as Flutter
    participant S as 账号服务
    participant M as 模型服务商
    J->>F: modelRequest 含 callId 和本次上下文
    F->>S: POST /api/v1/agent/model-invocations
    S->>S: 验证设备、账号模型版本、调用上限
    S->>M: 通过账号配置的服务商和代理请求生成
    M-->>S: 输出、工具建议和用量
    S-->>F: SSE 片段和终态
    F-->>J: modelFrame 关联原 callId
    J->>J: 校验租约和权限，在本机决定执行、等待审批或返回
```

1. [RuntimeModelFactory](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/model/RuntimeModelFactory.java) 为主任务、后台分工和摘要提供模型。[LocalModelChannel](../../agent-local/src/main/java/com/donts/backend/agent/local/LocalModelChannel.java)只在内存中关联当次请求。`modelCancel` 会让客户端取消对应的 HTTP 流。
2. [LocalModelTransport](../../../apps/flutter_client/lib/features/agent/local/local_model_transport.dart) 只用创建进程时的登录会话请求固定路径。设备令牌留在 Flutter 的认证客户端。退出、换账号或进程断开都会结束旧流，不向新会话转发响应。
3. [AccountModelInference](../../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/model/cloud/AccountModelInference.java) 复用云端的并发许可、模型目录、供应商适配器和终态检查。服务端从账号档案选地址和密钥，不接受本机指定上游。模型输入不写入云端会话，不创建云端任务或执行工具。
4. [ModelExchange](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/model/ModelExchange.java) 只交换文本、模型思考片段、函数调用和文本回执。`complete` 之后才可采纳建议。缺失终态、版本失效或撤销登录时，不会回退到 Mac 直连。任务的本机账本继续负责预算与重试。

[LocalAgentProcess](../../../apps/flutter_client/lib/features/agent/local/local_agent_process.dart)在打开本机功能时按账号启动进程。发布版本只启动应用内的 `Contents/Helpers/donts-agent.app/Contents/MacOS/donts-agent`，不监听端口。每行一条 UTF-8 JSON。请求用 `id` 关联响应，任务事件另带会话、操作和任务号。模型流按 `callId` 单独分流，不进入界面任务事件。

| 操作 | 保证 |
| --- | --- |
| `hello`、`capabilities` | 先核对私有协议版本 6。目录探测返回 `workspaceIdentity` 和 `commandMode`（`none` 或 `shell`）。每次发送都要指定 `access`，只有选择 `execute` 时才附带 `commandMode=shell`。执行器复核目录身份和授权。权限不匹配时，先改回草稿并重新选择 |
| `list`、`get`、`send` | 断线先读取原记录，再按操作号与内容确认是否已经受理。未确认的消息留给用户选择重试或编辑。清理已确认的待发记录失败也应保留新草稿 |
| `history` | 从 `get` 返回的 `beforeOperationId` 向前翻 30 轮。游标对应的轮次不重复返回，结果按时间正序排列。没有更早记录时游标为空 |
| `compact` | 空闲对话可按操作号和可选的 `instruction` 压缩。模型处理时仍可翻页。成功后，后续模型请求使用摘要及此后的新轮次 |
| `resume`、`steerChild`、`cancelChild` | 恢复时重新提供匹配的模型和项目授权。追加指令和单停绑定原会话、原任务和指定分工 |
| `decide`、`cancel`、`delete` | 批准绑定到当前会话和一次性审批号。停止或超时后不可批准。重新连接时按业务回执恢复待确认操作。运行中拒绝删除会话，删除本机历史不会回滚项目文件 |

进程最多同时运行 4 段对话。审批挂起且没有运行中的后台分工时，其他对话可以使用这个名额。批准或恢复时重新申请名额。每段对话的主回合串行执行，后台读取可以继续进行。每轮最长 15 分钟，最多 24 次模型请求、80 次工具调用。单次模型输出上限、思考强度和超时来自账号档案，受剩余任务预算约束。摘要降档只使用当前模型支持的档位。后台结果唤醒原任务时延续原截止时间和已用额度。原文窗口最多 12 轮、24,000 个字符。窗口外最多补充最近 10 轮目标摘录与状态，未完成的流式半句话不能当作成功回执。

[LocalTaskBindings](../../agent-local/src/main/java/com/donts/backend/agent/local/LocalTaskBindings.java) 只在当前进程持有项目授权和外部连接。冷启动时先核对原账号、模型档案及配置版本、目录身份、命令能力与连接配置。重新授权后，`resume` 只请求恢复原检查点。未决定的操作从原工具参数重新预检并显示预览。已保存的决定沿原操作接续。重新启动不会代替用户同意，也不会重置截止时间和用量。

### 页面和模型分别读取哪些历史

以 35 轮对话为例，打开时显示第 6 至 35 轮，向上滚动才取第 1 至 5 轮。中间收到第 36 轮也不会移动旧游标。每轮用 `operationId` 定位，用户输入与助手回复共用该号，后台续答只有助手消息。页外未完成的分工仍可单独停止或追加要求。对于丢失发送回执的消息，`get` 可带 `pendingOperationId` 和 `pendingText` 直接核实是否已受理，无需翻遍历史。

[SqliteHistory](../../agent-local/src/main/java/com/donts/backend/agent/local/SqliteHistory.java) 按原目标的受理序号读取模型历史，和云端共用 [HistoryWindow](../../agent-core/src/main/java/com/donts/backend/agent/domain/task/model/HistoryWindow.java) 与 [ConversationContextBudget](../../agent-core/src/main/java/com/donts/backend/agent/application/conversation/ConversationContextBudget.java)。滚动不会改变模型输入。手动压缩可使用尚未翻到的早期消息。摘要与覆盖到的轮次一起保存，重启后仍可接续。原始消息继续保留。见[上下文与压缩](../../../docs/designs/agent-context-compaction.md)。

## 本机能力与限制

| 本轮授权 | 可用范围 |
| --- | --- |
| 无项目 | 文字对话、工具发现、`technical-writing` 和 `interactive-visual` 两个内置技能、交互演示 |
| 只读 | 另可 `list_files`、`search_files`、`read_file`。只接受相对路径，拒绝符号链接、隐藏项、已识别的敏感文件和越界访问。单个文本文件最多 1 MiB |
| 可编辑 | 另可用 `write_file` 在已有目录新建、`edit_file` 精确替换。每项变更预览最多 64 KiB，分别审批 |
| 可执行 | 仅在 [macOS 隔离探测](../../agent-local/src/main/java/com/donts/backend/agent/local/workspace/MacWorkspaceCommand.java)成功时另可用 `execute`。命令逐条确认，默认 30 秒，最长 120 秒。工具与审批预览说明本次命令模式，隔离探测失败时不提供命令工具 |

权限在每次发送后回到只读。首次未选目录的对话始终没有项目。系统目录授权失效后需要重新选择原项目。文件名过滤不能识别写在普通文档中的全部密钥，应只授权愿意提供给模型的工作区。

## Mac 应用如何运行 Shell

[Codex 的沙箱实现](https://github.com/openai/codex/blob/main/codex-rs/core/README.md#macos)和 [Antigravity 的终端沙箱](https://antigravity.google/docs/sandbox/)在 macOS 上都使用 Seatbelt 约束命令进程。DontsApp 保留了 Flutter 主应用的 App Sandbox 和 JVM 助手的继承权限。直接在这层沙箱里再次调用 `sandbox-exec` 会在执行脚本前失败。本机实测退出码为 71。

我们采用 [Apple 的应用内 XPC 服务](https://developer.apple.com/library/archive/documentation/MacOSX/Conceptual/BPSystemStartup/Chapters/CreatingXPCServices.html)分开两层职责。用户仍在原对话内批准命令。以 `/bin/sh verify.sh && cat result.txt` 为例，执行经过以下步骤。

1. 应用以 `--mac-app` 启动 Java。选目录和受理消息时，[MacAppShell](../../agent-local/src/main/java/com/donts/backend/agent/local/workspace/MacAppShell.java) 都走真实执行路径，用固定的无写入命令探测。只有返回预定内容和退出码，才显示 `shell`。Java 根据实际宿主固定启动方式。重试待发消息时必须核对所选的命令模式。
2. Java 把完整脚本、目录身份、调用号和超时绑定到单次审批。批准并记录后复核目录，启动包内 [DontsShell 客户端](../../agent-local/src/main/macos/Client.m)。客户端同样继承 App Sandbox。它校验签名父进程、当前目录的设备号与 inode，传递打开的目录和输出管道。客户端和服务用[签名要求](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements/)互验包内对端。
3. [私有 XPC 服务](../../agent-local/src/main/macos/Service.m)由系统按需启动，使用当前用户身份和 Hardened Runtime。它独立签名，不继承主应用的 App Sandbox。没有常驻服务、监听端口、管理员授权或全局注册。[执行器](../../agent-local/src/main/macos/Execute.m)只允许固定入口 `/usr/bin/sandbox-exec` 加载编入服务的[权限规则](../../agent-local/src/main/resources/local/shell.sbpl)，然后交给 `/bin/sh -P -c`。外部不能替换策略、程序和环境。脚本由 Shell 解析。
4. 每次调用有独立的进程组、临时 HOME 和 TMPDIR。固定 PATH 优先使用 `/Library/Developer/CommandLineTools/usr/bin`，再用 `/usr/bin:/bin`。禁止网络。允许读系统库和指定工具链，读写项目与本次临时目录。隐藏项和[敏感名称](../../agent-local/src/main/resources/local/private-name.regex)受保护。用户安装的工具与缓存可能不可用。命令仍能读取普通文件中未识别的隐私信息。只应授权可信项目。
5. Java 持续排空输出，裁剪后交给模型。进程退出码通过独立管道返回。服务运行期间复核目录身份。项目被替换、取消、连接中断、超时和前台进程退出都会触发进程组清理。取消时客户端在原连接上通知服务，Java 持有项目锁限时等待清理回执。未取得确定回执的操作按结果待核实处理。超时后即使重启仍显示超时原因，不自动重放。执行记录不另存命令或输出，消息正文可能包含它们。

脚本可改删项目文件，批准整条命令后不会分别请求文件写入授权。审批冻结了命令文本与项目身份，不会冻结脚本文件或它调用的程序内容。命令结束后不会回滚磁盘变更。

普通 Shell 不读取 `.git`。仅应用内的 `execute` 支持可选布尔参数 `git_read`。设置为 `true` 时，权限、命令、目录和超时一并绑定到本次审批。审批事件和持久化的操作记录都有 `gitRead: true`，不改变本轮其他调用。允许读历史意味着也能读到已提交后删除的内容，输出仍会交给模型。

获准后，[只读策略](../../agent-local/src/main/macos/git-read.sbpl)禁止写入整个项目，额外开放根仓库的 HEAD、索引、部分引用和对象文件。两个阶段共用截止时间。先在受限进程中运行固定的[准备脚本](../../agent-local/src/main/macos/git-view.sh)，仅在本次临时目录建立 Git 视图。再锁住视图和包装命令，由另一受限进程执行用户批准的脚本。可在根目录调用 `git status --short`、`git diff` 和 `git log`。只读约束由系统沙箱执行，即使调用其他命令也不能写入项目。

不暴露仓库配置、钩子、远程引用目录或用户配置。隐藏文件和部分引用不可读，状态、忽略规则及差异可能与终端不同。指向其他目录的 `.git` 文件和缺少命令行工具的环境返回 `command_git_unavailable`，不会改用普通 Shell 重放。

单次命令也可用 `runtime` 申请 `java` 或 `node`，与只读 Git 互斥。Java 内部以 [ShellAccess](../../agent-local/src/main/java/com/donts/backend/agent/local/workspace/ShellAccess.java) 绑定权限和审批。客户端只传固定枚举值。只有批准后，[XPC 服务](../../agent-local/src/main/macos/Runtime.m)才从标准目录查找程序，校验真实路径与签名。`SecStaticCodeCheckValidity` 检查 `anchor apple generic`，Java 同时验证 `java` 和 `javac`，Node.js 验证 `node`。自签名、临时签名和指向其他安装的链接不满足要求。服务不能接收模型指定的安装路径或环境变量。找不到时返回 `command_runtime_unavailable`。

- [Java 权限](../../agent-local/src/main/macos/java.sbpl)覆盖用户或系统 `Library/Java/JavaVirtualMachines` 下 JDK 的 `java`、`javac`、必要的运行库和系统版本信息。
- [Node.js 权限](../../agent-local/src/main/macos/node.sbpl)查找 `~/.nvm/versions/node` 下的 Node 或独立安装的 `/usr/local/bin/node`，开放对应程序及内置测试依赖的系统信息，包括主机名。

两种权限都只允许查询已授权路径上层目录的元数据，不能借此列出目录或读取相邻文件。项目仍可写，个人包缓存和全局依赖不会随工具链自动开放。

隔离探测失败时不提供命令能力。原操作号只允许核对同一输入的回执。改变命令模式或授权范围时必须使用新操作号，重新确认权限。

## 本机长期记忆

本机工具使用 [MemoryToolProtocol](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/memory/MemoryToolProtocol.java) 的个人偏好动作、校验和回执。云端额外支持历史任务查询。[LocalMemory](../../agent-local/src/main/java/com/donts/backend/agent/local/LocalMemory.java) 按账号、项目路径与目录身份过滤，未选项目时只读同组条目。主任务绑定时已启用、当前开关仍开启的情况下，每次模型请求前经 [PersonalMemoryContext](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/memory/PersonalMemoryContext.java) 临时注入召回内容。两端主任务由 [SelectedTaskModel](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/model/SelectedTaskModel.java) 在取得并发许可后读取当前偏好。没有输出的请求重试时，从原始历史重新构造上下文。关闭开关会中止后续召回。若绑定时未启用，在运行中打开不会为当前绑定补上工具。子任务和摘要压缩不注入这份偏好。

模型提议新增或更改正文、主题、适用场景时，每个新值都必须是本轮用户原话的单行连续片段。在本机消息长度上限内按清洗后的完整消息核对，独立段落位于长消息中部也能命中。引用块、代码围栏、凭据行不会作为原话。更正时可省略原有主题或场景。更正、遗忘也需要独立批准。同一项目和场景里重复保存同一主题时，返回 `UNCHANGED` 和现有修订号。助手可以据此申请更正，不能直接覆盖。其他主题下已有相同内容时，仅提示未新增。

[本机记忆管理](../../../apps/flutter_client/lib/features/agent/local/local_agent_memory.dart)使用私有 `memory` 请求，支持 `list`、`settings`、`correct`、`forget`、`clear`。启停与清空校验整个账号的修订，更正和遗忘校验单条修订。[SqliteMemory](../../agent-local/src/main/java/com/donts/backend/agent/local/SqliteMemory.java) 在账号业务库内保存最多 256 条偏好。关闭不会清空，也不会同步到云端。

云端另外提供知识库、附件、云端账号记忆、自定义技能、MCP OAuth 与写提案、定时运行。本机支持应用运行期间的后台分工，未启用视觉输入。

## 本机 MCP

[本机连接表单](../../../apps/flutter_client/lib/features/agent/local/local_agent_mcp.dart)只保存一个固定的公网 HTTPS 地址、1 至 16 个完整的原生工具名和可选的专用 Bearer。只有发送前勾选才会附加到私有 `send.mcp`。原任务自动接续仍用受理时绑定的连接，外发调用逐次确认。换连接或删除钥匙串条目不会取消同进程已受理的工作，停止要指定原任务。不传应用登录令牌、云端连接或模型密钥给 MCP。待发文件只增加随机连接版本，连接或凭据修改后该版本失效。无论是否选择项目，外部查询都不会改变项目访问权限。

1. [LocalMcp](../../agent-local/src/main/java/com/donts/backend/agent/local/mcp/LocalMcp.java)离线校验配置。模型只得到连接名 `local` 和用户选择的工具名。例子中的 `tool_search` 需指定 `connectionId=local`、`kind=read` 和 `query=microsoft_docs_search`。用户批准 `mcp_discover` 后才连接、初始化并读取目录。
2. [McpReadClient](../../agent-local/src/main/java/com/donts/backend/agent/local/mcp/McpReadClient.java)通过共享的 [BoundedMcpHttpClient](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/mcp/transport/BoundedMcpHttpClient.java) 发起 Streamable HTTP 请求。核对并固定公网解析地址，按原域名校验 TLS。拒绝重定向、系统代理、内网与保留地址。默认使用系统解析，若网络返回 `198.18.0.0/15` 等合成地址，将拒绝连接。仅支持有界 JSON 与 SSE 应答，目录最多 20 页、256 项、1 MiB。要求工具明确声明只读且无破坏性标记。服务端指令、示例和未授权的工具不会注入模型。
3. `mcp_call` 仅支持 `mode=query`。本机按筛选出的输入定义检查实际参数，显示服务地址、工具名和完整外发内容。只有批准该次操作才重新读取目录并验证定义。两端复用 [McpCallGuard](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/mcp/McpCallGuard.java) 在实际派发处核对目标和参数。更改定义、改投地址、审批过期或拒绝均不能沿用授权。单次审批后的执行预算为 30 秒。
4. 业务操作记录保存操作种类、工具名、摘要和结果状态，不保存连接配置、原始参数或工具响应。为恢复挂起调用，Durable 检查点可能含原始工具参数和模型上下文。对话正文可能引用用户输入与外部结果。查询已派发而未取得可验证的响应时标为结果待核实，不自动重发。删掉本机连接不会撤回已发出的请求。

默认不启用外部 DNS。只有用户为该连接选择 `publicDns=true`，且本次审批写明解析方并获准时，[McpPublicDns](../../agent-local/src/main/java/com/donts/backend/agent/local/mcp/McpPublicDns.java)才会向固定的 [Cloudflare 1.1.1.1](https://developers.cloudflare.com/1.1.1.1/encryption/dns-over-https/make-api-requests/dns-json/) 查询服务域名的 A 和 AAAA 记录。该独立请求不含端点路径、MCP 查询或认证信息。只允许合法的公开注册域名，IP 字面量不启用此选项。校验问句和别名链，拒绝截断、无结果及混入私网或保留地址的应答。本次握手和调用使用核对过的同一组公网地址。解析失败不会自动切换，系统、模型和云端的解析不变。更改地址会重置该选项，更改解析方式会使旧待发授权失效。

本机不启动 stdio 服务，也不接收远端写入、OAuth 或连接扩权请求。云端流程见[远程 MCP 连接](../../../docs/designs/agent-mcp-connections.md)。

## 只读子任务

[DelegatedTaskEngine](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/delegation/DelegatedTaskEngine.java) 解码主模型提交的分工并立即返回受理回执。[SuperAgentRouter](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/superagent/SuperAgentRouter.java) 通过 `AgentScopeAdapter.forHarness` 注册 `AsyncSubagent`，向已获准的工作发出 `start_job`，无需另一次供应商请求。AgentScope Durable Job 负责执行、追加、停止、检查点和完成通知。

[DelegationAdmission](../../agent-core/src/main/java/com/donts/backend/agent/domain/task/delegation/DelegationAdmission.java) 统一核对调用号、分工内容和顺序。批内重复会被拒绝，已在运行的相同工作沿用原分工，尚未汇报的结果先返回进度，汇报过的相同工作直接返回摘要。只有新分工才启动 Job。

每批 1 至 3 项，同一目标累计最多 9 项，每项最多 12 轮。两端使用[同一预算规则](../../agent-core/src/main/java/com/donts/backend/agent/application/task/port/TaskBudgetStore.java)。即使只剩两次请求，分工和自动压缩也只能再取一次，必须留下主模型的一次完整回答额度。

[LocalDelegation](../../agent-local/src/main/java/com/donts/backend/agent/local/LocalDelegation.java) 给每项分工单独的输入、上下文和项目授权。子任务不继承父对话、记忆或其他分工内容。未选项目时只能基于输入分析。已选项目时只能使用父任务已获准的列目录、读文件和搜索工具。子任务的读取不能代替父任务编辑前的版本检查。不能执行命令、联网使用外部工具、提议写入或再委派。云端任务的全局只读策略仍然禁止委派。

每项分工由 `child` 事件更新。`steerChild` 把用户的补充发送到原分工。`cancelChild` 先记下停止意图，再请求框架取消。其他项照常进行。晚到的用量可以补记，旧进度不能恢复已停止的任务。终态与重启后的历史返回 `children`，包括序号、短标题、状态、已读路径和用量。每项用量已计入原任务合计。

两端共用 [SuperAgentJobs](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/superagent/SuperAgentJobs.java) 生成追加和停止的命令号。重试同一指令不会再开一个 Worker。主答正常交付时，未结束的分工继续运行。主任务被取消或受阻时，还要通知框架中断正在等待的子模型。已发出但没有可信回执的请求保留在已用请求数中，不补造 Token 数。

各项结束后，有可用结果时，宿主按原分工顺序合并并唤醒原会话的主循环一次。全部停止不会再产生主答。结果超过 4,000 个码点时标记截断，桌面端不提供云端全文引用。需要写文件时，主 Agent 仍须在原项目内核验版本并申请批准。见[三项核对后保存一篇文章](../../../docs/designs/agent-subagents.md)。

## 本机数据库和执行检查点

账号目录位于 `agent-local-v1/<scope>`。[LocalDatabase](../../agent-local/src/main/java/com/donts/backend/agent/local/LocalDatabase.java) 在进程内持有写锁，校验 SQLite 应用标识和版本，按版本顺序执行建表和更新脚本。每个账号独立使用一个 `agent.db`。[SqliteConversations](../../agent-local/src/main/java/com/donts/backend/agent/local/SqliteConversations.java) 保存会话、消息、分工和操作回执，个人偏好也保存在同一账号库中。Java 进程与 Flutter 通过私有管道逐行传递 JSON 消息。

[LocalState](../../agent-local/src/main/java/com/donts/backend/agent/local/LocalState.java) 为每段对话打开独立的 `<conversationId>.durable` 目录。AgentScope `LocalBackend` 在这里保存执行线程、检查点和后台 Job。业务库用原任务号和操作号核对受理与回执，框架恢复不能绕过原批准。

业务库启用 WAL 和完整同步。会话、任务、轮次、步骤、审批回执、子任务、个人记忆、设置与摘要分别存储。追加消息和更新回执在短事务里检查会话修订号。记忆修改和批准成功的回执同事务写入，两端通过 [PreferenceChange](../../agent-core/src/main/java/com/donts/backend/agent/domain/memory/service/PreferenceChange.java) 判断主题重复、版本冲突、更正和遗忘。删除会话先记录删除意图，再清理该会话的框架目录和业务记录。删除不会清空账号记忆。

[分工受理记录](../../agent-local/src/main/resources/local/db/V7__delegation_calls.sql) 保存每次调用的指纹和有序分工号，与创建分工同事务提交。业务表只保存查找和展示需要的投影。重试时按同一个受理号向 Durable 核对任务，无需复制框架的队列或检查点表。

[SqliteModelContext](../../agent-local/src/main/java/com/donts/backend/agent/local/SqliteModelContext.java) 用当前模型凭据为已验证的供应商上下文计算指纹，范围限定在原会话、操作、供应商和模型。业务库只记录指纹。检查点中的供应商上下文只有通过匹配后才可回传，不能凭模型名复用其他凭据的签名。工具步骤依靠原调用号接收恢复后的回执，目录查询需要审批时也只有一条最终记录。

## 随包运行时与签名

[构建入口](../../scripts/build-local-agent.sh)在 Apple 芯片 Mac 上使用 JDK 25。`agent-local` 和业务服务器分别打包。`jpackage` 生成 `donts-agent.app`，启动器固定主类 `LocalMain`，从自己包中加载 JVM。用户无需安装系统 JDK。

1. 按 Maven 的 `runtime-classpath` 复制实际提供的 JAR，保持加载顺序。[local_modules.py](../../scripts/local_modules.py) 对照 `agent.jar` 的 Manifest 核对集合。缺 JAR、重名或多带依赖都会中断构建。
2. `jdeps` 按 Java 25 扫描整个类路径，覆盖由 ServiceLoader 发现的适配器。先生成 `target/jdeps-missing.txt`。自有类、JDK 类型和交付包中缺失的类会导致失败。未随包交付的第三方可选组件和 JetBrains 注解引用有单独诊断。要结合实际使用路径审查警告，静态扫描无法证明反射路径都可用。
3. 把 `--print-module-deps` 的结果传给 `jpackage --add-modules`。它调用 `jlink` 剔除命令、手册、头文件和调试信息并压缩。没有手写的 JDK 模块清单。构建日志中的 `jlink roots` 与生成物 `Contents/runtime/Contents/Home/release` 中的 `MODULES` 分别表示根模块和包含传递依赖的最终集合。
4. SQLite 的 arm64 动态库放在 `Contents/app`，签名后从包内加载。脚本先运行生成物的离线恢复测试，再替换目标构建产物。[Flutter 嵌入与签名](../../../apps/flutter_client/scripts/macos_agent.sh)覆盖动态库、JVM、`jspawnhelper` 和启动器。XPC 客户端检查的是已签名的包内 Agent 启动器。单独在终端运行 Maven JAR 无法证明应用内命令可用。

[macOS 构建流水线](../../../.github/workflows/build-flutter-macos.yml)执行打包、隔离验收和嵌入检查。切换 SDK 版本后，先对照缺依赖报告，再在生成的 JVM 中验证审批重启、模型和外部工具。发布签名、Apple 公证和真机安装各自需要单独的证据。

## 验证入口

| 想确认什么 | 对照哪份用例 |
| --- | --- |
| 共享库能独立运行，缺少必需能力时提前拒绝 | [AgentRuntimeTest](../../agent-core/src/test/java/com/donts/backend/agent/embedding/AgentRuntimeTest.java) |
| 业务收尾被围栏拒绝、挂起前框架停止重试 | [云端执行权与收尾](../../agent/src/test/java/com/donts/backend/agent/infrastructure/engine/durable/cloud/CloudTaskAdapterTest.java) |
| 分工提前结束、接续首次投递失败、主任务受阻后中断 Worker | [重领与补投](../../agent-local/src/test/java/com/donts/backend/agent/local/LocalRecoveryTest.java) · [分工生命周期](../../agent-local/src/test/java/com/donts/backend/agent/local/LocalDelegationTest.java) |
| 重投、压缩、审批、取消、交错提问和原任务续答 | [ConversationContract](../../agent-core/src/test/java/com/donts/testing/agent/ConversationContract.java) 在 [SQLite](../../agent-local/src/test/java/com/donts/backend/agent/local/LocalConversationContractTest.java) 与 [PostgreSQL](../../backend-app/src/test/java/com/donts/backend/integration/AgentConversationContractAcceptanceIT.java) 运行 |
| 待确认让出名额，重新授权、重复决定和未知结果 | [本机审批生命周期](../../agent-local/src/test/java/com/donts/backend/agent/local/LocalApprovalLifecycleTest.java) · [本机会话与项目隔离](../../agent-local/src/test/java/com/donts/backend/agent/local/LocalConversationTest.java) |
| 应用恢复后不能批准失效的操作 | [Flutter 本机审批](../../../apps/flutter_client/test/features/agent/local_agent_approval_test.dart) · [云端 HTTP 验收](../../backend-app/src/test/java/com/donts/backend/integration/UnifiedAgentIT.java) |
| 同一生成物的签名、项目命令、真实模型和中途重启 | [随包 JVM 验收](../testing.md#本机-agent-与随包-jvm) · [云端端到端场景](../testing.md#agent-端到端与专项场景test_agentpy) |

用真实模型时只选专用账号、专用测试库和临时项目。强制退出时可能有已经发出却没有用量回执的请求。记录尝试数与已结算数，不用零补齐缺失用量。
