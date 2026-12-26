# 后台分工怎样接回原对话

[文档中心](../README.md) / [内置助手](../agent-runtime.md) / 只读子任务

## 从三份记录到一篇文章

假设知识库里有采摘、装箱和冷藏三份记录。你可以在云端对话里一次交代完整目标。

> 请分三项并行核对采摘、装箱和冷藏记录。先告诉我已经安排好了。全部核对完，帮我写一篇《青梅采后流转记录》，保留每份记录的回执编号，交我确认后保存。

1. **先收到受理答复。** 主 Agent 把三项工作一起交给后台。对话中可以查看每项的角色、进度和状态。此时只确认分工已经受理，还没有创建文章。
2. **分头读取原文。** 三个子 Agent 分别查到采收 240 公斤、装箱 30 箱且每箱 8 公斤、冷藏温度 4 摄氏度。每项还带回自己的回执编号。先读完的一项会单独显示完成。
3. **原任务自动继续。** 三项都结束后，主 Agent 按派发顺序一次拿到结果，核对 30 × 8 = 240，再调用写入工具拟稿。无需发送“继续”，原来的受理答复也会保留。
4. **审核后保存。** 阅读权限只允许查资料。新建文章会改变知识库，默认要由你确认具体标题和正文。审批前先核对三个编号。批准后查看保存回执和文章内容。重复确认同一提案只会取回原回执。

如果你只要求核对资料，主 Agent 可以直接汇总作答。是否继续调用工具，取决于原始目标、可用证据和当前权限。

## 等待期间可以做什么

- **继续聊天。** 在原会话另发“帮我解释冷链术语”，已受理的问题排在后到的后台接续之前。两者各自保留目标。后台完成通知不会变成一条冒充你发出的新消息。
- **补充某一项。** 从装箱分工的详情追加“把箱号也按原文列出”。只有这项运行中的分工收到指令。重复发送同一操作号和同一内容只追加一次。分工已经结束时，新指令会被拒绝。
- **单独停止。** 采摘和装箱已完成时，停止最后一项冷藏核对仍会触发一次汇总。主 Agent 能看到哪项被停止，不能从其他两份记录推断冷藏温度。若没有任何可用的成功结果，系统不会另起一轮汇报。
- **停止整个任务。** 对仍在执行的主任务发出停止请求会连同在途分工一起停止。模型已经收到的请求仍可能产生用量。迟到的结果不能重新激活已停止的分工。

## 资料在哪里读取

一条会话固定使用一个执行端。在 Mac 上运行同一案例时，把三份原始记录放在已授权的项目目录，要求主 Agent 将文章保存为项目内的 Markdown 文件。

| 能力 | 云端会话 | Mac 本机会话 |
| --- | --- | --- |
| 子任务可用的工具 | 本人知识库、收集与会话引用。工具上限为 `search`、`read_doc`、`read_ref` | 当前项目中的 `list_files`、`read_file`、`search_files`。未授权目录时只能分析分工所带资料 |
| 写入由谁完成 | 主 Agent 通过原任务的文档工具发起提案 | 主 Agent 通过本机工作区工具申请文件操作。子任务读取过的版本不能替代主 Agent 的编辑前检查 |
| 进度与详情 | Web、Flutter 从会话事件接收摘要。打开详情时按需读取步骤、材料和结果 | 本机事件及该对话的本地记录提供进度、读过的路径和用量 |
| 重启条件 | 校验原账号、设备会话、目标修订和预算周期。目标已变、任务已被替代或授权失效时不能自动接续 | 原 Mac 重新绑定模型和项目权限，有外部连接时还需核对原配置。助手进程退出期间没有本机计算 |

双方都只开放主任务已获准且无需额外确认的只读工具。每项只看到自己的目标、角色、背景和后续追加，不能继承整段对话、读写长期记忆、使用 MCP、执行命令、写入或再次委派。子任务结果只作资料使用。共享摘要最多保留 4,000 个 Unicode 码点，截断后必须区分摘要和原文。云端有全文引用时可在详情继续核对。

## 哪些由框架负责

[分工入口](../../backend/agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/delegation/DelegatedTaskEngine.java)一次受理 1 至 3 项工作。当前目标累计最多 9 项，每项最多 12 轮。分工从原任务的模型与工具预算中扣费。

云端和本机使用[同一套预算规则](../../backend/agent-core/src/main/java/com/donts/backend/agent/application/task/port/TaskBudgetStore.java)。假设还剩两次模型请求，子任务和自动压缩同时申请，最多放行一次。最后一次请求及对应的完整输出额度留给主回答。模型用量未确认时仍占用已预留的额度。后台唤醒和进程重启都沿用原预算。

[Router](../../backend/agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/superagent/SuperAgentRouter.java) 用 AgentScope 的 `HarnessAgent`、`AsyncSubagent` 和 `AgentScopeAdapter` 注册只读角色。主模型已经决定分工，Router 只在本地把已受理的调用交给 `start_job`，不会再请求供应商决定分工。AgentScope Durable Job 管理执行、检查点、追加、取消和完成通知。

框架把完成通知送回启动 Job 的路由线程。[云端宿主](../../backend/agent/src/main/java/com/donts/backend/agent/infrastructure/engine/durable/cloud/BackgroundCompletionDelivery.java)和[本机宿主](../../backend/agent-desktop/src/main/java/com/donts/backend/desktop/DesktopSession.java)检查原任务是否仍有权接续，把整组结果交给同一会话的主线程。[主循环](../../backend/agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/BackgroundInput.java)只注入一次这组结果。审批和工具调用仍走原任务的权限检查。

### 中断后从哪里恢复

- **已受理但还没看到 Job 编号。** 按原调用号核对持久化回执，避免再次发起同一批分工。
- **读取中断。** 若框架记录了读取请求却没有可用结果，[只读 Worker](../../backend/agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/superagent/SuperAgentWorker.java)会向框架提交读取失败。模型需要这份证据时可在剩余额度内重新读取。若进程在提交失败回执之前再次退出，恢复会核对该 Job 的等待状态。
- **批准后的命令结果不明。** 读取中断的处理仅适用于后台只读工具。审批过的写入和命令须核实原操作回执，不能因进程重启就再次执行。

## 继续核对

- [云端详情和追加接口](../../backend/docs/agent-runtime.md#派生子-agent)与[本机只读分工](../../backend/docs/designs/agent-core.md#只读子任务)列出具体协议。
- [真实模型验收](../../backend/docs/testing.md#agent-端到端与专项场景test_agentpy)使用本页的青梅记录，分别验证自动保存和追加、单停。[重启测试](../../backend/agent-core/src/test/java/com/donts/backend/agent/infrastructure/engine/superagent/SuperAgentJobsTest.java)在读取中和回填前强制终止独立进程，核对原 Job 的恢复结果。
- 交互稿见 [DontsApp · 子 Agent 交互设计](https://stitch.google.com/projects/15938231251672752113)（[桌面运行态](https://stitch.google.com/projects/15938231251672752113?node-id=a3a123c863e34058a9a88b8ce665f3a9) · [失败诊断态](https://stitch.google.com/projects/15938231251672752113?node-id=a61df11e618044b1928f6b1f030f0d50) · [窄屏与迷你面板完成态](https://stitch.google.com/projects/15938231251672752113?node-id=ea749c68b6ab4d8190df125e62c28246)）。
