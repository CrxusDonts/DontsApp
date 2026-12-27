# 在 DontsApp 中使用通用 Agent

[项目首页](../README.md) / [文档](README.md) / 个人 Agent

先问一句“材料放在哪儿”。如果是已保存的文章、收集卡片或附件，用云端对话。如果是 Mac 项目里的源文件和脚本，用本机对话。两端都能查资料、比较几份材料、在后台分工，写入时各自检查目标和授权。

| 想做什么 | 从哪里开始 | 完成后去哪里看 |
| --- | --- | --- |
| 把《Pi Agent 的工具调用循环》里的判断改准确 | 云端对话，用 `@` 选文章 | 提案回执、文章修订和版本差异 |
| 把项目 `note.md` 里的评审日期改为周三 | Apple 芯片 Mac 的[本机对话](agent-local.md)，先选项目 | 「本机执行记录」和项目里的文件 |
| 核对三份材料，先问点别的，再让助手写结论 | 在材料所在的一端[安排后台分工](#为什么能接着上次的工作) | 原任务的续答和相应的写入回执 |

**一段对话固定在一端。** Mac 侧栏把两端的对话排在一起，位置标记告诉你打开后能用哪些工具。在云端输入 Mac 路径，服务器也读不到那个目录。两端共用账号模型。[查看数据范围](#数据会发到哪里)

## 第一次使用

以云端改文章为例。普通写作无需先启用模型。

1. **配置模型。** 在「设置 → 模型服务」添加 OpenAI Responses 或 Google Gemini 服务商，建立对话模型档案并设为默认。向量模型、联网搜索和代码沙箱可以稍后配置。自托管时由部署者先准备[凭据加密主密钥](../backend/docs/development.md#个人-agent-本地联调)。
2. **先核对事实。** 打开[示例笔记](examples/pi-agent-loop.md)，在右侧 Agent 输入框点「＋」，选择「本次只读」。用 `@` 选已保存的文章，附上源码片段，问“收到 `turn_end` 就能把任务标成完成吗？列出判断依据。”也可以选中文字，点「问 Agent」。
3. **再要求保存。** 下一条消息使用默认审批，发送“只改「待验证的假设」里那句话，保留代码和时序图”。看到预览后，先核对目标、版本和改动。确认后打开文章历史，找刚生成的版本。
4. **改了主意。** 如果还没批准，选「本次只读」，补充“只给建议”，点「补充并改为只读」。原任务显示「任务只读」后，待审改稿失效。之前已保存的修订仍会保留。

要在 Mac 上改项目文件，在新对话输入框选「本机」，沿用刚才配置的模型，首次发送前选择项目。应用自带 Java。按[第一次改文件](agent-local.md#第一次改文件)从只读检查开始。

## 一次改稿经过哪些代码

假设你正编辑[《Pi Agent 的工具调用循环》](examples/pi-agent-loop.md)，文章已经保存到第 7 版。你在 [Pi 的 runLoop](https://github.com/earendil-works/pi/blob/main/packages/agent/src/agent-loop.ts) 中发现，工具结果写回上下文、一轮结束后，仍有可能继续请求模型。现在请 DontsApp 修正笔记中的判断。下图展示这次改稿的一种可能顺序。

![一次编辑的请求、提案、确认和保存回执](assets/agent-sequence.svg)

### 一条消息可以触发多次模型调用

[Web 发送逻辑](../apps/web/src/features/personal-agent/runtime/use-agent-task-actions.ts)和 [Flutter 发送逻辑](../apps/flutter_client/lib/features/agent/agent_task_requests.dart)给请求附上 `operationId`。[ConversationMessageService](../backend/agent/src/main/java/com/donts/backend/agent/application/conversation/cloud/ConversationMessageService.java) 检查重复提交，在一个事务里记录用户消息并创建任务。此时客户端收到的成功响应只说明请求已经受理。

云端把待执行的工作交给 AgentScope Durable。框架取得执行租约后，[CloudTaskAdapter](../backend/agent/src/main/java/com/donts/backend/agent/infrastructure/engine/durable/cloud/CloudTaskAdapter.java) 把它绑定到账号和任务。[AgentWorker](../backend/agent/src/main/java/com/donts/backend/agent/infrastructure/execution/task/AgentWorker.java) 接入任务流，[TaskRunner](../backend/agent/src/main/java/com/donts/backend/agent/application/execution/cloud/TaskRunner.java) 根据任务种类选择执行器。整理收集卡片和替换文章图表有专门的工作流。

通用对话由云端 [AgentScopeEngine](../backend/agent/src/main/java/com/donts/backend/agent/infrastructure/engine/cloud/AgentScopeEngine.java) 或本机 [LocalEngine](../backend/agent-local/src/main/java/com/donts/backend/agent/local/LocalEngine.java) 提供本轮可访问的工具、存储和权限。两端都从 [AgentRuntime](../backend/agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/AgentRuntime.java) 进入同一个模型循环。

[HarnessFactory](../backend/agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/HarnessFactory.java) 把[通用原则](../backend/agent-core/src/main/resources/agent-prompts/core.md)、当前宿主的规则和工具指引交给 AgentScope 的 `HarnessAgent`。云端使用[文章与引用规则](../backend/agent-core/src/main/resources/agent-prompts/interaction.md)，Mac 使用[本机项目规则](../backend/agent-core/src/main/resources/agent-prompts/capabilities/local.md)。模型可以先请求工具，再用返回内容决定下一步。读第 7 版、提交改稿、根据回执回答，可能各用一次模型请求。[LeaseStream](../backend/agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/LeaseStream.java) 在消费事件时检查当前执行权。

### 模型怎样准确找到一段文字

如果只给出标题，模型可以先用 `search` 找出候选文章。拿到文档 ID 后，`read_doc` 能读 Markdown、大纲或单个块。大纲给出修订号、块 ID 和摘录，长段落可再按块读取。模型只会看到请求中装入的内容和工具返回的数据。

例如修正「待验证的假设」中的一句话，模型可以给 `edit_doc` 传入下面的参数。两个 ID 是示意值。

```json
{
  "documentId": "11111111-1111-4111-8111-111111111111",
  "baseRevision": 7,
  "operations": [
    {
      "type": "replace_text",
      "blockId": "22222222-2222-4222-8222-222222222222",
      "oldText": "收到 turn_end，就可以把任务标记为完成。",
      "newText": "turn_end 表示本轮结束。收到 agent_end 后，再判断任务成败。"
    }
  ]
}
```

[DocumentAuthoringTools](../backend/agent/src/main/java/com/donts/backend/agent/infrastructure/engine/contentedit/DocumentAuthoringTools.java) 定义参数和可用操作。[DocumentAuthoringService](../backend/agent/src/main/java/com/donts/backend/agent/application/content/DocumentAuthoringService.java) 读取当前账号的文章，检查第 7 版是否还有效，把操作编译成编辑计划，调用知识库的预览接口。找不到目标或匹配不唯一时，工具会把问题返回给模型。

上例里的 `newText` 必须出现。传入空字符串表示明确删除匹配的文字，漏传或拼错字段会报错，文章保持原样。只改标题时传入新 `title` 和 `operations: []`，正文沿用原来的块。

### 为什么点完确认还能接着聊

默认模式下，后端固定候选内容并暂停工具调用。等待期间不用一直占着模型连接。

- **确认**时，[ProposalDecisions](../backend/agent/src/main/java/com/donts/backend/agent/application/approval/ProposalDecisions.java) 校验提案摘要、任务、会话与文章版本。仍是第 7 版时，知识库提交修改，后端在同一事务保存回执。普通任务重新入队，[ApprovalResumption](../backend/agent/src/main/java/com/donts/backend/agent/infrastructure/engine/approval/ApprovalResumption.java) 将回执配回原来的工具调用，模型据此继续回答。
- **拒绝**这份文章提案时，本次修改不会写入。原任务受阻，其他待审批提案也会失效。此前已经提交的操作会保留。
- **另一台设备先保存**时，旧提案与新修订冲突。先查看最新正文，再要求 Agent 基于新版重做。

最终，[TaskDelivery](../backend/agent/src/main/java/com/donts/backend/agent/application/execution/cloud/TaskDelivery.java) 根据已读材料、提案和已交付文件等记录核验结果。判断文章是否保存，应看操作回执与文章历史。模型回答的事实和措辞仍需要你审阅。

### 什么算完成

| 你发的消息 | 你应该看到什么 |
| --- | --- |
| 给我 README.md 的修改建议，不要生成文件 | 直接拿到建议。提到文件名不会凭空多出一个下载任务。 |
| 给我 Node.js 和 Spring Boot 的对比 | 直接拿到对比。这里的 `.js` 是技术名称的一部分。 |
| 把《PiAgent 调研》的标题改成《PiAgent 运行机制》并保存 | 在需要确认时先看提案。保存后核对操作回执和新版本，正文保持原样。 |
| 导出为 report.pdf | 在产物栏找到正式发布的文件。沙箱里的临时文件还不能下载。 |
| 把 Pi Agent 的工具循环写回笔记，再交付一份调研报告 | 查看笔记的新版本和报告的下载入口。若只更新了笔记，已保存的结果仍可查，报告还欠交。 |

普通对话中，模型负责理解整条消息。仅凭一句“已保存”无法确认写入。可以用 `@` 指定文章，避免同名混淆。需要服务端逐项验收时，调用方可以在创建任务时传入交付清单。[前后端协议](agent-protocol.md#同一份调研两种不同的要求)展示了指定目标与切换只读的请求。

## 哪些事需要我决定

云端只读任务即使在 Bypass 会话里也不能写入。它能按权限查询资料，会保存会话和执行进度。新建只读任务不会让正在执行的另一个任务停下来。下表适用于允许写入的任务。

| 情形 | 默认审批 | Bypass 免审批 |
| --- | --- | --- |
| 读取有权访问的文章、搜索、生成回答 | 直接执行 | 直接执行 |
| 新建或修改文章、整理收集卡片、已授权的 MCP 写操作 | 展示提案，等你决定 | 可自动批准，保留提案与回执 |
| 发布博客、创建对外分享链接 | 必须确认 | 必须确认 |
| 助手提问、首次接入或扩大 MCP 授权 | 等你回复或授权 | 等你回复或授权 |
| 文档修订冲突、外部写入结果未知 | 停下核对 | 停下核对 |

申请 MCP 资源权限时，批准或拒绝都要回到发起任务的有效登录会话。

审批模式随任务提交时的设置固定。中途切换会影响之后提交的任务。Bypass 自动修改已有文章时，可在对话里的检查点查看差异、恢复改前版本。恢复同样会检查当前修订。

审批控制的是这些工具的写入。记忆归并、创建定时计划等有独立规则。要查看或撤销一条偏好，进入「设置 → Agent」。要暂停计划，进入 Agent 的「定时任务」。

本机对话没有云端的 Bypass。文件编辑按预览逐次确认，Shell 按整条命令确认，MCP 分开确认读取目录和发送查询。重启后重新授权目录不能代替批准操作。[核对本机权限](agent-local.md#允许一次的范围)

## 为什么能接着上次的工作

**同一对话里可以同时跟进几件事。** 子任务自身只能读材料。云端打开「本次只读」后，主任务不能再委派。Mac 项目的「只读」仍允许分工。假设你让三个子任务分别读工具调用、停止事件和断线恢复的材料。主 Agent 给出初次答复、分工仍在工作时，你另问“这份笔记现在叫什么？”这条问题会得到自己的回答。想让其中一项再核对行号，点该分工的「追加指令」。直接发一条新消息会形成另一个请求。

同批工作结束且有可用结果后，主 Agent 自动回到原任务。它会带着原来的写稿要求、权限、剩余预算和分工结果继续工作，必要时还会读资料、再派任务或提议写入。已有答复保留。停止整组后，迟到的结果不会替你重启写作。[跟进后台分工](agent-frontend.md#跟进后台分工)

- **消息很多。** 工具输出有长度限制，长对话可以压缩。空闲时发送 `/compact 保留关于取消的反例`，原始记录仍可翻阅。[上下文压缩](designs/agent-context-compaction.md)
- **下次还要用。** 云端可以按权限找回过去的任务，储存偏好，或用 `SKILL.md` 复用写作方法。本机记忆默认关闭，打开后按项目分别保存。[记忆与技能](designs/agent-layered-memory.md)
- **中途离开。** 云端在服务器继续运行，另一台已登录设备能查看进度。本机回到原 Mac，按提示重新授权并核实回执。[掉线或重启](agent-local.md#掉线或重启后怎么继续)

## 数据会发到哪里

云端的文章、任务和会话由你的后端保存。本机对话、项目授权和本机记忆留在原 Mac。**两端都经 DontsApp 服务端调用模型并产生用量。** 发给模型的上下文可以包含消息、文件片段、命令输出和查询结果。服务端汇总账号用量，手机上不会因此多出一段本机对话。[查看本机数据范围](agent-local.md#哪些内容会离开这台-mac)

云端可能另外启用以下服务。

| 能力 | 哪些数据可能离开部署环境 |
| --- | --- |
| 对话模型与向量模型 | 发给模型的指令、历史、偏好、工具结果和相关正文或图片。后台标题生成、记忆归并、收集摘要与博客资料建议也可能调用模型。启用语义检索后还会对相关记忆与历史任务生成向量。 |
| 出站代理 | 启用代理的请求会经过部署者配置的中继服务，可能包含服务商密钥与请求正文。请确认代理的管理者与数据处理方式。 |
| 联网与 MCP | Tavily 收到搜索词或待提取的网址。连接的 MCP 服务收到调用参数，授权范围在「设置 → 连接与授权」管理。 |
| E2B | 运行脚本所需的文件、材料、技能文件和命令会进入远端沙箱。沙箱内的公网访问是独立选项。 |
| 运行追踪 | 部署方启用 Langfuse 后，追踪可包含任务输入、工具信息与输出。详见[后端配置](../backend/docs/agent-runtime.md)。 |

继续阅读 [客户端交互](agent-frontend.md) · [图解前后端协议](agent-protocol.md) · [HTTP 与 SSE 速查](agent-runtime.md) · [后端执行机制](../backend/docs/agent-runtime.md) · [外部 Agent 使用 CLI](cli.md)
