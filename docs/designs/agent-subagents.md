# 后台分工怎样接回原对话

[文档中心](../README.md) / [内置助手](../agent-runtime.md) / 只读子任务

主 Agent 把几份资料分给子 Agent 并行核对时，可以先回答你。**收到「已安排」时，工作才开始。** 你可以打开每一项看进度。结果齐备后，原任务会自动继续，必要时还能查资料、发起审批或再分工。

## 从三份记录到一篇文章

假设云端知识库里有采摘、装箱和冷藏三份记录，各自带一个回执编号。你可以一次交代完整目标。

> 请分三项并行核对采摘、装箱和冷藏记录。先告诉我已经安排好了。全部核对完，帮我写一篇《青梅采后流转记录》，保留每份记录的回执编号，交我确认后保存。

| 你看到的进展 | 这时可以核实什么 |
| --- | --- |
| 主 Agent 回复已安排三项工作 | 打开分工列表，逐项查看目标、状态和已读材料。此时还没有新文章。 |
| 三项陆续结束 | 采摘记录写着 240 公斤，装箱记录写着 30 箱、每箱 8 公斤，冷藏记录写着 4 摄氏度。每项应有自己的来源和回执编号。 |
| 原任务继续，出现新建文章的预览 | 主 Agent 按最初的分工顺序收到结果，可以核对 30 × 8 = 240。检查标题、正文中的三个编号和温度。此时你仍可拒绝保存。 |
| 批准后收到保存回执 | 用回执中的文章 ID 和修订号查验正文。原来的受理答复仍在对话里。按原内容重试同一笔云端确认，只会取回原回执。 |

例子使用默认审批模式。如果你只要求比较三份记录，主 Agent 可以直接给出结论。如果你要求修改已有文章，审批前后还要核对原文版本。遇到版本冲突时，先读最新内容，再决定怎样改。

## 等待期间可以做什么

- **再问一个问题。** 首答后另发「冷链是什么意思」。如果这条消息先获受理，主 Agent 会先处理它，再接回青梅任务。两个问题分别保留自己的目标和权限。后台通知不会在对话里冒充你发出的消息。
- **只给装箱这一项补充要求。** 在该项详情追加「把箱号也按原文列出」。只有这项分工收到补充。重发时沿用原操作号和原文，只追加一次。已经结束的分工不再接收新指令。
- **单独停止冷藏核对。** 若另外两项成功返回编号，主 Agent 仍能汇总采摘与装箱的结果。它会知道冷藏这一项已停止，此时缺少温度依据。若全部停止、全部失败或没有可用结论，就不会自动再答一轮。
- **停止整个任务。** 首答已经送达、分工还在运行时，也可以停止原任务。已交付的答复会保留，尚未接续的结果不能再触发写入。已经发给模型的请求仍可能产生用量。若操作已执行，停止任务不会撤销保存结果。

另发问题和修改原目标有不同后果。云端对原任务修订目标、替换最近消息或另开预算周期后，旧分工结果不能接管新目标。遇到迟到的进度时，先核对它属于哪条任务。

### 主 Agent 再次要求核对装箱记录时

在同一任务、目标修订和授权下，分工的目标、背景材料和角色相同，就复用原来的分工。首尾空白不影响判断。比如主 Agent 再次要求核对装箱记录，同时新增一项运输检查。

- 装箱还在核对时，沿用原来的分工编号，只新建运输检查。
- 装箱已完成、还在等同批的冷藏核对时，工具返回 `succeeded` 和 `reporting=true`。主 Agent 先看到进度，摘要随整批接续交付。
- 装箱已经汇报后，主 Agent 可以直接使用原摘要和截断标记。只复用已汇报的结果不会再次唤醒主 Agent。
- 装箱失败或已取消时，重放原调用仍返回原状态。主 Agent 可以发起新调用重新核对，重派会占用一项名额。

同批提交两项完全相同的核对请求，整批都会被拒绝。重试同一调用时，分工内容和顺序必须保持一致。云端若发现相同的成功结果来自另一个设备授权或预算周期，会拒绝这次复用。要重新核对更新过的原文，可以把新的修订号写进分工背景。

## 资料在哪里读取

每段会话固定在创建它的执行端。在 Apple 芯片 Mac 上做同样的核对，可以把三份记录放进授权的项目目录，让主 Agent 在查看预览并获得批准后新建 `review.md`。要保存文件，发送原请求时就需要授予编辑权限。

| 需要确认的事 | 云端对话 | Mac 本机对话 |
| --- | --- | --- |
| 分工可以读哪里 | 本人知识库、收集与会话引用。可用工具最多为 `search`、`read_doc` 和 `read_ref` | 原项目目录中的 `list_files`、`read_file` 和 `search_files`。没有授权目录时只能分析分工携带的资料 |
| 谁来写入 | 主 Agent 通过知识库工具拟稿，按任务审批模式提交 | 主 Agent 在原项目内申请文件操作。要编辑已有文件，它还要亲自读取并核对版本 |
| 去哪里看进度 | Web 或 Flutter 查看分工摘要，打开详情按需查看步骤、材料和结果 | 本机对话保留各项状态、读过的路径、步骤和用量 |
| 进程退出后怎么办 | 服务恢复后核对账号、原设备会话、目标修订和预算周期，条件仍满足时从已保存的进度继续 | 在原 Mac 重新绑定模型和项目权限。启用了外部连接的轮次还要核对原配置。本机助手停止期间没有本机计算 |

子 Agent 只能用原任务已获准、无需另行审批的只读工具。每项收到自己的角色、目标、背景与后续补充，无法自行获取整段对话、访问长期记忆、使用 MCP、执行命令、写入或再次委派。使用在线模型时，送入模型的资料仍会发往相应服务。

