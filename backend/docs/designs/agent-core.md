# Agent Core 与固定执行端

[后端文档](../README.md) / [云端执行链路](../agent-runtime.md) / [用户如何选择执行位置](../../../docs/agent-runtime.md#一段对话在哪里运行)

**对话创建时确定执行端，之后只回到原处。** 一个人可以同时有一段本机对话和一段云端对话。切换侧栏标签只改变当前显示的列表。两边可以使用相同的模型，也可以逐轮改选模型。目录授权、任务、审批、历史和待发消息始终归原来的宿主管理。

[工程锁定的版本](../../pom.xml)是 AgentScope Java `2.1.0-beta2`，属于预发布版。云端和本机都通过同一份 `agent-core` 执行模型循环，分别将 DurableRuntime 连接到 PostgreSQL 和 SQLite。这里的持久化只覆盖各自宿主。

## 一次文件修改如何完成

假设用户在 Mac 选择「春季计划」项目，请助手把 `note.md` 里的周二改成周三。

1. [Flutter 本机控制器](../../../apps/flutter_client/lib/features/agent/local/local_agent_controller.dart)在选目录后启动继承本次授权的子进程，取得目录身份。用户选「可编辑」后点击发送，客户端先把操作号、会话号、模型、项目路径、目录身份、权限与消息写入独立的待发记录。
2. [DesktopHost](../../agent-desktop/src/main/java/com/donts/backend/desktop/DesktopHost.java)重新检查目录身份，核对操作号，先保存本轮再应答。即使还没创建会话，选目录和首次发送之间发生的同名替换也会被拒绝。同一操作号和原始输入只返回原任务号。
3. [DesktopEngine](../../agent-desktop/src/main/java/com/donts/backend/desktop/DesktopEngine.java)冻结本轮能力，交给共享循环。模型先调用 `read_file`，再提交 `edit_file` 的唯一匹配替换。客户端从审批事件显示原文、替换内容与相对路径。
4. [LocalRun](../../agent-desktop/src/main/java/com/donts/backend/desktop/LocalRun.java)先记下待确认的操作。收到匹配的「允许一次」后，先持久化已获准执行状态，再由 [WorkspaceEditor](../../agent-desktop/src/main/java/com/donts/backend/desktop/workspace/WorkspaceEditor.java)复核目录、目标路径与预览时的文件版本，执行变更并回读。文件在预览后已经变化时，操作失败，不能沿用旧批准。每个操作各自保存结果。
5. 回答、工具记录和用量在原对话可查。若执行器在批准后、记录结果前退出，重开后该项显示“结果待核实”。下轮模型会看到上轮状态。用户可以先只读核对 `note.md`，系统不会替用户重放写入。已完成的磁盘操作不会因为取消而回滚。

同一句话发在云端，宿主只能用那段云端对话有权访问的材料。编辑知识库文章仍走文章修订、提案与写入回执。服务器无法凭项目路径读取这台 Mac。

## 三个 Java 模块

```text
backend-app → agent ────────┐
                            ├→ agent-core → common
              agent-desktop ┘
```

| 模块 | 负责什么 | 入口 |
| --- | --- | --- |
| `agent-core` | 直接依赖 `common` 与外部库。共享 AgentScope 主循环、Durable 检查点、Super Agent 后台分工、模型 SDK、流式事件处理、上下文、工具发现、技能、交互演示、偏好召回、MCP 传输与调用校验、重试和预算规则 | [AgentScopeLoop](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/AgentScopeLoop.java)、[LeaseStream](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/LeaseStream.java)、[HistoryMessages](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/HistoryMessages.java) |
| `agent` | 云端 Spring 宿主。处理 HTTP、SSE、身份、框架租约与任务投影、提案、PostgreSQL、知识库和外部服务 | [AgentScopeEngine](../../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/AgentScopeEngine.java)、[CloudRunTools](../../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/CloudRunTools.java) |
| `agent-desktop` | 使用随包 JVM 的 Java 25 独立进程。负责私有管道、账号目录、工作区、单次批准和 SQLite 存储 | [DesktopMain](../../agent-desktop/src/main/java/com/donts/backend/desktop/DesktopMain.java)、[DesktopEngine](../../agent-desktop/src/main/java/com/donts/backend/desktop/DesktopEngine.java)、[LocalModels](../../agent-desktop/src/main/java/com/donts/backend/desktop/LocalModels.java) |

[RunBindings](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/RunBindings.java)让宿主提供注册、Harness 构造、检查点恢复和外部执行处理。[RunToolRegistry](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/RunToolRegistry.java)和 [TaskToolCatalog](../../agent-core/src/main/java/com/donts/backend/agent/application/capability/TaskToolCatalog.java)核对本轮快照、审批分类与真实工具。添加一项两端能力时，参数语义、模型提示和回执解释尽量留在核心。依赖本地路径、服务端鉴权、数据库或网络资源的实际操作留在各自宿主。

例如 `show_interactive` 两端共用校验和展示格式。`tool_search` 的成功回执才会公开其参数。文件里出现工具名不会扩权。两端的 `edit_file` 虽同名，云端操作会话沙箱，本机要核对用户选定目录和读过的版本，不能共用同一文件访问实现。

## 消息、接续与审批

两端先用 [MessageAdmission](../../agent-core/src/main/java/com/donts/backend/agent/application/conversation/MessageAdmission.java) 核对操作号和冻结输入。重发同一条消息只取原任务号，换了内容则拒绝。用户追问和后台接续都由 [DurableTurns](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/durable/DurableTurns.java) 交给原会话的主线程。[MainTurnHarness](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/durable/MainTurnHarness.java) 统一解码、检查中断点和处理框架收尾。任务归属、项目授权或云端设备会话仍由宿主核实。两端把落盘结果交给同一个回合收尾入口，按 [TaskStatus](../../agent-core/src/main/java/com/donts/backend/agent/domain/task/model/TaskStatus.java) 决定完成、等待、停止或受阻。等待期间新到的审批信号留到下一次执行处理。

例如第一轮派出三个分工，第二轮单独问天气。三个分工完成后，主 Agent 回到第一轮的目标和原预算，使用新的操作号接续。模型可以继续查资料、申请写入，或再次分工。续答按实际发生顺序展示，不凭相同任务号覆盖原答。中途的天气问题不会进入第一轮的原始目标。后台模型请求的用量只结算原任务为该分工预留的额度，分工不能写入前台任务的进度或接管其执行权。

[ApprovalState](../../agent-core/src/main/java/com/donts/backend/agent/domain/approval/ApprovalState.java) 决定是否授予一次执行权及如何结算。云端把文档修改与回执放在同一事务，重复确认读取原回执。本机对同一审批号只允许决定一次，重复决定返回已过期。当外部操作已经派发却没有确定结果时，两端都要求先核实。停止任务仍保留这项提示，不能通过恢复或修改最后一条消息重复派发。

## Flutter 路由和管道

[路由](../../../apps/flutter_client/lib/features/agent/agent_location.dart)用 `/agent?view=local` 打开本机集合。本机会话号不会混入云路由。两端复用会话列表、消息渲染和交互卡片，分别持有控制器。原有云端待发消息、任务流与导航继续走公开 API。

[LocalAgentStorage](../../../apps/flutter_client/lib/features/agent/local/local_agent_storage.dart)用服务地址和账号 ID 的 JSON 数组计算 SHA-256，作为本机存储范围。密钥和模型设置保存在独立钥匙串条目。模型密钥只随本轮私有输入传给进程，待发记录不含密钥。模型请求只连接固定的 GPT Responses 或 Gemini 官方地址。外部查询另行授权。应用登录令牌不参与这两类请求。**询问在线模型时，问题、历史和已读取的上下文会离开设备。**

[LocalAgentProcess](../../../apps/flutter_client/lib/features/agent/local/local_agent_process.dart)在打开本机功能时按账号启动进程。发布版本只启动应用内的 `Contents/Helpers/donts-agent.app/Contents/MacOS/donts-agent`，不监听端口。每行一条 UTF-8 JSON。请求用 `id` 关联响应，任务事件另带会话、操作和任务号。服务端公开的 OpenAPI 与 SSE 不受影响。

| 操作 | 保证 |
| --- | --- |
| `hello`、`capabilities` | 先核对私有协议版本 5。目录探测返回 `workspaceIdentity` 和 `commandMode`（`none` 或 `shell`）。每次发送都要指定 `access`，只有选择 `execute` 时才附带 `commandMode=shell`。执行器复核目录身份和授权。权限不匹配时，先改回草稿并重新选择 |
| `list`、`get`、`send` | 断线先读取原记录，再按操作号与内容确认是否已经受理。未确认的消息留给用户选择重试或编辑。清理旧回执失败也应保留新草稿 |
| `history` | 从 `get` 返回的 `beforeOperationId` 向前翻 30 轮。游标对应的轮次不重复返回，结果按时间正序排列。没有更早记录时游标为空 |
| `compact` | 空闲对话可按操作号和可选的 `instruction` 压缩。模型处理时仍可翻页。成功后，后续模型请求使用摘要及此后的新轮次 |
| `resume`、`steerChild`、`cancelChild` | 恢复时重新提供匹配的模型和项目授权。追加指令和单停绑定原会话、原任务和指定分工 |
| `decide`、`cancel`、`delete` | 批准绑定到当前会话和一次性审批号。停止或断开后旧批准失效。运行中拒绝删除会话，删除本机历史不会回滚项目文件 |

进程最多同时运行 4 段对话。每段对话的主回合串行执行，后台读取可以继续进行。每轮最长 15 分钟，最多 24 次模型请求、80 次工具调用。单次模型请求上限为 8,192 个输出 token、180 秒。后台结果唤醒原任务时延续原截止时间和已用额度。原文窗口最多 12 轮、24,000 个字符。窗口外最多补充最近 10 轮目标摘录与状态，未完成的流式半句话不能当作成功回执。

[DesktopSession](../../agent-desktop/src/main/java/com/donts/backend/desktop/DesktopSession.java) 在进程重启后重新核对供应商、模型、项目身份与本轮外部连接配置，再由 DurableRuntime 恢复仍可继续的工作。进程退出期间本机不会执行任务。审批、过期和结果不确定的操作仍由业务记录约束。

### 页面和模型分别读取哪些历史

以 35 轮对话为例，打开时显示第 6 至 35 轮，向上滚动才取第 1 至 5 轮。中间收到第 36 轮也不会移动旧游标。每轮用 `operationId` 定位，用户输入与助手回复共用该号，后台续答只有助手消息。页外未完成的分工仍可单独停止或追加要求。对于丢失发送回执的消息，`get` 可带 `pendingOperationId` 和 `pendingText` 直接核实是否已受理，无需翻遍历史。

[SqliteHistory](../../agent-desktop/src/main/java/com/donts/backend/desktop/SqliteHistory.java) 按原目标的受理序号读取模型历史，和云端共用 [HistoryWindow](../../agent-core/src/main/java/com/donts/backend/agent/domain/task/model/HistoryWindow.java) 与 [ConversationContextBudget](../../agent-core/src/main/java/com/donts/backend/agent/application/conversation/ConversationContextBudget.java)。滚动不会改变模型输入。手动压缩可使用尚未翻到的早期消息。摘要与覆盖到的轮次一起保存，重启后仍可接续。原始消息继续保留。见[上下文与压缩](../../../docs/designs/agent-context-compaction.md)。

## 本机能力与限制

| 本轮授权 | 可用范围 |
| --- | --- |
| 无项目 | 文字对话、工具发现、`technical-writing` 和 `interactive-visual` 两个内置技能、交互演示 |
| 只读 | 另可 `list_files`、`search_files`、`read_file`。只接受相对路径，拒绝符号链接、隐藏项、已识别的敏感文件和越界访问。单个文本文件最多 1 MiB |
| 可编辑 | 另可用 `write_file` 在已有目录新建、`edit_file` 精确替换。每项变更预览最多 64 KiB，分别审批 |
| 可执行 | 仅在 [macOS 隔离探测](../../agent-desktop/src/main/java/com/donts/backend/desktop/workspace/MacWorkspaceCommand.java)成功时另可用 `execute`。命令逐条确认，默认 30 秒，最长 120 秒。工具与审批预览说明本次命令模式，隔离探测失败时不提供命令工具 |

权限在每次发送后回到只读。首次未选目录的对话始终没有项目。系统目录授权失效后需要重新选择原项目。文件名过滤不能识别写在普通文档中的全部密钥，应只授权愿意提供给模型的工作区。

## Mac 应用如何运行 Shell

[Codex 的沙箱实现](https://github.com/openai/codex/blob/main/codex-rs/core/README.md#macos)和 [Antigravity 的终端沙箱](https://antigravity.google/docs/sandbox/)在 macOS 上都使用 Seatbelt 约束命令进程。DontsApp 保留了 Flutter 主应用的 App Sandbox 和 JVM 助手的继承权限。直接在这层沙箱里再次调用 `sandbox-exec` 会在执行脚本前失败。本机实测退出码为 71。

我们采用 [Apple 的应用内 XPC 服务](https://developer.apple.com/library/archive/documentation/MacOSX/Conceptual/BPSystemStartup/Chapters/CreatingXPCServices.html)分开两层职责。用户仍在原对话内批准命令。以 `/bin/sh verify.sh && cat result.txt` 为例，执行经过以下步骤。

1. 应用以 `--mac-app` 启动 Java。选目录和受理消息时，[MacAppShell](../../agent-desktop/src/main/java/com/donts/backend/desktop/workspace/MacAppShell.java) 都走真实执行路径，用固定的无写入命令探测。只有返回预定内容和退出码，才显示 `shell`。Java 根据实际宿主固定启动方式。旧待发的命令模式必须与当前模式一致。
2. Java 把完整脚本、目录身份、调用号和超时绑定到单次审批。批准并记录后复核目录，启动包内 [DontsShell 客户端](../../agent-desktop/src/main/macos/Client.m)。客户端同样继承 App Sandbox。它校验签名父进程、当前目录的设备号与 inode，传递打开的目录和输出管道。客户端和服务用[签名要求](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements/)互验包内对端。
3. [私有 XPC 服务](../../agent-desktop/src/main/macos/Service.m)由系统按需启动，使用当前用户身份和 Hardened Runtime。它独立签名，不继承主应用的 App Sandbox。没有常驻服务、监听端口、管理员授权或全局注册。[执行器](../../agent-desktop/src/main/macos/Execute.m)只允许固定入口 `/usr/bin/sandbox-exec` 加载编入服务的[权限规则](../../agent-desktop/src/main/resources/desktop/shell.sbpl)，然后交给 `/bin/sh -P -c`。外部不能替换策略、程序和环境。脚本由 Shell 解析。
4. 每次调用有独立的进程组、临时 HOME 和 TMPDIR。固定 PATH 优先使用 `/Library/Developer/CommandLineTools/usr/bin`，再用 `/usr/bin:/bin`。禁止网络。允许读系统库和指定工具链，读写项目与本次临时目录。隐藏项和[敏感名称](../../agent-desktop/src/main/resources/desktop/private-name.regex)受保护。用户安装的工具与缓存可能不可用。命令仍能读取普通文件中未识别的隐私信息。只应授权可信项目。
5. Java 持续排空输出，裁剪后交给模型。进程退出码通过独立管道返回。服务运行期间复核目录身份。项目被替换、取消、连接中断、超时和前台进程退出都会触发进程组清理。取消时客户端在原连接上通知服务，Java 持有项目锁限时等待清理回执。未取得确定回执的操作按结果待核实处理。超时后即使重启仍显示超时原因，不自动重放。执行记录不另存命令或输出，消息正文可能包含它们。

脚本可改删项目文件，批准整条命令后不会分别请求文件写入授权。审批冻结了命令文本与项目身份，不会冻结脚本文件或它调用的程序内容。命令结束后不会回滚磁盘变更。

普通 Shell 不读取 `.git`。仅应用内的 `execute` 支持可选布尔参数 `git_read`。设置为 `true` 时，权限、命令、目录和超时一并绑定到本次审批。审批事件和持久化的操作记录都有 `gitRead: true`，不改变本轮其他调用。允许读历史意味着也能读到已提交后删除的内容，输出仍会交给模型。

获准后，[只读策略](../../agent-desktop/src/main/macos/git-read.sbpl)禁止写入整个项目，额外开放根仓库的 HEAD、索引、部分引用和对象文件。两个阶段共用截止时间。先在受限进程中运行固定的[准备脚本](../../agent-desktop/src/main/macos/git-view.sh)，仅在本次临时目录建立 Git 视图。再锁住视图和包装命令，由另一受限进程执行用户批准的脚本。可在根目录调用 `git status --short`、`git diff` 和 `git log`。只读约束由系统沙箱执行，即使调用其他命令也不能写入项目。

不暴露仓库配置、钩子、远程引用目录或用户配置。隐藏文件和部分引用不可读，状态、忽略规则及差异可能与终端不同。指向其他目录的 `.git` 文件和缺少命令行工具的环境返回 `command_git_unavailable`，不会改用普通 Shell 重放。

单次命令也可用 `runtime` 申请 `java` 或 `node`，与只读 Git 互斥。Java 内部以 [ShellAccess](../../agent-desktop/src/main/java/com/donts/backend/desktop/workspace/ShellAccess.java) 绑定权限和审批。客户端只传固定枚举值。只有批准后，[XPC 服务](../../agent-desktop/src/main/macos/Runtime.m)才从标准目录查找程序，校验真实路径与签名。服务不能接收模型指定的安装路径或环境变量。找不到时返回 `command_runtime_unavailable`。

- [Java 权限](../../agent-desktop/src/main/macos/java.sbpl)覆盖用户或系统 `Library/Java/JavaVirtualMachines` 下 JDK 的 `java`、`javac`、必要的运行库和系统版本信息。
- [Node.js 权限](../../agent-desktop/src/main/macos/node.sbpl)查找 `~/.nvm/versions/node` 下的 Node 或独立安装的 `/usr/local/bin/node`，开放对应程序及内置测试依赖的系统信息，包括主机名。

两种权限都只允许查询已授权路径上层目录的元数据，不能借此列出目录或读取相邻文件。项目仍可写，个人包缓存和全局依赖不会随工具链自动开放。

隔离探测失败时不提供命令能力。原操作号只允许核对同一输入的回执。改变命令模式或授权范围时必须使用新操作号，重新确认权限。

## 本机长期记忆

本机工具使用 [MemoryToolProtocol](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/memory/MemoryToolProtocol.java) 的个人偏好动作、校验和回执。云端额外支持历史任务查询。[DesktopMemory](../../agent-desktop/src/main/java/com/donts/backend/desktop/DesktopMemory.java) 按账号、项目路径与目录身份过滤，未选项目时只读同组条目。开启后每次模型请求前都经 [PersonalMemoryContext](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/memory/PersonalMemoryContext.java) 临时注入召回内容。两端主任务由 [SelectedTaskModel](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/model/SelectedTaskModel.java) 在取得并发许可后读取当前偏好。没有输出的请求重试时，从原始历史重新构造上下文。子任务和摘要压缩不注入这份偏好。

模型提议新增或更改正文、主题、适用场景时，每个新值都必须是本轮用户原话的单行连续片段。在本机消息长度上限内按清洗后的完整消息核对，独立段落位于长消息中部也能命中。引用块、代码围栏、凭据行不会作为原话。更正时可省略原有主题或场景。更正、遗忘也需要独立批准。同一项目和场景里重复保存同一主题时，返回 `UNCHANGED` 和现有修订号。助手可以据此申请更正，不能直接覆盖。其他主题下已有相同内容时，仅提示未新增。

[本机记忆管理](../../../apps/flutter_client/lib/features/agent/local/local_agent_memory.dart)使用私有 `memory` 请求，支持 `list`、`settings`、`correct`、`forget`、`clear`。启停与清空校验整个账号的修订，更正和遗忘校验单条修订。[SqliteMemory](../../agent-desktop/src/main/java/com/donts/backend/desktop/SqliteMemory.java) 在账号业务库内保存最多 256 条偏好。关闭不会清空，也不会同步到云端。

云端另外提供知识库、附件、云端账号记忆、自定义技能、MCP OAuth 与写提案、定时运行。本机支持应用运行期间的后台分工，未启用视觉输入。

## 本机 MCP

[本机连接表单](../../../apps/flutter_client/lib/features/agent/local/local_agent_mcp.dart)只保存一个固定的公网 HTTPS 地址、1 至 16 个完整的原生工具名和可选的专用 Bearer。只在勾选的这一轮附加到私有 `send.mcp`。不传应用登录令牌、云端连接或模型密钥给 MCP。待发文件只增加随机连接版本，连接或凭据修改后该版本失效。无论是否选择项目，外部查询都不会改变项目访问权限。

1. [DesktopMcp](../../agent-desktop/src/main/java/com/donts/backend/desktop/mcp/DesktopMcp.java)离线校验配置。模型只得到连接名 `local` 和用户选择的工具名。例子中的 `tool_search` 需指定 `connectionId=local`、`kind=read` 和 `query=microsoft_docs_search`。用户批准 `mcp_discover` 后才连接、初始化并读取目录。
2. [McpReadClient](../../agent-desktop/src/main/java/com/donts/backend/desktop/mcp/McpReadClient.java)通过共享的 [BoundedMcpHttpClient](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/mcp/transport/BoundedMcpHttpClient.java) 发起 Streamable HTTP 请求。核对并固定公网解析地址，按原域名校验 TLS。拒绝重定向、系统代理、内网与保留地址。默认使用系统解析，若网络返回 `198.18.0.0/15` 等合成地址，将拒绝连接。仅支持有界 JSON 与 SSE 应答，目录最多 20 页、256 项、1 MiB。要求工具明确声明只读且无破坏性标记。服务端指令、示例和未授权的工具不会注入模型。
3. `mcp_call` 仅支持 `mode=query`。本机按筛选出的输入定义检查实际参数，显示服务地址、工具名和完整外发内容。只有批准该次操作才重新读取目录并验证定义。两端复用 [McpCallGuard](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/mcp/McpCallGuard.java) 在实际派发处核对目标和参数。更改定义、改投地址、审批过期或拒绝均不能沿用授权。单次审批后的执行预算为 30 秒。
4. 历史保存操作种类、工具名、摘要和结果状态，不保存连接配置、原始参数或工具响应。模型对话正文可能引用用户输入与外部结果。查询已派发而未取得可验证的响应时标为结果待核实，不自动重发。删掉本机连接不会撤回已发出的请求。

默认不启用外部 DNS。只有用户为该连接选择 `publicDns=true`，且本次审批写明解析方并获准时，[McpPublicDns](../../agent-desktop/src/main/java/com/donts/backend/desktop/mcp/McpPublicDns.java)才会向固定的 [Cloudflare 1.1.1.1](https://developers.cloudflare.com/1.1.1.1/encryption/dns-over-https/make-api-requests/dns-json/) 查询服务域名的 A 和 AAAA 记录。该独立请求不含端点路径、MCP 查询或认证信息。只允许合法的公开注册域名，IP 字面量不启用此选项。校验问句和别名链，拒绝截断、无结果及混入私网或保留地址的应答。本次握手和调用使用核对过的同一组公网地址。解析失败不会自动切换，系统、模型和云端的解析不变。更改地址会重置该选项，更改解析方式会使旧待发授权失效。

本机不启动 stdio 服务，也不接收远端写入、OAuth 或连接扩权请求。云端流程见[远程 MCP 连接](../../../docs/designs/agent-mcp-connections.md)。

## 只读子任务

[DelegatedTaskEngine](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/delegation/DelegatedTaskEngine.java) 解码主模型提交的分工并立即返回受理回执。[SuperAgentRouter](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/superagent/SuperAgentRouter.java) 通过 `AgentScopeAdapter.forHarness` 注册 `AsyncSubagent`，向已获准的工作发出 `start_job`，无需另一次供应商请求。AgentScope Durable Job 负责执行、追加、停止、检查点和完成通知。

每批 1 至 3 项，同一目标累计最多 9 项，每项最多 12 轮。两端使用[同一预算规则](../../agent-core/src/main/java/com/donts/backend/agent/application/task/port/TaskBudgetStore.java)。即使只剩两次请求，分工和自动压缩也只能再取一次，必须留下主模型的一次完整回答额度。

[DesktopDelegation](../../agent-desktop/src/main/java/com/donts/backend/desktop/DesktopDelegation.java) 给每项分工单独的输入、上下文和项目授权。子任务不继承父对话、记忆或其他分工内容。未选项目时只能基于输入分析。已选项目时只能使用父任务已获准的列目录、读文件和搜索工具。子任务的读取不能代替父任务编辑前的版本检查。不能执行命令、联网使用外部工具、提议写入或再委派。云端任务的全局只读策略仍然禁止委派。

每项分工由 `child` 事件更新。`steerChild` 把用户的补充发送到原分工。`cancelChild` 先记下停止意图，再请求框架取消。其他项照常进行。晚到的用量可以补记，旧进度不能恢复已停止的任务。终态与重启后的历史返回 `children`，包括序号、短标题、状态、已读路径和用量。每项用量已计入原任务合计。

各项结束后，有可用结果时，宿主按原分工顺序合并并唤醒原会话的主循环一次。全部停止不会再产生主答。结果超过 4,000 个码点时标记截断，桌面端不提供云端全文引用。需要写文件时，主 Agent 仍须在原项目内核验版本并申请批准。见[三项核对后保存一篇文章](../../../docs/designs/agent-subagents.md)。

## 本机数据库和执行检查点

账号目录位于 `agent-local-v1/<scope>`。[DesktopDatabase](../../agent-desktop/src/main/java/com/donts/backend/desktop/DesktopDatabase.java) 在进程内持有写锁，校验 SQLite 应用标识和版本，按版本顺序执行建表和更新脚本。每个账号独立使用一个 `agent.db`。[SqliteConversations](../../agent-desktop/src/main/java/com/donts/backend/desktop/SqliteConversations.java) 保存会话、消息、分工和操作回执，个人偏好也保存在同一账号库中。Java 进程与 Flutter 通过私有管道逐行传递 JSON 消息。

[DesktopState](../../agent-desktop/src/main/java/com/donts/backend/desktop/DesktopState.java) 为每段对话打开独立的 `<conversationId>.durable` 目录。AgentScope `LocalBackend` 在这里保存执行线程、检查点和后台 Job。业务库用原任务号和操作号核对受理与回执，框架恢复不能绕过原批准。

业务库启用 WAL 和完整同步。会话、任务、轮次、步骤、审批回执、子任务、个人记忆、设置与摘要分别存储。追加消息和更新回执在短事务里检查会话修订号。记忆修改和批准成功的回执同事务写入，两端通过 [PreferenceChange](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/persistence/memory/PreferenceChange.java) 判断主题重复、版本冲突、更正和遗忘。删除会话先记录删除意图，再清理该会话的框架目录和业务记录。删除不会清空账号记忆。

## 验证入口

- [随包 JVM 构建和模型验收](../testing.md#本机-agent-与随包-jvm)列出打包、同端重启与付费模型的独立检查入口。打包通过不代表已经调用真实模型。
- [桌面业务测试](../../agent-desktop/src/test/java/com/donts/backend/desktop/DesktopConversationTest.java)只替换模型边界，验证并发、审批、中断、目录替换和账号隔离。[Flutter 流程测试](../../../apps/flutter_client/test/features/agent/local_agent_test.dart)还检查账号分隔、待发与草稿。
- [云端 HTTP 验收](../../backend-app/src/test/java/com/donts/backend/integration/UnifiedAgentIT.java)实际经过鉴权、工具发现、审批与后台调度。两端使用同一 Java 核心，云端应用仍只打包服务端模块。
