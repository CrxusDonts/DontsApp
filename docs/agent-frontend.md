# Agent 工作区

[文档](README.md) / [个人 Agent](internal-agent.md) / Web 与 Flutter

**切到别的页面，又回到这次任务时，应当看到什么？** 编辑中的文字来自本机草稿，正在发送的消息按 `operationId` 与回执合并，已受理的任务按会话快照和增量事件还原。这三个阶段分别有自己的数据来源。

[图解一次请求和两次排队](agent-protocol.md) · [查看完整报文](examples/agent-edit.json) · [查阅 API](agent-runtime.md#核心接口速查)

## 打开对话

- **Mac 的执行位置**在侧栏选择。选择「本机」进入[独立的本机历史](../apps/flutter_client/lib/features/agent/local/local_agent_screen.dart)。每段对话的执行位置固定。[本机控制器](../apps/flutter_client/lib/features/agent/local/local_agent_controller.dart)由登录会话持有，切到云端或别的文档后，原任务仍可运行。退出账号会断开对应进程。目录、密钥、写入确认和中断处理见[一段对话在哪里运行](agent-runtime.md#一段对话在哪里运行)。
- **Web** 的 [Agent 完整页](../apps/web/src/features/personal-agent/agent-page.tsx)和文章右侧面板复用会话逻辑。完整页不重复挂载面板。在侧栏打开文件或产物时可以定位到完整页的对应任务。
- **Flutter** 从 [Agent 首页](../apps/flutter_client/lib/features/agent/agent_home.dart)发起对话。桌面可并排阅读，窄屏用自适应面板逐层查看材料、执行详情和设置。Android 首屏与导航见 [Android 客户端](android.md)。
- **跨端定位**使用会话、任务和提案 ID。Web 支持 `/agent?c=<conversationId>&task=<taskId>&proposal=<proposalId>`。定时任务的单次运行同样可以回到原会话。定位到提案后仍由用户决定是否确认。

在窄屏 Web 的「概览」里，直接滑动内容查看子智能体。要关闭面板，请向下拖顶部把手。开启减少动态效果后仍可拖动。在桌面原生端，用 Tab 移到「对话操作」会显示菜单按钮，按 Enter 打开菜单。

首页的「继续最近对话」优先列出有待处理事项的会话。点有待确认提案的一行，可以直接回到相应任务核对内容。普通会话回到对话本身。两端共用 [DesignMe Soft 的交互设计](../apps/web/src/features/personal-agent/designme/UPSTREAM.md)，字体、颜色与浮层见[设计系统](design/design-system.md#agent-与-designme-soft)。

桌面并排查看对话和预览时，拖动分隔条，松手后记住宽度。拖到一半按 Esc 会退回之前的宽度。双击分隔条恢复默认，聚焦分隔条后也可以用左右键微调。

## 从输入到回执

以下工作集、文章、计划与审批操作由云端提供。本机复用会话列表、消息渲染和交互演示，另有独立的项目授权与文件操作回执。

输入 `@资料`，用上下键选择页面或卡片，再按回车挂载。候选仍在加载时按回车会保留草稿。按 Esc 关闭候选后可以继续编辑。用 `/` 选择命令或技能时，上下键同样跳过不可用项。

同时添加一份有效的 CSV 和一个空文件，CSV 会进入上传队列，空文件会按名称提示。每个文件最大 6 MiB，单次任务最多添加 5 个本地文件。拖入应用内页面会添加引用。


在 Web 文章侧栏里新开对话，输入框会显示一条可移除的文章引用。直接问“这篇笔记里最多重试几次？”就能用到它。还没开始起草时，引用随当前文章切换。开始输入后，草稿保留当时看到的引用和修订号。手动移除引用、恢复已有草稿或接着聊时，界面不会自动追加文章。切回某篇文章时，侧栏记住的是这篇文章上次选择的对话。

| 时机 | 客户端怎么做 |
| --- | --- |
| 还没发送 | 首页和新对话共用起草内容。已有会话的输入草稿按 API origin、账号与会话隔离。用 `@` 添加引用、`/` 选择技能或执行 `/compact`，在模型选择器里调整支持的思考强度。 |
| 点了发送 | 首条消息触发建会话。先显示本地消息，服务器受理后合并回执。发出后继续输入的下一条草稿独立保留。请求结果未知时，用原操作 ID 核实或重试。 |
| 前一轮还在跑 | 新请求可排队，排队中的文字能修改或移除。要调整当前目标，可把纯文字补充给当前任务。附件、引用和技能随独立任务发送。 |
| 等待决定 | 区分提案、问题和授权。切换会话审批模式时同步 `approval_mode_changed`，发送携带 `expectedApprovalMode`。账号默认值只影响新会话。[审批范围](internal-agent.md#哪些事需要我决定) |
| 想修改上一条 | 仅在最近一轮符合条件时显示「编辑」。暂存当前草稿，回填有效目标与可恢复引用。取消后恢复草稿，提交时带上 `replaceTaskId` 和 `replaceTaskRevision`。遇到 `409` 保留输入。已落库的文章、计划和记忆不会随替换自动撤销。 |

## 核对一次修改

以“预发的回调超时改为 6 秒，生产保持 3 秒”为例。勾选「本次只读」时，限制覆盖本次任务及其补充和继续。在同一对话发送新任务时单独选择权限。

| 看到什么 | 怎样判断结果 |
| --- | --- |
| 助手先提问 | 逐题选择或补充说明，也可以展开全部检查。Web 可用方向键在选项间移动。提交回复后，助手才拿到这些答案。 |
| 查看差异 | 行内的「3 → 6 秒」表示预发从 3 秒改为 6 秒。Web 切到「按行对照」可核对行号，Flutter 可展开修改前后的文字。确认生产仍是 3 秒再决定。审批对整份提案生效。 |
| 新建文章或没有文字差异 | 新建文章默认预览全文。图表、作品和排版调整先看预览，文字相同也可能改了格式。 |
| 同一篇文章有多份提案 | 切换时看标题前的状态。补充要求使旧提案取消，主动放弃的提案显示为已拒绝。点开历史提案可以回看，实际保存结果以回执为准。 |
| 已自动编辑 | 连续修改会合并显示。点「展开明细」，按文章标题和时间核对每次修改。窄栏把标题放在操作上方。「较早修订」标记同篇文章的旧记录，点该行「查看变更」可核对当时的修改。 |
| 文章已更新 | 旧提案未应用。「起草重试请求」会把重新读取最新版并保留其他改动的要求填进输入框。检查后自行发送，新提案仍需按当前审批模式处理。 |

任务还在运行时，可以在输入框上方的「待处理任务」里编辑或移除排队的消息。比如“生产保持 3 秒”需要马上生效，点「补充到当前任务」。继续留在队列里则会作为新任务执行。编辑队列时，输入框里未发送的草稿会保留。[桌面和窄屏验收](../apps/web/scripts/agent-queue-acceptance.mjs)同时检查两条排队消息占用的高度、刷新恢复和草稿保留。

## 跟进后台分工

请 Agent 分别核对 Pi Agent 的源码和事件记录。看到主 Agent 先答「已交给后台核对」后，可以继续问下一个问题。同批分工结束并取得可用结果后，主 Agent 会在原对话接着处理。原答和中间的问答都留在原位，新的审批或汇总出现在后面。需要保存文章时，仍要核对提案和保存回执。

- **只补充给其中一项。** 在运行中的「源码核对」旁点「追加指令」，输入「请附上行号」。指令沿用该子任务的上下文和只读权限。回执不确定时用「核实并重试」，主输入框的草稿保留。
- **只停止其中一项。** 点对应子任务的停止按钮。其他分工继续，主 Agent 仍可汇总已有结果。
- **停止这轮后续工作。** 主答后仍有子任务运行时，点该组的「停止整组」。已交付的回答、已保存的修改和其他轮次的分工保留。主 Agent 已接续运行时，使用主任务的停止按钮。

重连时按[原任务与接续时间](agent-protocol.md#后台分工怎样唤醒原任务)核对回答顺序。参见 [Web 断线与审批验收](../apps/web/tests/e2e/agent-worker-fixture.spec.ts)、[Flutter 云端回归](../apps/flutter_client/test/features/agent/agent_subagents_test.dart)和[本机回归](../apps/flutter_client/test/features/agent/local_agent_workers_test.dart)。

## 读懂一轮回答

执行记录按任务归组。展开步骤查看模型提供的公开摘要或每次工具调用的输入和结果。并行子任务分别显示进度、状态和可用操作。打开「执行轨迹」可按时间定位，在 Web 用上下方向键移动、左右方向键展开或收起分支，按 Enter 查看详情。

执行步骤和工作区文件可以随时展开或收起。Web 展开执行步骤时会尽量保持标题原位。如果标题紧挨输入框，对话会向上滚动，让首条步骤避开「回到最新」按钮。系统开启「减弱动态效果」时，列表会直接切换到目标状态。

展开子任务后，如果「读取中」变为「完成读取」，这条步骤会在原位更新。短步骤的色条有最小宽度，具体用时看「耗时」一列。记录为 0 毫秒的步骤显示 `0ms`，缺少计时数据的已结束步骤显示横线。

| 看到的内容 | 打开后读到什么 |
| --- | --- |
| 用户消息上的文章 | 发送时的标题、用途与版本留在消息上。进入原文需要当前访问权限。 |
| 回答中的来源 | `dontsapp-material:` 指向任务读取过的材料，可从[材料预览](../apps/web/src/features/personal-agent/workspace/inline-material-preview.tsx)分页阅读。按来源类型筛选时保留正文引用的原编号。 |
| 回答中的文章、收集卡片或文件 | `dontsapp-ref:` 链接用于打开对应对象，不能单凭链接认定它是回答的证据。参见 [Web](../apps/web/src/features/personal-agent/messages/inline-work-ref-chip.tsx) 和 [Flutter](../apps/flutter_client/lib/features/agent/agent_inline_ref.dart) 的行内展示。 |
| 上下文表盘 | 分段色条显示系统与工具、历史对话等内容各占整个窗口的比例，用量来自快照与事件中的 `contextUsage`。需要整理历史时，从表盘提示或 `/` 菜单回到输入框执行[会话压缩](designs/agent-context-compaction.md)。 |

**把回答带到别处。** Web 保留引用文字，点编号可查看当时读到的资料。「复制回答」保留 Markdown 和普通链接，将正文中的内部引用和工作区链接转为可读文字。代码示例原样保留。

**把回答转为图解。** 在 macOS 客户端打开回答下方的「转为图解」，鼠标从「时间线」移到同一行右侧的空白处，整行仍显示同一块圆角高亮。移到「指标卡」时，高亮跟随鼠标切换。悬停只提示将要选择的形式，点击后才会发送追问。参见[菜单实现](../apps/flutter_client/lib/features/agent/agent_answer_actions.dart)和[交互测试](../apps/flutter_client/test/features/agent/agent_genui_and_slash_commands_test.dart)。

**试着切换条件。** 输入 `/交互 研究笔记写到一半，浏览器断线和服务重启有什么区别？`，也可以对某条回答选择「转为图解 → 交互演示」。后者会发送针对那条回答的追问，带上该回答实际使用的材料引用（去重后最多 10 项）。当前草稿及其附件留在输入框。回答完成后，可以点选「服务重启」，对比仅存内存和每步保存的任务各自从哪一步继续。展开演示再收起，仍然选中「服务重启」。数值比较始终使用同一把刻度。

切换只改变本地显示。点「按这个情况追问」会把当前选择和结论追加到输入框，保留已有草稿，编辑后再发送。复制回答只带正文，演示内容缺失或不完整时也能读到结论。参见[交互演示示例与边界](designs/agent-interactive-answers.md)。

**查看定制内容。** 只有需要自由输入、连续计算等定制行为时，才用 `dontsapp-widget` 在隔离预览内运行自包含页面。普通 `html` 和旧的 `dontskb-widget` 都按代码展示。重新发起交互演示可针对旧回答生成新的解释。

**阅读和复制公式。** Web 按需加载 KaTeX，将 `\(…\)`、`\[…\]` 和 `$$…$$` 中的公式显示为 MathML。复制回答时保留公式源码。无法解析的公式显示原文，单个美元符号表示的金额、Shell 变量及代码示例按普通 Markdown 处理。

即使没有回答文字，也能从任务中打开已交付的文件。文章附有多份产物时，展开「工作区文件」即可选择具体文件。同一路径的 `v1` 和 `v2` 会分开列出。旧版本不可用时请重新选取，预览不会拿最新内容代替它。

Web 概览分别统计产物、文件和资料。回答结束后，普通代码块上的「下载到本地」把这一段文字保存在浏览器本地。标记为 `md` 或 `markdown` 的块保存为 `.md`，其他代码按 `.txt` 保存。这个动作不上传附件，也不产生服务端文件交付回执。

## 找回材料、权限和计划

- 同名文件分属预发与生产两个目录时，在「文件」输入路径片段，例如 `staging/config`。筛选时展开匹配目录，清空后恢复原折叠状态。
- 在「长期记忆」同时使用关键词和「有来源对话」，可从记忆回到产生它的对话。清除筛选只改变列表显示。
- 在「连接与授权」分开核对连接状态和已授权工具。启用 Bypass 后，尚未获准的访问仍然需要单独授权。具体边界见[运行说明](agent-runtime.md)。
- 在「定时任务」目录用开关暂停和恢复计划。开关随服务端确认的状态更新。若请求中断，请先重新核对计划。因会话已满而暂停的计划需要在新对话中重新安排。

## 停止后还能看到什么

比如查阅 PiAgent 笔记时点了停止。若只执行了搜索，Web 和 Flutter 显示「已停止 · 尚未生成回答」。已有回答文字时显示「已停止 · 已保留生成的回答」。两端都能在执行详情里查看这轮使用的模型（服务端有记录时）。

停止后不再把回答列为待处理。其他未交付项标为未完成，结果未知的外部操作仍需核实。已经保存的文章不会因停止而撤回。是否可以继续取决于[任务状态和恢复权限](agent-protocol.md#换条路径任务会停在哪里)。

## 断线后怎样恢复

云端先取快照，再从快照的 `sequence` 续订。遇到序列缺口或过期游标时重取快照。服务端每 15 秒保活，24 秒轮换连接。两端观察器约 30 秒无响应后重连，退避为 1–15 秒。遇到 `401/403/404` 停止重连。离开会话只会断开观察，主动停止要发送取消请求。

Flutter 流式接收超时为 45 秒。两端手动压缩都为同步响应预留 105 秒。Flutter 的 MCP 写入确认与工具探测预留 40 秒，博客元数据建议预留 55 秒。排查超时时，应先区分普通 HTTP、事件流和后台任务三者的状态。

| 排查方向 | Web | Flutter |
| --- | --- | --- |
| 发送、草稿和回执 | [任务操作](../apps/web/src/features/personal-agent/runtime/use-agent-task-actions.ts) · [待发送消息](../apps/web/src/features/personal-agent/runtime/pending-messages.ts) | [任务请求](../apps/flutter_client/lib/features/agent/agent_task_requests.dart) · [待确认请求存储](../apps/flutter_client/lib/features/agent/agent_submission_store.dart) |
| 快照与事件合并 | [API](../apps/web/src/features/personal-agent/personal-agent-api.ts) · [会话订阅](../apps/web/src/features/personal-agent/runtime/use-conversation-stream.ts) | [会话观察器](../apps/flutter_client/lib/features/agent/agent_conversation_observer.dart) |
| 回答顺序与阅读位置 | [流式合并](../apps/web/src/features/personal-agent/runtime/task-stream-reconcile.ts) · [消息](../apps/web/src/features/personal-agent/messages/) | [组装](../apps/flutter_client/lib/features/agent/agent_transcript.dart) · [列表](../apps/flutter_client/lib/features/agent/agent_thread_view.dart) · [单轮](../apps/flutter_client/lib/features/agent/agent_run_turn.dart) |

### 恢复本机任务和待发消息

Mac 重连本机进程后，先按会话和 `operationId` 核对已受理的消息。已受理的不会再发。尚未确认的消息保留原文和操作号。若待发记录缺少原项目身份、命令模式无法核对或外部连接已变更，点「改为草稿」，重新选择需要的授权后再发送。

打开显示「等待恢复」的对话时，客户端按原模型和项目逐组核对授权。需要原 MCP 连接时才读取相应凭据。按提示选择原模型、重新授权原目录或核对连接。若只有后台分工待恢复，可以先编辑草稿，各组确认后再发送或追加指令。也可以直接停止未恢复的任务，无需补齐密钥。主 Agent 唤醒时会保留正在编辑的草稿，并提供停止操作。

[本机协议](../backend/agent-desktop/src/main/java/com/donts/backend/desktop/DesktopHost.java)使用 IPC 版本 3。`get.children` 包含各轮仍在运行或待汇报的子任务，操作按各自的 `taskId` 归属。`wake` 沿用原任务号并使用新的 `operationId`。停止主轮和审批都要核对这两个标识，避免旧按钮作用于新回合。恢复回执和待发核对见[本机恢复逻辑](../apps/flutter_client/lib/features/agent/local/local_agent_recovery.dart)。

## 复现跨端验收

在根目录准备当前 Java 构建、固定 Flutter SDK、Web 依赖和可用于隔离测试的 Docker。以下命令创建临时账号、数据库、对象存储和可控模型服务。每次执行使用独立资源。

```sh
python3 apps/flutter_client/scripts/test_java_workspace.py --agent-review \
  --jar backend/backend-app/target/donts-backend.jar --flutter "$(command -v flutter)"
```

脚本向隔离账号写入文章和一次定时运行，通过 Java API 等待运行完成，再输出私有配置文件的位置。Web 和原生端可使用同一份测试数据，对照首页、会话、计划目录以及单次运行详情。配置含临时账号口令，勿纳入截图和提交。结束脚本会释放本次创建的服务。

原生首发验收将网络受理分为三个可控阶段，检查发送反馈、正在输入的草稿、确认后的用户消息、文章访问状态和运行深链。在同一命令中把 `--agent-review` 改为 `--agent-first-send` 即可在 macOS 上运行。额外传入 `--android-emulator <序列号>` 可在专用 Android 模拟器上运行，测试会安装调试版应用。浏览器的执行长列表、审批、产物与模型选择场景见[测试说明](testing-and-environments.md)。
