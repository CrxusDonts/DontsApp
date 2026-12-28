# 上下文什么时候会压缩

[文档](../README.md) / [个人 Agent](../internal-agent.md) / 上下文

在第 35 轮问「最开始约定的项目代号是什么」，助手却答不上来。向上翻页还能读到第一轮。**页面保留原始消息，模型每次只读有限的历史。** 如果接下来还会用到早期约定，可以等当前任务和后台分工结束，点「压缩上下文」或输入 `/compact 逐字保留最初的项目代号和来源`。生成摘要会调用模型，重要信息仍需核对原文。

| | 任务内自动压缩 | 手动压缩会话 |
| --- | --- | --- |
| 触发 | 模型请求前估算超出阈值，或上游在可见输出前拒绝超长请求 | 会话空闲、有新历史，用户提交 `/compact` |
| 改动范围 | 当前任务的 AgentScope 上下文与断点 | 此后取历史时使用的会话摘要和锚点 |
| 在哪里看 | 云端和 Mac 本机都保留 `context_compaction` 执行步骤。本机只记录步骤标识、名称和状态 | 云端对话显示 `system/compaction_summary` 分隔条。Mac 本机提示已压缩的轮数和摘要字数，更新用量表盘 |
| 原始会话 | 保留 | 保留，可向上翻阅 |

## 上下文和翻页的关系

继续看这 35 轮对话。假设每轮都很短，之前没有手动压缩，也没有分支继承。

| 读者或操作 | 能看见哪几轮 |
| --- | --- |
| 打开本机对话 | `get` 先显示第 6 至 35 轮。向上滚动时，`history` 按 `beforeOperationId` 取回第 1 至 5 轮，保留阅读位置。云端沿用会话快照与事件流 |
| 再问一个新问题 | 两端最多读到第 24 至 35 轮完整问答，另补第 14 至 23 轮的简要记录。翻到第一页也不会把第 1 轮送进这次请求 |
| 手动压缩 | 可以从存储中读取全部 35 轮，包含页面还没加载的内容。下次提问时读已保存的摘要和此后的新增轮次 |

两端共用 [HistoryWindow](../../backend/agent-core/src/main/java/com/donts/backend/agent/domain/task/model/HistoryWindow.java)。从上次压缩覆盖的位置往后取最近的连续问答，最多 12 轮，合计 24,000 个 UTF-16 单位。一轮放不下就停止向前补原文。此前最多 10 轮有任务引用的记录只补目标摘录、状态、原因和可用的交付名称。`historyOmitted` 统计没进入完整原文窗口的轮次，其中部分可能有简要记录。

### 后台接续遇到新的提问

第 33 轮请助手核对项目资料，助手先告知已分工。第 34 轮你另问一个独立问题。等分工结束，第 35 轮助手回到原任务继续写报告。

