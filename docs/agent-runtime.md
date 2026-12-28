# Agent 消息、任务与事件参考

[文档](README.md) / [个人 Agent](internal-agent.md) / 执行位置与协议

先确定对话的执行位置，再查对应的消息和回执。要跟着操作走一遍，可以看[云端把文章从第 7 版改到第 8 版](agent-protocol.md)或[在 Mac 修改 note.md](agent-local.md)。完整字段以 [Java OpenAPI](../backend/backend-app/src/main/resources/static/openapi.yaml) 和[本机私有协议](agent-protocol.md#本机怎样区分每一轮)为准。

## 一段对话在哪里运行

在装有本机执行器的 Apple 芯片 Mac 上，从新对话输入框选「本机」或「云端」。**每段对话始终在创建它的那一端运行。** 侧栏按时间显示两边的对话。打开已有对话后，位置菜单可以另开一段对话，原来的历史、文件和授权留在原处。

| 要确认什么 | 云端 | Mac 本机 |
| --- | --- | --- |
| 从哪里进入 | Web、macOS 和 Android。登录同一服务的同一账号可跨设备查看 | 原 Mac 侧栏中带电脑图标的对话，按服务地址和账号隔离 |
| 可以操作什么 | 有权访问的知识库、收集卡片、外部连接、按需启用的远端沙箱 | 首次发送前选定的目录、逐次审批的 Shell 和只读 MCP。无项目也可对话 |
| 模型和记忆 | 通过服务端调用账号模型，使用云端个人记忆设置 | 通过同一服务端调用账号模型，选入上下文的项目内容会随请求发出。本机记忆默认关闭，按项目隔离 |
| 观察进度 | HTTP 快照与 SSE。断开页面后任务仍能在服务器运行 | 随包 Java 进程与 Flutter 的私有管道。重启后检查原模型、目录和外部连接，按提示恢复 |
| 如何确认结果 | 核对提案、操作回执、文章修订或正式产物 | 核对「本机执行记录」和真实文件。显示“结果待核实”时先只读检查 |
| 等待审批 | 主回合挂起，等待本身不扣主动时长。仍运行的分工继续占用共享时长。提案另有有效期 | 让出执行资源，每项任务从受理起最多 15 分钟。重新连接仍需明确批准 |

### 一条消息和下一次执行怎样对应

- **首次发送。** 一次用户提交带一个 `operationId`。同一份输入重试时沿用原号。受理回执给出任务标识 `taskId`。发送成功只表示请求已经记下。
- **后台接续。** 例如最先要求三个子任务各读一份材料，随后另问“评审在哪天”。新问题用自己的任务和上下文。分工完成后，主 Agent 带原目标和子任务结果回到原任务，仍可使用获准的工具。即使主 Agent 需要派出第二批工作，它也能带着第一批查到的证据继续。新问题的答案、权限和预算不会混进这项工作。
- **展示消息。** 本机续答复用 `taskId`，另有 `operationId`，时间线按轮次区分。云端用 `background_reply` 保留先前的答复，`wakeStartedAt` 标识接续起点。只用任务号去重会吞掉合法的后续消息。
- **审批和停止。** 对准相应的任务、轮次和待确认操作。审批结果要与原工具调用对应。重启不会产生批准，停止也不会撤销已经写入的内容。详见[分工完成后如何继续](designs/agent-subagents.md)。

下文的 HTTP 路径、事件、提案模式与服务设置均指云端。Mac 的操作方法见[项目授权](agent-local.md#允许一次的范围)、[断线重启](agent-local.md#掉线或重启后怎么继续)和[外部查询](agent-local.md#查询外部文档)。两端共用的规则与宿主差异见 [Agent Core](../backend/docs/designs/agent-core.md)。

## 统一任务入口与执行主链路

向 `POST /api/v1/agent/conversations/{id}/messages` 提交消息。重试同一次提交时复用 `operationId` 和请求内容。新任务的用户消息和排队记录在同一事务写入。HTTP 200 表示受理成功，执行结果要看任务状态与交付回执。

### 消息受理、排队与补充引导

| `action` | 服务端处理 | 客户端关注点 |
| --- | --- | --- |
| `auto` / `new_task` | 创建任务，普通新任务返回 `task_created` | 同会话已有活动任务时，新任务可能停留在 `queued` |
| `steer` | 给当前任务补充文字，推进目标修订 | 旧提案可能失效，继续观察原任务 |
| `resume` | 在允许恢复时创建新的预算轮次 | 按服务端 `canResume` 显示入口 |
| `status_query` | 返回 `status_reply`，不排队、不消耗模型预算 | 状态消息的 `linkedTaskId` 可为空 |

请求可以附带以下输入，具体组合由任务类型决定。

| 输入 | 用途和限制 |
| --- | --- |
| `contextRefs` | `@` 选定的文章、收集卡片或历史产物。文章和卡片合计最多 5 项 |
| `targetRef` 与 `rework`、`documentDraft` | 指定某版产物返工，或把产物转为新建文章、插入文章的草稿 |
| `executionInputs.inputAssetIds`、`skillIds` | 每任务最多 5 个上传附件，每个最多 6 MiB。输入 `/` 选中的技能最多 5 项 |
| 固定工作流 | 卡片整理 `organize_capture` 与改图 `replace_article_diagram` |
| `expectedApprovalMode`、`expectedSelectionRevision` | 检测另一设备刚切换审批模式或模型的情况。冲突返回 `409 operation_conflict`，保留草稿，核对后重发 |

**正在回答时再发一条。** 首页和「新对话」共用本地草稿。首次发送时建立服务端会话，回显用 `operationId` 合并。新任务排队后可用 `PATCH /tasks/{id}` 改文字，或用 `POST /tasks/{id}/queue-action` 移出队列。想调整当前回答时，点「补充到当前任务」或把排队的纯文字转成补充。它沿用已有材料和预算，推进 `goalRevision`，撤销尚未生效的旧提案。带附件、引用或指定技能的消息保留为独立任务。

**主动停止。** `POST /tasks/{id}/cancel` 对运行中的任务先返回 `stopping`，执行者收尾后进入 `cancelled`。排队、待审批或受阻的任务可以直接取消。已经给过答复且仍有分工待完成时，停止会保留已交付的答复并阻止继续汇报。关闭页面只会断开监听。

**恢复或继续。** 进程重启后，执行框架会尝试接续已有检查点。如果任务显示 `blocked/execution_interrupted` 或 `agent_budget_exhausted`，先核对材料、进度和已完成操作。以服务端 `canResume` 决定是否显示「继续任务」。用户主动继续时才开新的预算轮次。分段编辑会逐段保存修订，超时后依据已核实的段号、段名和下一段计划，从最新修订继续。

**确认后断网。** 客户端按服务地址、账号、文档和提案保留未决记录。用 `GET /api/v1/agent/operations/{operationId}` 核实实际结果。保留原操作号，避免换号重复写入。

### 修改最近一次消息

在同一个发送接口成对提交 `replaceTaskId` 和 `replaceTaskRevision`，动作只能选 `auto` 或 `new_task`。服务端持有会话锁检查以下条件。

- 目标是最近一轮普通任务，状态为 `completed`、`blocked`、`cancelled` 或 `waiting_confirmation`，排除定时任务与固定工作流。
- 没有其他活动或排队任务，之后没有独立消息或压缩锚点，也没有执行中、结果未知的外部写入或未知交付。
- 会话最多保留 100 个未被替换的任务。一次替换净增 0 个可见任务，底层任务行数上限为 300。

成功后返回 `resolution = task_replaced` 和 `supersededTaskId`。旧任务事件中的 `supersededByTaskId` 指向新任务。客户端收起旧一轮的消息、任务和记忆更新，继续消费新消息与任务事件。若原任务仍在等确认，服务端先取消它，作废挂起提案。未手动命名的首轮被替换时可重新自动命名。

被替换的历史退出后续上下文、分支、情景检索和沙箱复用。**已完成的写入仍然有效**，包括文章、计划和记忆。

### 引用依据、会话提示与定位

回答里的 `dontsapp-material:` 指向本次任务的证据材料。`dontsapp-ref:doc:<documentId>`、`dontsapp-ref:capture:<captureId>` 和 `dontsapp-ref:output:<taskId>/<outputId>` 则是可打开的对象。客户端按规范化后的标识跳转，避免把模型写出的临时句柄当成有效链接。

- **消息快照与来源核验**：用户发出的消息会记住当时附带的文章标题和用途；点开文章时客户端仍先校验当前访问权限。回答下方的参考来源只列出本轮真正读过的冻结材料。通用任务结束前会核对回答里的材料引用，如果发现模型漏读了来源，会尝试在任务内补读一次；若旧候选答复被撤回，客户端收到带 `discarded: true` 的 `message_closed` 事件后会将其隐藏。
- **会话目录与 `attention` 提示**：`GET /api/v1/agent/conversations` 返回最近 50 个本人会话，按本地日期（今天、昨天、过去 7 天、更早）分组并支持按标题搜索。每个会话只通过 `attention` 列出具体需要留意的入口：正在排队、运行或停止中的任务，以及当前目标修订下未过期且等待用户决定的 `pending` 提案（`executing` 和 `unknown` 不算待确认）。
- **标题生成、重命名与深链定位**：新会话首条消息会先清洗 Markdown/链接后截取不超过 36 个 Unicode 码点作为即时占位标题；非派生会话在首轮任务完成后若仍未手动命名，服务端异步触发一次性低思考轻量模型调用生成 6–18 字精炼标题，原子写入（`WHERE NOT title_manually_set`）并通过 `title_changed` SSE 事件实时同步各端侧栏与标题栏。`PUT /api/v1/agent/conversations/{id}/title` 支持把已保存会话改名为 1 至 80 个 Unicode 码点（同样推送 `title_changed`），后续自动命名或消息不会覆盖手动标题。Web 通过 `/agent?c=<conversationId>&task=<taskId>&proposal=<proposalId>` 定位到指定任务或提案；跳转后只聚焦内容区域，不会把焦点放到写入按钮上，防止误触确认。

## Agent 怎么选取阅读范围

问「PiAgent 是怎么分层的」时，搜索结果提供会话内可直接使用的短句柄。Agent 可以先看主笔记的概览，需要时只读对应章节或关键词附近的片段。若笔记足以解释分层，回答应交代依据。用户要求修改时，Agent 可沿用同一短句柄和读到的版本提交修改。遇到版本冲突要重新读取。确认上游最新版本则需要能反映当前状态的来源。详见[检索和分段阅读示例](../backend/docs/features/agent-prompts.md#从搜索结果读到一段正文)。

## 为什么进度里会出现“发现工具”

问“PiAgent 是怎么分层的”，Agent 可以直接搜索、读笔记、给出判断。问“工作区有几篇文章，收集箱有多少张卡片”，它要查两个地方。Agent 可以一次找到文章管理和收集箱工具，再分别查目录与卡片统计。

开启语义检索后，按用途发现工具时也会将查询和内置工具摘要发给你配置的向量模型。外部服务的工具目录只在服务端匹配。

进度里的“发现工具”只表示拿到了调用说明。若此时停止任务，不能把加载记录当成已查到数量或已修改数据的证据。选择“本次只读”后，加载的工具也只提供查询操作。要回顾这段对话最近引用过的资料，可以直接请 Agent 列出会话引用，无需提供搜索词。详见[一次盘点的工具轨迹](../backend/docs/features/agent-prompts.md#管理工具怎样按需加载)。

## 任务只读与交付清单

在 Web 或 Flutter 输入框的「＋」中选择「本次只读」，可以先请 Agent 评审文章或查阅资料。普通发送只约束新任务。想收紧正在执行或等待审批的任务，选择补充到当前任务，并以「任务只读」标记确认生效。只读任务后续不能恢复写入，需要写入时另开任务。

| 约束 | 服务端如何执行 |
| --- | --- |
| `executionInputs.readOnly` | 按允许名单开放查询，混合工具逐动作检查。禁止创建提案、写入、发布、命令、渲染、MCP、委派、定时任务和记忆更新。即使会话选择了 Bypass 也一样。会话、查阅材料、执行进度与审计仍然会保存 |
| `executionInputs.deliveries` | 新任务按指定文档与基准版本、新建文章或文件路径分别核验。用户指定项必选，模型不能删除。缺项时保留已证实的结果 |
| 普通聊天 | 模型自行决定执行步骤。服务端根据实际提案、回执和发布记录展示结果。仅提到文件名或引用一条命令不会生成验收项 |

两种用户约束互斥，也不能与专用工作流、文章草稿或返工组合。仅在文字中写“别修改”依赖模型理解。需要强制限制时使用开关。参见[两组请求示例](agent-protocol.md#同一份调研两种不同的要求)。

例如，附上 `gateway.csv`，选择「本次只读」并问“哪条路由最慢”。Agent 可按本次附件清单读取 CSV 并直接回答，无需启动沙箱。若文件只能通过运行程序解析，任务仍保持只读，不能执行命令。附件的读取范围见[任务输入](../backend/docs/features/agent-sandbox.md#只读任务怎样读附件)。

## 审批模式、提案体系与 Bypass 恢复

云端文章、收集和外部服务写入先固定提案内容。`agent_proposals` 记录候选与决定，操作回执记录已确认的结果。**同意执行与已经写入要分别判断**。例如同一篇文章在预览和批准之间升了一个修订，原提案就不能直接覆盖它。

### 默认审批与 Bypass 免审批

`default` 等待人工审批，`bypass` 可以在已授权范围内自动批准。任务受理时确定生效值。

| 层级 | 接口与持久化位置 | 生效范围 |
| --- | --- | --- |
| 账号默认 | `GET/PUT /api/v1/agent/approval-settings`（带 `operationId` 与 `baseRevision` 乐观锁） | 只影响之后新建的会话，不改动已有会话 |
| 会话当前 | `PUT /api/v1/agent/conversations/{id}/approval-mode`（广播 `approval_mode_changed` SSE） | 只影响之后新提交或定时触发的任务；建会话时可用 `initialApprovalMode` 覆写，另开分支继承源会话模式 |
| 任务冻结 | 入队时冻结进任务 `CapabilitySnapshot.approvalMode` | 在途任务、审批恢复与补充引导期间始终沿用该值 |

| Bypass 遇到的操作 | 如何执行 | 何时可认定完成 |
| --- | --- | --- |
| `write_doc`、`edit_doc`，包括卡片整理和改图 | 记录自动批准的提案并检查归属和基准修订 | 知识库提交事务并记录 `applied` 回执 |
| `capture`、`manage_doc`、`workspace` 及 `manage_blog` 中的 `unpublish`、`update_meta`、`share_revoke` | 仍按动作和当前权限校验 | 查对应业务变更与操作回执 |
| 已授权资源的 `mcp_call(mode="action")` | 标记自动批准后暂停，外部操作执行器另行复核并派发 | 看外部操作的实际回执。结果为 `unknown` 时到目标服务核实，系统不会自动重试 |
| `ask_user`、首次接入或扩大 MCP 范围、发布博客、创建对外分享 | 等待用户回答、授权或明确批准 | 由对应的回复或操作结果决定 |

自动批准的已有文章编辑（`autoApproved && baseRevision >= 1`）会显示检查点。点「查看变更」核对差异，点「恢复改前」调用 `POST /api/v1/documents/{id}/versions/{revision}/restore`。路径使用改前修订，请求体带上刚核对的当前修订。若文章再次变化，服务端会返回 `409`。见[恢复示例](document-save.md#版本选错了怎么退回去)。这个版本检查点与 AgentScope 用来恢复执行的检查点各有用途。

### 提案与确认语义

| 提案类型 | 触发场景与界面预览 | 决策接口与关键约束 |
| --- | --- | --- |
| 文章新建 / 修改 | `write_doc` / `edit_doc`（无状态直写内核编译并校验后单跳 `ToolSuspendException` 挂起）；卡片先展示最多 12 行增删差异预览，可展开全文或切换原生只读视图，并显示基准修订、转换告警和有效期。修改覆盖文字、列表、表格、内嵌 HTML/Mermaid/draw.io 作品与沙箱图片；审批中的 HTML 默认暂停，由用户手动开启隔离预览 | `POST /proposals/{id}/confirm`（传 `digest` 与 `operationId`）或 `/reject`。确认前客户端检查本机草稿并协调编辑器保存；服务端复用 `KnowledgeEditApi` 在同一事务里校验修订号、写历史和更新投影。若文章期间已有新修订，保留原提案并标出冲突，不自动合并 |
| 通用系统操作（`system_action`） | `capture`、`manage_doc`、`manage_blog`、`workspace` 的写操作；通过 `ProposalDetail.systemAction` 展示领域标签、中文标题、风险等级（`low`/`medium`/`high`）、目标对象链接及字段级 `before -> after` 变更清单 | `POST /proposals/{id}/confirm` 或 `/reject`。可逆内部写操作支持 Bypass 自动批准执行并回传 `OperationReceipt`；高敏对外操作（`publish`、`share_create`）带 `requiresExplicitApproval: true`，任何模式下均强制暂停等待人工确认。严禁暴露永久物理删除、认证/会话、密钥/代理或审批模式切换 |
| 外部 MCP 写入 / 接入授权 | `mcp_call(mode="action")` 展示连接名、工具名、风险标签与完整 JSON 参数；`mcp_call(mode="request_access")` 写明用途与建议范围（GitHub 精确到仓库，自定义服务明确说明授权整条连接） | 外部写入走 `/confirm` 或 `/reject`；接入授权走 `POST /proposals/{id}/authorize-mcp` 或 `/reject`。批准与拒绝这类授权都要使用发起任务的原登录会话。若请求已发往外部服务但丢失响应，提案转为 `unknown`，系统停止自动重发，请先到目标服务核对 |
| 结构化确认提问 | `ask_user` 提出 1 至 4 个单选、多选或补充文本问题（有效期 24 小时），用于在关键分歧处先问清再做 | 用 `POST /proposals/{id}/respond` 提交答案或点「跳过，由助手决定」，从原挂起点继续。`/reject` 使任务进入 `blocked/proposal_rejected` 并作废其他待审项 |

审批后连接中断，按[消息受理、排队与补充引导](#消息受理排队与补充引导)中的核实步骤查操作结果。

## 派生子 Agent

遇到可以拆开的工作时，`delegate_tasks` 先返回后台分工的受理回执。主 Agent 可以先答复，用户也可以继续在原对话发消息。后台工作结束且有可用结果时，原会话按顺序接收一次汇总，主 Agent 可继续查资料或发起提案。已显示的初次答复会保留，后续执行沿用原任务权限和剩余预算。参见[三项核对后保存文章的例子](designs/agent-subagents.md)。以下接口用于云端任务。云端勾选「本次只读」会禁用委派。本机的只读项目仍可以分工读取资料。

例如核对三份采购记录。第一份提前完成时，它可以先显示“已完成”，其余两份仍在后台读取。此时再次请求同一项核对只会看到进度。整组汇报后，主 Agent 再次用到这项结论时可直接读取已有摘要。取消原任务后，已经到达的答复保留，晚到的分工不能自行恢复工作。

- **执行限制**。单次分派 1 至 3 项，同一 `goalRevision` 累计最多 9 项，失败或取消也计入。每项最多 12 轮，云端分工期限为 300 至 600 秒，还受原任务剩余预算限制。
- **只读范围**。子任务只可使用 `search`、`read_doc`、`read_ref` 与父任务权限的交集。禁止写入、联网、MCP、沙箱和再次派生。
- **按需读取**。主会话只推送角色、状态、当前动作、轮次、耗时和 `traceVersion` 等摘要。展开时按 `GET /tasks/{id}/delegated/{childId}?afterStep={n}` 取步骤和结果。超过 4,000 个 Unicode 码点时查看 `truncated` 和可用的 `fullResultRef`。
- **追加指令**。向 `POST /tasks/{id}/delegated/{childId}/steer` 传入 `operationId`（UUID）和 `content`（1 至 4,096 个字符，不能全为空白）。在途补充进入原分工。重发同一指令时沿用操作号，分工结束后不能再提交新指令。
- **停止**。`POST /tasks/{id}/delegated/{childId}/cancel` 只停止指定子任务。停止父任务会一起中止仍在运行的子任务。全部停止时不会再唤醒主 Agent。

## 上下文窗口与压缩

界面翻页与模型选择历史是两件事。以 Mac 的 35 轮对话为例，打开只显示最近 30 轮。普通新问题最多取最近 12 轮完整问答和再往前 10 轮摘录。手动压缩时可处理更早的历史，包含尚未翻到的 5 轮。压缩后原文仍可向上翻阅。见[本机长对话](agent-local.md#长对话记忆与外部资料)。

[上下文压缩机制](designs/agent-context-compaction.md)介绍窗口公式、工具输出限制、图片和摘要的保留规则。云端客户端主要处理三个信号。

| 信号 | 含义与展示 |
| --- | --- |
| `contextUsage` | 以 `meterMaxTokens` 为表盘分母。`usedTokens` 可为估算值，活动主任务有可用的最近一次实测输入时进行校准。累计用量和 `promptCache` 按已结算的 `agent_model_calls` 统计。未结算不能视作零消耗。 |
| 执行项 `context_compaction` | 任务内自动摘要会经历 `running` 和 `completed`、`failed` 或 `interrupted`。云端和 Mac 本机都能在当前任务中回看自动压缩步骤。本机不保存摘要正文到执行步骤。 |
| 系统消息 `compaction_summary` | 手动压缩成功后，时间线保留可展开的摘要。通过 `POST /conversations/{id}/compactions` 提交，可选 `instruction` 最多 500 个 Unicode 码点。 |

模型达到单次输出上限 `MAX_TOKENS` 时，引擎还可以尝试一次恢复。纯正文可保留前文续写，未闭合的结构化内容可能被撤回并转向文件交付。仍然受阻时，按任务状态决定能否继续执行。

## 分层记忆与标准 Agent Skills

### 四层记忆

云端新账号默认开启个人记忆。可以在聊天里要求助手记住、更正或忘掉偏好，也可以在「设置 → Agent」查看、编辑、清空或关闭。关闭后不再挂载 `memory` 工具。Mac 有[独立的项目记忆](agent-local.md#长对话记忆与外部资料)，默认关闭。

| 层次 | 云端使用方式 |
| --- | --- |
| 工作记忆 | 在当前会话选择近期问答、摘要、已读材料和带有稳定编号的引用。压缩后按摘要锚点继续 |
| 情景记忆 | `memory(action="recall")` 按 `query`、1 至 4 个近义 `queries` 或 `recentDays`（1 至 365 天）查本人的历史任务、回答与已登记交付，一次最多返回 8 条 |
| 语义记忆 | 用 `save`、`correct`、`forget`、`list` 管理偏好。执行时按上限选入，另可按需检索。后台审阅等相关任务结束后才运行，已在前台写入的任务跳过该次归并 |
| 程序记忆 | 用技能描述可复用的工作步骤，使用时读取所需内容。权限仍由当前任务决定 |

云端同时开启个人记忆和语义检索时，后台为符合条件的偏好和已结束任务建立向量索引。关闭个人记忆会停止新的记忆索引请求，已经发出的请求无法撤回。未启用或检索失败时，关键词仍可用。保存上限、去重规则、索引和检索排序见[分层记忆](designs/agent-layered-memory.md)。

### 标准 Agent Skills

技能采用 `SKILL.md`，可以附带 `references/*` 与 `scripts/*`。云端提供 `knowledge-synthesis`、`data-analysis-chart`、`technical-writing` 和 `interactive-visual` 四项内置技能。本机提供后两项。启用技能不会开放额外的写权限。

- **云端管理。** 在「设置 → Agent → 技能」启停内置技能或维护自己的技能。支持表单和源码编辑，单账号最多 50 个自定义技能。更新带 `baseRevision`。
- **导入。** 可提交本地 `.md`（不超过 512 KiB）或 `.zip`（不超过 6 MiB），也可以粘贴公开 GitHub 仓库地址、目录、文件或公开下载链接。远程导入先经 `/skills/inspect-url` 预览。
- **选用。** 在云端输入框用 `/` 选择最多 5 项。任务冻结可用技能，`load_skill(name, path?)` 按需读取正文或附带文件。开启 E2B 后，沙箱只预载本轮明确选择或已经激活的附带文件。首次按需加载后登记 `activated_skills`，重开工作区时按记录恢复。

## 远程 MCP 连接

云端账号还没有连接时，先在「设置 → 连接与授权」添加服务，再发起新任务。可配置 GitHub 官方远程 MCP（`https://api.githubcopilot.com/mcp/`，访问令牌或浏览器 OAuth/PKCE）或通过出站校验的自定义 HTTPS 服务。凭据按账号加密保存在服务端。

1. **查目录。** 任务受理时，已有连接或授权范围才会启用 `mcp_call`。`tool_search` 按名称或用途查工具。
2. **申请范围。** 需要新增授权时，`mcp_call(mode="request_access")` 暂停原任务。在发起任务的设备上，用仍然有效的原登录会话核对连接、用途和范围，按卡片选择或添加连接。其他设备可以查看进度，不能替这次登录确认或拒绝资源授权。Bypass 也须人工决定。
3. **查询或写入。** 已授权的受信只读工具经 `mode="query"` 查询，首段最多 16 KiB。结果较长时按 `nextOffset` 接着读已冻结的材料。`mode="action"` 先生成写入提案。默认由用户批准，Bypass 可在已授权范围自动批准。两者都由外部操作执行器派发，收到实际结果后再继续。

[云端 MCP 的授权与回调](designs/agent-mcp-connections.md) · [Mac 本机的只读查询](agent-local.md#查询外部文档)

## 会话定时任务

在对话里直接说“明天下午三点检查发布结果”或“每周五下午六点汇总这周的进展”，主 Agent 会调用 `manage_schedule` 创建单次绝对时间或五段 cron 计划，并在消息旁显示规则、IANA 时区和下次运行时间。你可以接着用自然语言修改，也可以直接在计划回执卡片里编辑、暂停、恢复或取消。

- **离线执行与停机补投**：关掉浏览器或客户端后，服务端会按时把指令投递回原会话，涉及写入的操作仍按投递当时的会话审批与预算规则处理。服务端重启后会补投错过的单次计划；周期计划即使错过多期，也只补投一次然后恢复原有节奏，避免连环堆积。
- **跨会话目录与运行记录**：从 Agent 首页进入「定时任务」可以分页查看所有会话里的计划（`GET /api/v1/agent/schedules`）和每次投递记录（`GET /api/v1/agent/schedules/runs`）。点开一次运行会跳到原会话里的对应任务；界面按设备本地时间显示发生时刻，重复规则保留计划时区。每次定时触发的任务都带有 `scheduleTrigger` 溯源信息。
- **登录绑定与会话容量**：计划绑定创建它的设备登录会话；如果该设备登录到期或被撤销，计划会自动暂停，在新的有效登录下可手动恢复（恢复已过期的单次计划会尽快投递，周期计划从下一个匹配时刻起算）。单个会话达到 100 个任务上限后，需要在新会话重新安排；另开分支只以系统角色继承定时文字，不继承原计划的运行权限。

## 从消息另开对话

在 Web、macOS 或 Android 任意一条消息菜单里点「从这里另开对话」，客户端会带上幂等 `operationId` 和消息锚点调用 `POST /api/v1/agent/conversations/{id}/forks`，把截至该位置的可见对话文字冻结为新会话的 `fork_history`。

- 新会话默认继承源会话的审批模式，在发出第一条追问时把继承文字按原角色装入历史窗口。
- 源会话里的任务执行记录、提案、临时收集授权、附件权限和定时任务都留在原处，不迁移到新分支；创建分支本身不消耗模型请求。

## 按需 E2B 代码沙箱、产物工作台与富视觉表达

代码沙箱没有独立开关，普通问答零沙箱启动；只有任务真正需要读写工作区文件或运行脚本时，服务端才按需拉起远端 E2B 环境。

- **右侧工作台与热保活**：在完整页 `/agent` 中，点击文件、审阅入口或顶栏按钮可打开右侧工作台（桌面分栏、窄屏独立面板），通过 `GET /api/v1/agent/tasks/{id}/workspace` 按需加载「产物」「文件」「终端」三个视图。产物支持 HTML 隔离预览（`sandbox="allow-scripts"`、`referrerPolicy="no-referrer"`）、常见图片与惰性 SVG 缩放、Markdown、有界 CSV/TSV 表格与代码高亮，底部可直接下载、复制、发起「修改这版 / 质量返工重写」或「写入文章」。任务正常结束、等待审批暂停或模型请求超时（且沙箱健康）时，同会话且配置未变的 E2B 实例最多热保活 3–5 分钟（单账号单槽），减少连续追问与续跑的冷启动耗时。
- **沙箱文章桥与离线高分渲染**：上传到任务的本地文件（单文件 ≤ 6 MiB、每任务 ≤ 5 个）和冻结材料会在首次沙箱 I/O 前静默同步投影到只读 `inputs/`；沙箱工具收敛为 `read_file`（自动识别图片并缩放为多模态预览）、`write_file`、`edit_file`、`execute` 与 `publish_output`，检查点降频至回合批次结束单次增量打包并同步 `outputs/`。`read_doc` 的 `outline` 模式默认仅返回顶层块并支持 `parentBlockId` 下钻，`block` 模式按需加载 `htmlEmbed`、`diagram`（DrawIO）、可读文本 `attachment` 源码及视觉模型下的 `assetImage` 缩放预览；答复与文档链接支持将已读/已编辑的 `m<n>`、`d<n>`、`c<n>` 短句柄统一展开为带已读证据的 `dontsapp-material:<uuid>`。配置 E2B 时提供按需 `render_diagram` 工具（优先复用任务当前活跃沙箱，单次渲染隔离临时路径且暖沙箱瞬时环境失败时单次降级至临时沙箱而不毒化主沙箱，按真实 `viewBox` + 2x DPI 输出高清 Mermaid/draw.io/HTML 预览并按需上传永久私有资产），`write_doc`/`edit_doc` 引用已发布 `outputs/` 图片零沙箱直读资产，且自动转换 `[来源](dontsapp-material:<id>)` 为已核验原始 `sourceUrl`。具体镜像、预算与安全约束见[E2B 代码沙箱](../backend/docs/features/agent-sandbox.md)与[原生语义与作品准备](../backend/docs/features/agent-rich-content.md)。
- **交互演示**。在普通主对话中输入 `/交互` 加问题，或把选中的回答转为演示。模型通过 `tool_search` 加载 `show_interactive`，提交流程或数值对比。后端检查结构和变化，收到最终正文后才交付。Web 与 Flutter 在本地切换场景，展开和返回保留选择。详见[交互演示](designs/agent-interactive-answers.md)与[消息协议](agent-protocol.md)。
- **图解和定制页面**。聊天与文章支持 Mermaid、GFM 表格、提示块和[受控可视化块](content-contracts.md#受控可视化块与-github-提示块导入)。定制滑块或计算器可以在聊天里用自包含的 `dontsapp-widget` 隔离预览，宿主提供 `--da-*` 主题变量。独立交互页保存在沙箱的 `outputs/*.html` 中，调用 `publish_output` 后通过工作台打开。可按需加载[内置技能](../backend/agent-core/src/main/resources/agent-skills/interactive-visual/SKILL.md)。

## 模型与工具服务设置

在「设置 → 模型服务」保存服务商的协议、地址和密钥，再创建模型档案。同一服务商可供多个对话模型和语义检索复用。归档前先归档所属模型，并解除已启用的语义检索对它的引用。密钥不回显，更换服务地址或协议时需要重新填写。[查看服务端配置规则](../backend/docs/features/model-settings.md)

| 要调整什么 | 接口与生效范围 |
| --- | --- |
| 本机任务请求一次生成 | `POST /model-invocations`。通过当前账号模型发送上下文并读取 SSE，服务端不创建云端对话。见[本机协议](agent-protocol.md#本机怎样区分每一轮)。 |
| 新会话默认模型 | `PUT /model-profiles/default`。已有会话单独使用 `/conversations/{conversation}/model` 切换，正在运行的任务保留原有绑定。 |
| 思考强度 | `PUT /conversations/{id}/reasoning-effort`。传 `null` 恢复跟随档案。服务端先取显式配置，再尝试按模型族推断。收到 `reasoning_effort_changed` 时更新会话显示。 |
| 生成与上下文上限 | 模型档案中可设置 `maxOutputTokens` 和 `contextWindowTokens`。输出留空按目录推断，自动上限 65,536，未知模型回退 16,384。上下文详见[窗口策略](designs/agent-context-compaction.md)。 |
| 语义检索 | `GET/PUT /embedding-settings` 与 `POST /embedding-settings/test`。引用未归档的服务商，指定向量模型。维度可填 64–4,000，留空使用原生维度。Responses 服务使用 `/embeddings`，Gemini 使用 `embedContent` 或 `batchEmbedContents`。 |
| 工具与联网 | 「设置 → 连接与授权」中的 Tavily、E2B 与出站代理对应 `/service-settings/{provider}`。沙箱的 `allowInternet` 默认关闭。模型代理可用于 Gemini 和目标为 `api.openai.com` 的 Responses 服务。 |

Gemini 适配器按模型系列使用 `thinkingLevel` 或 `thinkingBudget`。模型流尚未返回分片时，遇到可重试的网关错误、限流或连接超时，服务端可以用新请求 ID 退避重试，最多两次。

- **执行额度**：通过 `/execution-settings` 在部署上限内调整后续预算轮次的主动执行时长、模型请求数、工具调用数和输出 token 预留上限，默认值与服务端护栏见[后端 Agent 运行实现](../backend/docs/agent-runtime.md)。
- **服务端可观测性（可选）**：部署环境配置 Langfuse Cloud（`LANGFUSE_BASE_URL` / `LANGFUSE_PUBLIC_KEY` / `LANGFUSE_SECRET_KEY`）后，后端通过独立受管 OpenTelemetry SDK 异步直连 OTLP v4 上报主/子 Agent、工具调用、上下文压缩及后台模型调用的完整追踪与互斥 Token 分桶；未配置或导出异常时静默降级，不阻断对话与任务执行。

## 公开 HTTP API 与 SSE 事件协议

下表省略 `/api/v1/agent` 前缀。常规业务请求使用 opaque Bearer，JSON 响应包装为 `{code, desc, data}`。事件流返回 SSE，浏览器里的 MCP OAuth 回调凭一次性 `state` 完成授权并返回 HTML。字段与错误定义见服务端 [OpenAPI](../backend/backend-app/src/main/resources/static/openapi.yaml) 与[客户端镜像](../packages/api-client/backend-openapi.yaml)。

### 核心接口速查

| 分组 | 端点（`/api/v1/agent` 前缀） | 用途 |
| --- | --- | --- |
| 会话与消息 | `GET/POST /conversations`、`PUT /conversations/{id}/title`、`GET /conversations/{id}/snapshot`、`POST /conversations/{id}/messages` | 会话列表（含 `attention`）、幂等创建、重命名（推送 `title_changed`）、一致快照（含 `contextUsage`、`memoryUpdates`）与统一消息受理 |
| 审批、压缩与分支 | `GET/PUT /approval-settings`、`PUT /conversations/{id}/approval-mode`、`POST /conversations/{id}/compactions`、`POST /conversations/{id}/forks` | 账号默认审批策略、单会话切换模式、手动上下文压缩与另开对话 |
| 任务控制与明细 | `PATCH /tasks/{id}`、`POST /tasks/{id}/queue-action`、`POST /tasks/{id}/cancel`、`GET /tasks/{id}/messages`、`GET /tasks/{id}/materials/{materialId}`、`GET /tasks/{id}/workspace` | 队列编辑/移除/补充、停止任务、按固定序列读历史消息、冻结材料分页与工作区聚合 |
| 执行项、引用与子任务 | `GET /conversations/{id}/references`、`GET /context-documents`、`GET /tasks/{id}/execution-items`、`GET /tasks/{id}/execution-items/{itemId}`、`GET /tasks/{id}/delegated/{childId}`、`POST /tasks/{id}/delegated/{childId}/steer`、`POST /tasks/{id}/delegated/{childId}/cancel` | 工作引用检索、可选上下文文章、执行时间线摘要/详情、分工详情、追加与单停 |
| 提案与回执核实 | `GET /proposals/{id}`、`POST /proposals/{id}/confirm`、`POST /proposals/{id}/respond`、`POST /proposals/{id}/authorize-mcp`、`POST /proposals/{id}/reject`、`GET /operations/{operationId}` | 查看完整候选与回执、确认写入、回复提问、授权 MCP、拒绝与按操作号核实结果 |
| 定时任务 | `GET /schedules`、`GET /schedules/runs`、`GET /conversations/{id}/schedules`、`POST /conversations/{id}/schedules/{scheduleId}/changes` | 跨会话计划目录与运行历史、单会话计划查询与编辑/暂停/恢复/取消 |
| 记忆与收集授权 | `GET/DELETE /memories`、`PATCH/DELETE /memories/{id}`、`GET/PUT /memory-settings`、`GET/PUT /embedding-settings`、`POST /embedding-settings/test`、`GET/POST /conversations/{id}/capture-grants`、`DELETE /capture-grants/{id}` | 个人长期记忆管理与开关、语义检索 Embedding 配置/进度/连通测试、会话级临时收集授权 |
| 技能管理 | `GET/POST /skills`、`GET/PUT/DELETE /skills/{id}`、`GET /skills/{id}/files`、`PATCH /skills/{id}/enabled`、`POST /skills/import`、`POST /skills/inspect-url`、`POST /skills/import-url` | 内置与自定义 `SKILL.md` 管理、启停、本地包导入与远程 URL/GitHub 预览导入 |
| MCP 连接与授权 | `GET /connection-options`、`GET/POST /connections`、`POST /connections/{id}/probe`、`POST /connections/{id}/oauth/start`、`GET /mcp/oauth/callback`、`DELETE /connections/{id}`、`GET /connections/{id}/grants`、`DELETE /connection-grants/{id}` | 远程 MCP 目录、连通探测、OAuth 授权与资源授权撤销 |
| 模型、服务与额度 | `GET/POST /model-providers`、`PUT /model-providers/{providerId}`、`POST /model-providers/{providerId}/archive`、`GET/POST /model-profiles`、`PUT /model-profiles/{profileId}`、`PUT /model-profiles/default`、`POST /model-profiles/{profileId}/archive`、`GET/PUT /conversations/{conversation}/model`、`PUT /conversations/{id}/reasoning-effort`、`GET/PUT /service-settings/{provider}`、`GET/PUT /execution-settings`、`GET /sandbox/capabilities` | 服务商与模型档案、会话模型与思考强度覆盖、Tavily/E2B/出站代理设置、执行额度与沙箱就绪状态 |
| 事件流 | `GET /conversations/{id}/events?after=…` | authenticated fetch SSE 增量订阅 |

### SSE 增量协议（`schemaVersion: 2`）

客户端先调用 `GET /conversations/{id}/snapshot` 拿到一致快照和基准 `sequence`，再通过 authenticated fetch 订阅 `GET /conversations/{id}/events?after=<sequence>`。鉴权凭据只放在请求头，不放进 URL。

| 关注对象 | `kind` |
| --- | --- |
| 消息与流式增量 | `message`、`message_delta`、`thinking_delta`、`message_closed` |
| 任务、提案与交付 | `task`、`activity`、`approval`、`delivery`、`result`、`error` |
| 会话设置与记忆 | `title_changed`、`approval_mode_changed`、`reasoning_effort_changed`、`memory_updated`、`schedule_changed` |
| 沙箱与产物 | `sandbox_state`、`workspace_checkpointed`、`workspace_output`、`sandbox_command` |

- **序列与重同步**：同一会话的所有事件共享单调递增 `sequence`。客户端按 `sequence` 去重；如果出现序列缺口、协议版本不是 `2`，或收到 `409`（游标超出 7 天增量保留窗口或指向未来序列），客户端会重新拉取完整快照再续连。Web 与 Flutter 收到未知 `kind` 时也会恢复快照，只有传输心跳可直接忽略。
- **审批与完成**　收到 `approval` 时按随附的任务和提案更新界面。文章已经保存，任务仍可能处于 `queued`，模型还要继续回答。成功结束对应 `result` 和 `completed`。回放旧事件时以任务的 `status` 为准，见[改稿样例](examples/agent-edit.json)。
- **心跳与连接护栏**：服务端响应显式关闭代理缓冲（`Cache-Control: no-cache, no-transform`、`X-Accel-Buffering: no`），空闲建连时立即发出一帧心跳避免经过代理时首包卡住；随后每 15 秒发送保活并在 24 秒主动轮换连接。客户端配有 30 秒无数据看门狗和指数退避重连，遇到 `401/403/404` 立即停连。

## 前端接入与验证入口

- **前端交互与代码结构**：Web 与 Flutter 的页面布局、DesignMe Soft 交互、上下文表盘、草稿持久化与超时护栏见[Agent 工作区](agent-frontend.md)。
- **后端集成与场景验收**：在仓库根目录运行 `corepack pnpm test:agent`。单独检查会话的流式进度、停止与恢复可运行 `python3 backend/scripts/test_agent.py --scenario conversation`。详见[后端测试说明](../backend/docs/testing.md)。
- **Web 前端 E2E 回归**：`apps/web/tests/e2e/redesign/` 包含 `agent.spec.ts`、`agent-workspace.spec.ts` 和 `agent-bypass.spec.ts` 等 Playwright 隔离用例（全 Mock `/api/**`，无需真实模型或账号），按常规本地开发流（默认 `http://localhost:5173`）运行，详见[测试与环境说明](testing-and-environments.md)。
- **跨端验收与真机边界**：Web/Flutter 联调验收脚本见[Agent 工作区](agent-frontend.md#复现跨端验收)。浏览器窄屏模拟和合成模型不能替代真机物理输入法、移动端软键盘或真实外部服务连通性验收。
