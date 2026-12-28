# 一次 Agent 改稿，前后端怎样配合

[文档](README.md) / [个人 Agent](internal-agent.md) / 通信协议　·　[接口速查](agent-runtime.md#核心接口速查)　·　[完整报文](examples/agent-edit.json)

你在电脑上请云端 Agent 修改一篇文章，合上电脑，过了几分钟在手机上点「确认」。文章已经保存，聊天窗口却还显示「排队中」。这是哪里出了问题？

**这两件事可以同时成立。** 文章由知识库保存，任务还要带着保存回执继续运行，才能回答你。要看懂这套协议，先分清三种结果。

| 想知道什么 | 看哪里 | 在这个例子里 |
| --- | --- | --- |
| 要求发出去了吗？ | 发送响应的 `data.resolution` 和 `data.task.id` | `task_created`，后台已接单 |
| 文章真的改了吗？ | 确认响应的 `data.status` 和 `data.receipt.revision` | `applied`，保存为第 8 版 |
| 这次改稿答复了吗？ | 原任务的 `status` 和 `answer` | 从 `queued` 回到 `running`，本例没有后台分工，答复后为 `completed` |

**先看这段对话在哪里运行。** 云端对话可以跨设备审阅。Apple 芯片 Mac 还可以选择本机对话，修改已授权项目里的文件。两种对话在同一侧栏展示，各自保存。模型调用都经过服务端。下面先走一遍云端的 HTTP 和 SSE，再看[本机怎样区分每一轮](#本机怎样区分每一轮)。

## 先看一条完整路径

接着 [Pi Agent 的源码笔记](examples/pi-agent-loop.md)，我们请 DontsApp 修正第 7 版里的一句话。这次只生成一份文档提案，使用默认审批。图里把电脑和手机合在同一列，每台设备各自订阅会话。

![客户端取快照、订阅 SSE、发送消息。后台任务暂停等待审批，保存后重新入队，随后返回回答和完成状态。](assets/agent-protocol.svg)

**HTTP 提交操作，SSE 传递变化，快照回答「现在是什么样」。** 发送、确认、取消都需要各自的回执，适合单独发 HTTP 请求。后台进度只需要从服务端推向客户端，用一条会话级 SSE 连接就能观察多轮任务。

执行进度保存在数据库里。关闭标签页会断开这台设备的观察连接，后台任务仍可运行。另一台设备只要拿到当前快照，就能接手审阅。

图中只画了一种到达顺序，省略了工具进度、心跳和连接轮换。HTTP 响应和 SSE 走不同连接，前端可能先看到事件，稍后才拿到发送回执。

## 第一步，发送一条消息

打开已有会话时，客户端先请求 `GET /conversations/{id}/snapshot`。假设快照的 `sequence` 是 40，接着订阅 `GET /conversations/{id}/events?after=40`。两次请求之间如果产生了第 41 条事件，订阅仍能读到它。下文的路径都省略了 `/api/v1/agent` 前缀。

现在向 `POST /conversations/{id}/messages` 发送这条消息。

<!-- openapi POST /api/v1/agent/conversations/{id}/messages -->
```json
{
  "operationId": "00000000-0000-4000-8000-000000000011",
  "action": "new_task",
  "content": "请修正《Pi Agent 的工具调用循环》里关于 turn_end 的假设，保留时序图。",
  "expectedApprovalMode": "default"
}
```

服务端在同一事务里保存用户消息、创建排队任务并关联两者，同时记下待提交给执行框架的输入。事务提交后按会话交给 AgentScope Durable 执行。即使进程在这两步之间退出，重启后仍能按原任务补交。[后台调度与恢复](../backend/docs/agent-runtime.md#交接重启与写入安全)说明如何避免重复执行。

用报文中 UUID 的末两位来认这几个对象。

| 对象 | 这次的标识 | 用来回答什么 |
| --- | --- | --- |
| 会话 Conversation | `conversationId` 尾号 01 | 这条消息属于哪段对话？事件序号只在这段对话里比较。 |
| 消息 Message | `userMessage.id` 尾号 02 | 用户发了什么？发送回执和 SSE 都能带回同一条消息。 |
| 任务 Task | `task.id` 尾号 03 | 谁在执行？审批前后仍是这个任务，可能多次请求模型。 |
| 事件 Event | `sequence` 从 41 开始 | 自上次同步以来发生了哪些变化？一条消息能引出多条事件。 |

这里还有一个客户端自己生成的 `operationId`，尾号 11。发送超时、结果未知时，用原操作号和原请求内容重试。改了内容再发属于新操作。同一操作号复用不同请求会发生冲突。

<details>
<summary>为什么 HTTP 和 SSE 都回了消息，页面上却只有一条？</summary>

假设第 41 条 `message` 先到，前端可以先显示用户说的话。此时消息里的 `linkedTaskId` 可能还为空。第 42 条 `task` 通过 `triggerMessageId` 指回消息，HTTP 回执也会带回已关联的消息和任务。

Web 按消息 ID 补全关联，按任务 ID 合并任务。如果 SSE 已经把任务推进到 `running`，迟到的 `queued` 回执不会覆盖它。HTTP 响应里的 `sequence = 42` 也不能证明本机已经消费完前两条事件。见 [mergeMessageReceipt](../apps/web/src/features/personal-agent/runtime/task-stream-reconcile.ts)。

</details>

## 第二步，在手机上确认修改

任务开始后，Agent 读文章、定位段落，生成一份 `document_edit` 提案。此时任务状态是 `waiting_confirmation`，提案状态是 `pending`，文章仍是第 7 版。框架把原回合留在会话队首，释放执行权，等待用户决定。

手机打开会话，从快照里看到待确认任务，按提案 ID 调用 `GET /proposals/{id}` 读差异。点确认时，向 `POST /proposals/{id}/confirm` 提交一个**新的操作号**，并原样带回这份提案的 `digest`。

<!-- openapi POST /api/v1/agent/proposals/{id}/confirm -->
```json
{
  "operationId": "00000000-0000-4000-8000-000000000012",
  "digest": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
}
```

`digest` 标识你看过的候选改动，`baseRevision` 标识它基于哪一版原文。摘要由服务端提供，客户端不需要重算。下表中的两种结果都可能通过 HTTP 200 返回。

| 确认时的原文 | 提案结果 | 任务接下来怎样 |
| --- | --- | --- |
| 仍是第 7 版 | `applied`，回执中的 `revision` 为 8 | 最后一项审批已解决，原任务重新排队，下一次执行读回执继续回答 |
| 另一台设备先保存了第 8 版 | `conflicted`，旧提案没有写入 | `blocked`，原因是 `revision_conflict`。要重新读新版再改 |

如果点确认后断网，先用**尾号 12 的确认操作号**调 `GET /operations/{operationId}` 核实结果。尾号 11 属于发送消息，查不到这次确认。回执里的 `receipt.operationId` 来自知识库的编辑操作，本例尾号为 13。

重试时保留原确认号、提案和摘要。对已应用的文章提案再次确认，只会返回已有结果，文章仍是第 8 版，除非另有修改。已拒绝的提案再次拒绝也只回显已有决定。同一操作号不能换提案、改摘要或改为另一种决定。要判断文章现在的版本，请重新读正文。

## 第三步，把事件拼成一轮回答

回到电脑上看这次执行。下面的序号与[示例 JSON](examples/agent-edit.json)一一对应。示例只保留讲解需要的事件，真实会话还会穿插工具进度、用量或标题更新。

| 序号 | `kind` | 客户端如何处理 |
| --- | --- | --- |
| 41 → 42 | `message` → `task` | 显示用户消息，关联排队任务 03 |
| 43 → 44 | `task` → `approval` | 任务开始执行，随后展示提案 04，等待决定 |
| 45 | `approval` | 提案变成 `applied`，文章已保存。任务回到 `queued`，等待继续回答 |
| 46 | `task` | 同一任务再次进入 `running` |
| 47 → 48 | `message_delta` | 两段文字属于同一条流式消息 05，按顺序追加 |
| 49 | `message_closed` | 消息 05 不再追加文字，任务仍为 `running` |
| 50 | `result` | **这次的任务状态是 `completed`。** 显示最终回答 |

客户端按 `payload.task.status` 更新任务。收到第 45 条回执时可以显示“已保存第 8 版”，此时任务仍在排队。第 50 条的 `completed` 表示这一轮已经答复。判断是否还有后台分工，要再看任务的 `delegatedTasks`。

<details>
<summary>展开第 47 条 SSE 原始帧，看看一小段文字怎样到达前端</summary>

```text
id:47
event:message_delta
data:{"schemaVersion":2,"eventId":"00000000-0000-4000-8000-000000000047","conversationId":"00000000-0000-4000-8000-000000000001","taskId":"00000000-0000-4000-8000-000000000003","sequence":47,"occurredAt":"2026-12-12T02:00:14Z","kind":"message_delta","payload":{"messageId":"00000000-0000-4000-8000-000000000005","text":"已保存第 8 版，"}}

```

一帧以空行结束。外层 `id` 是会话事件序号，里面的 `eventId` 是事件 UUID。`payload.messageId` 指向正在增长的回答片段，和用户输入的消息 02 分开。

服务端把正文增量写入流式消息记录，同时写入事件。前端用相同的 `messageId` 追加第 48 条的「时序图保持不变。」。正常收到 `message_closed` 后，这段文字移入已结束的消息列表。如果 `payload.discarded = true`，则撤掉这段候选文字。思考摘要走独立的 `thinking_delta`，不拼进回答正文。

带[交互演示](designs/agent-interactive-answers.md)的任务仍使用原来的回答字符串。模型只提交工具参数。完成交付检查后，服务端将已校验的 `dontsapp-interactive` 围栏附在最后，作为正文增量写入同一条消息，最终回答包含相同的后缀。围栏内为一行 UTF-8 JSON，`version` 为 1。[共用样例](../contracts/agent/interactive-answers.json)的第一项展示步骤，第二项展示数值。客户端等回答完成后才解析最后的独立围栏，复制或追问时只取可读正文。截断、版本未知或结构不合规时隐藏保留块，其他普通代码示例照常显示。

</details>

### 读文章失败后，怎么知道重试是否成功

打开任务的 `execution-items`，按时间顺序看每次工具调用。下面摘出一次隔离验收中的三个字段。第一次读取找不到可访问的文档，第二次读取成功，之后才执行编辑。

```json
[
  { "name": "read_doc", "status": "failed", "errorCode": "not_found" },
  { "name": "read_doc", "status": "completed" },
  { "name": "edit_doc", "status": "completed" }
]
```

原生工具通过[框架元数据](../backend/agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/NativeToolFailure.java)声明错误码和是否需要修正输入。[时间线](../backend/agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/trace/ToolExecutionTrace.java)按工具终态记录结果，普通失败没有专用码时记为 `tool_returned_error`。即使文件正文里有 `{"status":"needs_correction"}`，一次成功的读取仍然是 `completed`。客户端按执行项状态展示过程，按正式回执判断写入是否生效。

## 换条路径，任务会停在哪里

图里的七个状态都属于 **Task**。沿着琥珀色箭头走一次，就能看到刚才的任务为什么经过两次排队。图中以普通对话任务为例，收集整理和文章改图等固定工作流确认后可以直接完成。

![任务状态机。排队后执行，可能完成、受阻、等待审批或进入停止中。确认后重新排队，受阻任务符合条件时可恢复，停止收尾后已取消。](assets/agent-task-states.svg)

- **补充要求**。对允许引导的任务发送 `steer`，推进目标修订 `goalRevision`，作废旧的待审提案。执行中可以先保持 `running`，旧执行收尾发现目标变化时重新排队。等待确认时补充则直接重新排队。文章的 `baseRevision` 与这个数字无关。
- **拒绝或过期**。本例的文章提案被拒绝、过期或发生版本冲突后，任务受阻。先前已提交的其他修改会保留。能否继续以 `canResume` 为准，允许时发 `resume` 开启新预算轮次。
- **主动停止**。运行中的任务先进入 `stopping`，后台收尾后变为 `cancelled`。排队、待确认和受阻任务在允许取消时可直接取消。首答已经交付、还有分工待处理时，停止整组也可直接进入 `cancelled`，首答保留。
- **修改最近一条消息**。重新运行会产生新的任务 ID，旧任务通过 `supersededByTaskId` 指向它。

任务的可选字段 `modelName` 来自该任务绑定的模型版本。切换默认模型后，历史任务仍显示原模型。字段缺失时省略，不能用当前设置推断。

收到 `cancelled` 后这轮已结束。`blocked` 且 `blocker=execution_stopped` 时也显示已停止，能否继续由 `canResume` 决定。回答是否已经产生要看这轮可见的助手正文。仅有工具执行记录时还没有回答。文件和文章仍以各自的回执判断是否交付。

## 后台分工怎样唤醒原任务

假设任务 03 把源码和事件记录分给两个只读子任务，先回答「已交给后台核对」。此时 `task.status` 可以是 `completed`，而 `delegatedTasks` 里仍有 `running`。保持会话订阅，用户可以继续发问。

| 用户操作 | 云端请求与结果 |
| --- | --- |
| 只让核对源码的子任务补上行号 | `POST /tasks/{id}/delegated/{childId}/steer`，传 UUID 格式的 `operationId` 和 1 至 4,096 个字符的非空白 `content`。返回该子任务摘要。回执丢失时沿用原操作号与原文，已结束的子任务拒收新指令。 |
| 停止其中一项 | `POST /tasks/{id}/delegated/{childId}/cancel`。其他子任务继续，仍可能唤醒主任务。 |
| 停止整组 | `POST /tasks/{id}/cancel`，路径使用任务 03 的 ID。即使主答已完成，仍可停止剩余分工和未执行的唤醒，已交付的答复保留。 |

同批分工全部结束且至少一项有可用结果时，服务端复核原任务、授权和剩余预算，再接续任务 03。主 Agent 可以继续调用工具、提交审批或再次委派。整批都没有可用结果时，不会单独唤醒主 Agent。

假设首答后你又问“什么是 SSE？”，服务端在分工汇报到达前受理了这个新问题。正常顺序如下。

| 时间线 | 客户端应当保留什么 |
| --- | --- |
| 第一次提问、首答 | 任务 03 的原始目标和「已交给后台核对」 |
| 第二次提问、回答 | 新任务自己的问题、进度和答复。若它在等审批，先处理这份审批 |
| 第一项任务继续 | 任务 03 沿用原授权和用量，依据分工结果继续改稿。新的回答或审批排在后面，不生成用户消息 |

有已交付正文时，接续开始的 `message` 事件同时携带 `payload.message` 和 `payload.task`。前者以 `role=assistant`、`kind=background_reply` 保存原答和答复时间，`linkedTaskId` 指向任务 03。后者仍是任务 03，`wakeStartedAt` 标出本次接续的开始时间。**客户端要同时更新消息和任务。** 按消息 ID 去重，原问题和首答留在原位，将新进度与审批放到接续时间。重取快照时也按此规则重建，避免把上次的流式正文拼到新回答里。

断线时若已经收到了原答归档，重连后同一条消息只显示一次。若恰好漏掉归档事件，以新快照里的 `background_reply` 和同一任务的 `wakeStartedAt` 重建顺序。参见[云端接续与原答归档](../backend/agent/src/main/java/com/donts/backend/agent/infrastructure/persistence/task/TaskLeaseCoordinator.java)和[客户端的后台分工操作](agent-frontend.md#跟进后台分工)。

## 如果刚读到第 47 条就断线

手机和电脑各自记住已经应用到本机的序号。电脑只读到「已保存第 8 版，」时，手机可能已经看到了完整回答。重新连接时有两条安全路径。

1. **本机保留了截至第 47 条的完整状态。** 用 `after=47` 续订，从第 48 条开始追加。重复的 47 直接忽略。如果直接收到了 49，说明漏掉一段，停止拼接并重取快照。
2. **页面已刷新，或游标已失效。** 先取新快照。假如快照已经到 50，就直接显示完整结果，从 `after=50` 继续。不要把旧的半句再拼一次。

正常轮换连接可以沿用当前序号。Web 在观察异常后会重读快照，Flutter 在普通网络错误后可沿用现有状态重连。两个客户端遇到序号缺口、协议版本不支持或订阅返回 `409` 时都会重取快照。遇到 `401/403/404` 时停止重连，处理登录或访问权限。

<details>
<summary>心跳、错误帧与未来事件类型怎么处理？</summary>

- 订阅使用 Bearer 请求头。服务端空闲时约 15 秒发送 `heartbeat`，一条连接约 24 秒轮换。心跳里的 `sequence` 只报告游标，不消耗业务序号。
- 已建连后发生异常，服务端可能发送只有 `{"code":"agent_resync_required"}` 的 `error` 控制帧。此时重新同步。带完整事件信封的业务 `error` 则按任务状态和阻塞原因展示。
- 当前事件信封是 `schemaVersion: 2`。Web 和 Flutter 遇到未知 `kind` 或序号缺口时都重新取快照，不越过未理解的事件推进游标。传输层的 `heartbeat` 可跳过。新增事件要用同一份样例回放两端。

</details>

## 本机怎样区分每一轮

在 Mac 上把原始记录放进已授权项目，请助手核对资料并保存 `note.md`。权限选「可编辑」。仍然可以在首答后另问“什么是 SSE？”。这段对话的进度和审批只在原 Mac 上可用。

[Flutter](../apps/flutter_client/lib/features/agent/local/local_agent_process.dart)通过私有管道与[随包 Java 进程](../backend/agent-local/src/main/java/com/donts/backend/agent/local/LocalHost.java)通信。`hello` 返回版本 6。每行是一条 UTF-8 JSON，请求和响应通过 `id` 配对，轮次事件另带 `conversationId`、`taskId` 和 `operationId`。请求回执和任务事件可以交错到达。

**一次模型生成另用 `callId` 配对。** Java 发出 `modelRequest`，[Flutter](../apps/flutter_client/lib/features/agent/local/local_model_transport.dart) 用当前服务地址和登录凭据请求 `POST /api/v1/agent/model-invocations`。服务端按账号校验 `profileId` 和 `version`，用 SSE 返回 `chunk` 和最终的 `complete` 或 `error`。Flutter 通过 `modelFrame` 逐条回传，收到 `modelCancel` 时取消对应的 HTTP 请求。半截流不能当作完整工具调用。登录凭据、供应商密钥都不进管道。详见[模型流时序](../backend/docs/designs/agent-core.md#本机执行怎样请求模型)。

| 本机时间线 | `taskId` | `operationId` | 消息 |
| --- | --- | --- | --- |
| 要求核对并保存文件 | A | 甲 | 用户要求和助手首答 |
| 另问 SSE 的含义 | B | 乙 | 新问题和它自己的回答 |
| 核对完成后接续 | A | 丙 | `wake` 开始新的助手回合，可能再出现文件审批 |

表中的字母和汉字代指不同的 UUID。云端按消息 ID 保存首答，用 `taskId` 和 `wakeStartedAt` 放置后续任务进度。本机按 `operationId` 区分轮次，同轮还要区分用户和助手。若按任务 A 去重，就会丢掉首答或续答。

### 翻页、待发与后台进度

- `get` 先返回最近 30 轮。若还有更早的记录，`beforeOperationId` 等于本页最早一轮的操作号。用它调用 `history`，取得严格早于这一轮的最多 30 轮。每页内部按时间正序排列，向列表头部插入时保留原阅读位置。没有更早记录时停止请求。
- 发送时先保存待发内容。若 `send` 的响应丢失，重连后向 `get` 同时传 `pendingOperationId` 和 `pendingText`。只有同一会话里确有该操作号且用户原文相同，才返回 `accepted=true`。即使这条消息已在上一页，也能清理对应待发记录，无需再发。
- `get.children` 跨越所有页，列出运行中或等待汇报的分工。即使当前会话显示 `idle`，旧任务仍可能在后台工作。`steerChild` 给指定的 `taskId` 和 `childId` 追加指令，指令单独生成操作号。`cancelChild` 只停该项。停止整组用 `cancel`，携带所属任务和轮次，不能拿新问题的操作号代替。
- 同一任务的 `done` 只结束当前轮。首答已交付后停止后台分工，客户端通过 `child` 事件更新进度和 `reporting`，保留先前答复。接续中的主回合可以独立停止。
- 主回合运行期间通过 `activity`、`thinking`、`step` 和 `effect` 实时推送阶段状态、脱敏有界思考摘要、只读/自动压缩步骤（含 `index` 与 `durationMs`）以及审批操作状态；`done` 与 `get` 附带 `startedAt`、`finishedAt`、`activeMillis` 与步骤耗时，用于呈现与云端一致的实时执行时间线。思考摘要仅在当前进程存活，不写入本机 `agent.db`。

### 在文件审批前重启

1. **先找回状态。** 如果任务 A 的丙轮正在等你决定，未恢复授权时 `get` 可返回 `status=awaiting_approval` 和 `resumable=true`。此时没有可供确认的预览，客户端清除断线前的旧按钮。
2. **核对原授权。** `resume` 使用原账号模型档案和版本、所选项目的目录身份。仅在 `requiresMcp=true` 时附带原外部工具配置。尚有其他组待恢复时，回执给出下一组要求。全部匹配后返回 `taskIds`。用户也可直接停止未恢复的工作。
3. **重新查看预览。** 进程按原工具参数重新检查文件。恢复成功后，通过 `approval` 事件或已绑定的 `get.approval` 查看原请求。事件可能先于恢复回执到达，界面等绑定完成才开放操作。重新连接不会替用户批准。
4. **提交一次决定。** `decide` 同时核对会话、任务 A、丙轮操作号和 `approvalId`，用 `approved` 表示允许或拒绝。重复提交同一决定会收到 `approval_expired`。如果决定已保存，恢复时按原调用继续处理。若操作已经派发却没有确定结果，回到「本机执行记录」并核实实际文件，避免重复写入。

本机原任务、分工和接续共用最多 24 次模型请求。15 分钟从受理时算起，等待审批也会占用这段时间。重连不会重置期限。详见[本机授权与恢复](agent-frontend.md#恢复本机任务和待发消息)、[分页实现](../apps/flutter_client/lib/features/agent/local/local_agent_history.dart)和[本机审批](../backend/agent-local/src/main/java/com/donts/backend/agent/local/LocalApprovals.java)。

## 同一份调研，两种不同的要求

回到云端的第 7 版笔记。以下两种选择使用同一个消息接口，各自会对后续工具调用和交付产生不同影响。

### 写回笔记，并交付报告

知道具体目标的客户端可以在创建任务时列出验收条件。即使用户原话没写文件名，服务端也能逐项核对。

<!-- openapi POST /api/v1/agent/conversations/{id}/messages -->
```json
{
  "operationId": "00000000-0000-4000-8000-000000000021",
  "action": "new_task",
  "content": "把 Pi Agent 的工具循环结论写回笔记，再给我一份可下载的报告。",
  "executionInputs": {
    "deliveries": [
      {
        "kind": "document_edit",
        "documentId": "00000000-0000-4000-8000-000000000007",
        "baseRevision": 7
      },
      { "kind": "output", "expectedPath": "pi-agent.md" }
    ]
  }
}
```

| 服务端查到的事实 | 用户能看到的结果 |
| --- | --- |
| 提案待确认 | 等待审批，笔记仍是第 7 版 |
| 修改回执匹配这篇笔记和基准版本，文件只在沙箱中 | 笔记已修改。报告尚未发布，不能宣称全部完成 |
| 工作区又收到 `outputs/pi-agent.md` 的正式发布记录 | 两项都有证据，回答通过核验后可以完成 |

`deliveries` 可省略，提供后每项都必须核验，最多 10 项。创建文章用 `{"kind":"document_create"}`。同一篇文章、同一规范化路径或重复的新建项会被拒绝。清单不增加工具或写权限。

普通聊天省略清单，服务端只根据实际操作记录成果。指定清单后，`steer` 不能替换清单。补充要求时，未变的目标保留 `deliveryId`，新修订可沿用匹配的已应用回执或正式发布记录，旧待审提案失效。改为只读会取消后续写入要求。详见[跨修订核验示例](superpowers/specs/2026-12-12-general-agent-design.md#怎样确认用户拿到了结果)。

### 先停下，只给评审意见

同一条消息可以同时传 `executionInputs.readOnly: true` 和 `executionInputs.inputAssetIds`。客户端仍发送上传接口返回的附件 ID。供模型读取的短句柄由服务端在任务内分配，客户端无需拼接。

新任务在输入框的「＋」里选「本次只读」，发送的 `executionInputs` 只需设置 `readOnly: true`。如果尾号 03 的任务已经在等审批，选择「补充并改为只读」，向同一个消息接口提交下面的请求。这里的目标修订号是任务的版本，与笔记的第 7 版无关。

<!-- openapi POST /api/v1/agent/conversations/{id}/messages -->
```json
{
  "operationId": "00000000-0000-4000-8000-000000000022",
  "action": "steer",
  "targetTaskId": "00000000-0000-4000-8000-000000000003",
  "expectedGoalRevision": 1,
  "content": "先停下，只给评审意见。",
  "executionInputs": { "readOnly": true }
}
```

等服务端快照中的 `task.readOnly` 为 `true`，再显示「任务只读」。收紧成功后，任务修订推进到 2，旧提案无法再获批。已生效的写入不会被撤销。有外部操作在途或目标修订已变化时，先刷新任务核实结果。另发一条新消息不会中断前面的任务。

## 对照报文与源码

[完整示例 JSON](examples/agent-edit.json) 中的 `snapshot`、`send`、`confirm` 和 `events` 是为了阅读而分组的样例。各组内分别放 HTTP 响应、请求与响应对、SSE 的 `data` 对象。ID、时间、摘要和文字均为构造数据。线上接口不会一次返回整份文件。

| 想验证的行为 | 实现位置 |
| --- | --- |
| 消息和任务怎样在同一事务受理 | [ConversationMessageService](../backend/agent/src/main/java/com/donts/backend/agent/application/conversation/cloud/ConversationMessageService.java) · [TaskAdmissionRepository](../backend/agent/src/main/java/com/donts/backend/agent/infrastructure/persistence/task/TaskAdmissionRepository.java) |
| 如何判断确认、冲突和恢复 | [ProposalDecisions](../backend/agent/src/main/java/com/donts/backend/agent/application/approval/ProposalDecisions.java) · [AgentTask](../backend/agent/src/main/java/com/donts/backend/agent/domain/task/cloud/model/AgentTask.java) |
| 回答如何落库、发给观察者 | [StreamMessageSupport](../backend/agent/src/main/java/com/donts/backend/agent/infrastructure/persistence/task/StreamMessageSupport.java) · [ConversationEvents](../backend/agent/src/main/java/com/donts/backend/agent/infrastructure/persistence/conversation/ConversationEvents.java) · [AgentEventsController](../backend/agent/src/main/java/com/donts/backend/agent/interfaces/http/conversation/AgentEventsController.java) |
| 两端如何合并事件 | [Web](../apps/web/src/features/personal-agent/runtime/task-stream.ts) · [Flutter](../apps/flutter_client/lib/features/agent/agent_snapshot_reducer.dart) · [示例回放测试](../apps/web/tests/unit/features/personal-agent/protocol-example.test.ts) · [Web 回归用例](../apps/web/tests/unit/features/personal-agent/task-stream.test.ts) |

[HTTP 与事件速查](agent-runtime.md#公开-http-api-与-sse-事件协议) · [服务端 OpenAPI](../backend/backend-app/src/main/resources/static/openapi.yaml) · [后台调度、租约与预算](../backend/docs/agent-runtime.md)