- 续写报告时沿用第 33 轮的目标、历史范围和执行进度，新增的是分工结果。云端复用该目标版本冻结的上下文，本机按[原任务首次受理的序号](../../backend/agent-local/src/main/java/com/donts/backend/agent/local/SqliteHistory.java)读取。第 34 轮的问题不会变成报告要求。
- 以后再提问，两端都会按实际发言顺序保留这三轮。第 35 轮只有助手续答，与第 33 轮共用 `taskId`。云端用 `background_reply` 保存首答，本机用新的 `operationId` 标识续答。合并历史时若只按任务号去重，就会少一段回答。详见[云端接续](../agent-protocol.md#后台分工怎样唤醒原任务)和[本机翻页](../agent-protocol.md#翻页待发与后台进度)。

## 读懂窗口表盘

[ModelContextWindowPolicy](../../backend/agent-core/src/main/java/com/donts/backend/agent/application/model/ModelContextWindowPolicy.java) 优先取云端模型档案显式设置的 `contextWindowTokens`。发送前预检还会参考 SDK 提供的正数窗口。其余情况依次查[内嵌目录](../../backend/agent-core/src/main/resources/agent-models/context-windows.json)、模型族，再回退到 500,000 tokens。云端模型服务有更低限制时，在档案中显式填写。

`meterMaxTokens` 是生效的硬窗口。主动压缩用的是扣除预留输出和工具定义后的有效窗口。工具定义只扣一次，比较阈值时只计算消息。

```text
有效输入窗口 = 硬窗口 − 预留输出 − 工具定义估算
主动压缩阈值 = floor(有效输入窗口 × 80%)
尾部保留预算 = min(24,000, floor(有效输入窗口 × 20%))
```

例如硬窗口 128,000，预留输出 16,000，工具定义约 2,000，主动阈值就是 88,000。会话表盘计算触发线时没有本次调用的工具定义，按 0 估算。执行时再计入实际工具，触发点可能比表盘提示得早。

[ConversationContextBudget](../../backend/agent-core/src/main/java/com/donts/backend/agent/application/conversation/ConversationContextBudget.java) 统一计算窗口预算、历史用量和可压缩轮数。本机通过 `get`、`done` 和 `compact` 返回 `contextUsage`，显示估算值。云端由 [ConversationContextUsageCalculator](../../backend/agent/src/main/java/com/donts/backend/agent/application/conversation/cloud/ConversationContextUsageCalculator.java) 组织快照和事件中的用量。最近一次主模型调用有完整输入用量时，可按实际输入校准。估算的当前占用、历次调用累计消耗和提示词缓存命中率是三个指标。

## 自动压缩如何保留最近的操作

两端通过 [LeaseStream](../../backend/agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/LeaseStream.java) 装配同一套压缩逻辑。AgentScope 默认的压缩和工具结果淘汰已关闭，避免重复裁剪。

1. **先限制工具返回量。** [BoundedToolOutput](../../backend/agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/context/BoundedToolOutput.java) 按 UTF-8 字节数切片。常规读取默认 16 KiB，云端 `read_ref` 与 `web_fetch` 的材料片段上限为 32 KiB。`execute` 的长输出保留开头 4 KiB 和结尾 12 KiB。需要更多内容时按具体工具提供的偏移或材料引用续读。
2. **决定在哪一轮切开。** [ContextCompactionMiddleware](../../backend/agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/context/ContextCompactionMiddleware.java) 在 `onReasoning` 检查输入。[切分器](../../backend/agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/context/ContextCompactionPlanner.java) 单独保留系统消息，把助手发起的工具调用和紧随的全部结果放在一起。主动压缩至少保留最近两组，旧内容至少两组才尝试摘要。
3. **生成交接摘要。** 用当前模型、共享并发门禁和父任务预算总结早期内容，保留目标、已核实结论、材料标识、文件路径、操作回执和待办。自动摘要单次限时 90 秒，输出上限 8,192 tokens。成功后将摘要和最近的完整轮次写回任务上下文。
4. **处理云端图片。** 常规路径尽量沿用已有前缀。内联图片超过 16 张时会成批缩回最近 4 张，摘要切分时也限制尾部图片。旧图在模型输入中变成占位文本，原附件仍保留。本机对话未开放视觉输入。
5. **处理预检和上游拒绝。** 首次执行和断点恢复都将当前模型的完整窗口通过 [SelectedTaskModel](../../backend/agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/model/SelectedTaskModel.java) 传给 AgentScope。Harness 按本次输出上限和安全余量预检。预检或模型报告超窗时，如果本次推理尚未产生可见输出或开始工具调用，允许一次应急压缩重试，至少保留最后一组。已开始展示的正文、思考摘要和工具调用不会重播。无法再压缩或重试仍超窗时，按 `scope_required` 提示调整范围。

例如连续读取 20 篇文章后，下一次请求有 66,000 个输入 token。百万窗口模型有足够余量时可以直接回答，跨过 64,000 不会单独触发失败。若同一模型的账号配置把窗口限制在 22,000，运行时会提前尝试摘要。若仅最后一组工具结果就已超窗，继续提交相同材料仍可能失败，这时应缩小每次读取范围或调整模型。

## 手动压缩为何需要空闲会话

首答已经显示时，后台分工可能还在运行。等分工和待审批操作结束，再压缩这段对话。两端共用[摘要输入规则](../../backend/agent-core/src/main/java/com/donts/backend/agent/application/conversation/CompactionTranscriptFormatter.java)。可选要求最多 500 个 Unicode 码点。先保留前一份摘要，再从最新一轮向前选取新增问答，按时间正序发送。单条提问或回答超过 12,000 字符会截断。输入总预算为 200,000 字符，装不下的早期轮次会在摘要开头标注省略数量。保存的摘要最多 8,000 字符。压缩轮数表示覆盖到的范围，无法保证每条原文都被模型读到或记住。

Mac 本机通过私有管道提交 `compact`。客户端传入当前模型、项目身份、操作号和可选要求，独立线程调用摘要模型，用户仍可翻页。保存前复核会话修订和上次压缩位置。摘要单独存入 `agent.db`，不会插入聊天记录。原样重试同一操作可取回原结果。没有新增轮次时返回 `history_too_short`，用原操作号更换模型或改写要求会遇到 `operation_conflict`。失败后仍可阅读原消息。详见[本机执行端](../../backend/docs/designs/agent-core.md#页面和模型分别读取哪些历史)。

云端客户端提交 `POST /api/v1/agent/conversations/{id}/compactions`，附带 `operationId` 和可选的 `instruction`。[ConversationCompactionService](../../backend/agent/src/main/java/com/donts/backend/agent/application/conversation/cloud/ConversationCompactionService.java) 分三步工作。

1. 在短事务内锁定会话，检查账号、设备会话和重复请求。仍有活动任务会返回 `409`，没有可压缩的新历史会返回 `400`。
2. 释放锁，用会话绑定模型总结上次锚点之后的已结束任务和分支历史。相同操作 ID 的在途请求合并处理。
3. 提交前复查会话状态与取消标记。若期间有人发起新任务，旧摘要不能直接覆盖新进度。成功后同时保存 `agent_conversation_compactions` 与系统消息，并通过会话事件更新表盘。

下次执行时，[ConversationHistory](../../backend/agent/src/main/java/com/donts/backend/agent/application/conversation/cloud/ConversationHistory.java) 从最近的锚点读取摘要，再拼接此后的轮次。工作集里的引用仍可用。如需逐字引用旧文，可让 Agent 再读一次原材料。