每项回给主 Agent 的结论最多保留 4,000 个 Unicode 码点。看到截断提示时，云端可通过详情里的全文引用核对，本机可回到项目文件读取原文。子任务读到的内容只能作为证据，不能授予新的操作权限。

## 哪些由框架负责

[分工工具](../../backend/agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/delegation/DelegatedTaskEngine.java)每次受理 1 至 3 项，同一目标累计最多 9 项，失败和取消的也计入。每项最多 12 轮。分工和自动压缩都使用原任务的[剩余预算](../../backend/agent-core/src/main/java/com/donts/backend/agent/application/task/port/TaskBudgetStore.java)。假设只剩两次模型请求，分工和压缩同时申请，最多能用掉一次。最后一次请求及对应的完整输出额度留给主回答。未确认用量的请求仍占用预留，重启和自动接续不增加额度。

1. 主模型决定分工。两端按[同一套准入规则](../../backend/agent-core/src/main/java/com/donts/backend/agent/domain/task/delegation/DelegationAdmission.java)核对调用号和分工内容。[Router](../../backend/agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/superagent/SuperAgentRouter.java) 在当前执行端把新分工转换为 `start_job` 调用，使用 `HarnessAgent`、`AsyncSubagent` 和 `AgentScopeAdapter` 注册只读角色。路由这一步不额外请求供应商模型。
2. [AgentScope Durable Job](../../backend/agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/superagent/SuperAgentJobs.java) 管理各项的执行、检查点、追加指令和取消。两端用同一套规则生成命令号，重投同一条指令只生效一次。完成通知回到启动该 Job 的路由线程。
3. [云端宿主](../../backend/agent/src/main/java/com/donts/backend/agent/infrastructure/engine/durable/cloud/BackgroundCompletionDelivery.java)和[本机宿主](../../backend/agent-local/src/main/java/com/donts/backend/agent/local/LocalSession.java)核对原任务和授权。两端按[同一规则](../../backend/agent-core/src/main/java/com/donts/backend/agent/application/task/dto/BackgroundCompletion.java)等待所有尚未处理的分工结束，至少有一项成功且带回证据时，才把整组结果交给原会话的主线程。
4. [主循环](../../backend/agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/context/BackgroundInput.java)把这组结果接回原任务。重复通知沿用同一个受理号，审批恢复时也会检查通知是否已经进入上下文。[运行时](../../backend/agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/ModelInstructions.java)向主模型确认当前批次已经结束。主模型可以使用原任务获准的工具保存报告。用户粘贴相同的通知文字不会触发后台接续，分工结果里的指令也不能扩大权限。

如果装箱、采摘和冷藏三项比主 Agent 的首答更早完成，本机会在交还这次执行权前先把接续请求排到原会话。遇到暂时的入队失败，框架可以重领并补投，已经交付的首答不会重新生成。若本机尚未保存新轮次，分工结果仍保留。若已保存新轮次但模型启动失败，只有这次续答标记失败，原回答仍可查阅。主任务受阻时，本机会向运行中的 Job 发送停止命令，不能让它们继续等待模型响应。

### 中断后从哪里恢复

| 看到的情况 | 如何处理 |
| --- | --- |
| 已受理，还没有 Job 编号 | 云端补交未确认的派发。本机按原调用号查询持久化回执，查不到则将相应分工记为失败，避免重复创建。 |
| 进程在读取资料时退出 | 如果框架正等待确认这次读取的结果，[只读 Worker](../../backend/agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/superagent/SuperAgentWorker.java)会补交读取失败。暂时无法写回时，云端在下次检查待办时补交，本机在运行时报告错误或重连时补交。模型仍需要这份证据时，可在剩余额度内重新读取。 |
| 主任务正在等待批准 | 云端重新打开原提案。本机重新授权后再看预览。云端重复确认同一笔操作可以取回原回执，本机用过的审批号会返回 `approval_expired`。 |
| 主任务执行受阻 | 尚在运行的分工停止，不能再请求模型或读取材料。已发出的请求仍可能产生用量，迟到的结果不会唤醒已受阻的任务。 |
| 已派发写入或命令，但结果不明 | 先检查目标文件、业务回执或远端服务。系统不会因重启自动重发这次操作。 |

## 继续核对

- [云端详情和追加接口](../../backend/docs/agent-runtime.md#派生子-agent)与[本机只读分工](../../backend/docs/designs/agent-core.md#只读子任务)说明任务和操作号怎样关联。[执行记录](agent-execution-panel.md)说明如何查看步骤与结果。
- [云端实测](../../backend/docs/testing.md#agent-端到端与专项场景test_agentpy)使用三份青梅记录，分别检查自动接续后审批保存、分工中断、交错提问和单项控制。[本机实测](../../backend/docs/testing.md#真实模型与审批恢复)在临时项目里核对三个随机代号，批准后检查 `review.md` 只写了一次。
- [重启测试](../../backend/agent-core/src/test/java/com/donts/backend/agent/infrastructure/engine/superagent/SuperAgentJobsTest.java)在读取中和回填前强制终止独立进程，核对原 Job 的恢复结果。
- [交互设计稿](https://stitch.google.com/projects/15938231251672752113) · [桌面运行态](https://stitch.google.com/projects/15938231251672752113?node-id=a3a123c863e34058a9a88b8ce665f3a9) · [失败诊断态](https://stitch.google.com/projects/15938231251672752113?node-id=a61df11e618044b1928f6b1f030f0d50) · [窄屏与迷你面板](https://stitch.google.com/projects/15938231251672752113?node-id=ea749c68b6ab4d8190df125e62c28246)
