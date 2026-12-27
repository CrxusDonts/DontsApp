# Agent 分层记忆

[首页](../../README.md) / [文档中心](../README.md) / Agent 设计

在项目 A 说「请记住，周报先写结论」，换个对话还能用吗？先看这两段对话在哪里运行，再看偏好是否已经保存。**云端按账号共享，本机按项目共享，两端各有独立开关。** 在同一对话里追问，模型也可能从近期消息中看到这句话。要验证长期记忆，可以查看生效条目，再开一段同范围的新对话。

| | 云端对话 | Mac 本机对话 |
| --- | --- | --- |
| 开关和管理 | 默认开启。在「设置 → Agent」查看、更正、撤销、清空或关闭 | 默认关闭。在「本机记忆」启用、查看各项目条目、更正、遗忘或清空 |
| 在聊天中保存 | 助手可根据用户要求整理出完整规则并直接保存。另有后台归并 | 助手提议保存、更正或遗忘时，用户先看预览，逐项批准 |
| 新对话能用什么 | 本账号生效的偏好，必要时还能检索其他云端对话的任务 | 同一服务地址、账号、项目路径和目录身份下的偏好。未选项目的对话单独共享 |
| 存放位置和容量 | PostgreSQL，每账号最多 500 条生效记忆和 500 条待印证观察 | 本机账号的 `agent.db`，所有项目和未选项目合计最多 256 条 |

在项目 A 批准后，项目 B 和未选项目的对话都拿不到这条偏好。原路径换了目录也不会继承。删除本机对话仍保留偏好，「清空」会删除该账号在这台设备上所有项目及未选项目的条目。开启后，相关偏好会随请求发给所选模型。关闭会保留条目，停止后续个性化读写和云端跨会话检索，已经发出的内容无法撤回。

本机主任务绑定时要已启用记忆，每次召回还会检查当前开关。执行到一半再打开开关，当前绑定不会多出记忆工具。想验证开启效果，另发一条新请求。

| 要找什么 | 从哪里取 |
| --- | --- |
| 本轮前后谈了什么 | 当前会话的问答、摘要和执行检查点。关闭长期记忆后仍能接着聊。近期窗口、后台接续和翻页见[上下文与历史](agent-context-compaction.md#上下文和翻页的关系) |
| 跨对话的稳定偏好 | 两端均可通过 `memory` 的 `list` 查询当前范围内生效的偏好。`scope` 描述适用场景，不能改变项目授权 |
| 另一段对话做过什么 | 云端 `memory(action="recall")` 搜索其他会话中已完成、受阻或取消的任务，返回来源和摘录 |
| 如何复用一套做法 | 云端可在 Web、macOS 和 Android 的作品卡上预览选定版本的 `SKILL.md` 并「保存为技能」。本机只提供随包技能。技能目录独立于记忆开关 |

## 模型提出偏好，宿主核对证据

模型判断用户表达的是长期习惯、一次性要求还是对已有规则的更正。宿主负责核对来源、作用范围、凭据风险、容量和修订。两端复用 [PreferenceChange](../../backend/agent-core/src/main/java/com/donts/backend/agent/domain/memory/service/PreferenceChange.java) 处理重复、修订和回执。正文上限 1,000 字符，密码、验证码、API Key、Bearer 令牌、私钥和签名链接等敏感内容会被拦截。

例如已保存「周报用 Markdown 列出风险」，另一个主题又提出「周报用  ｍａｒｋｄｏｗｎ 列出风险！」。在同一范围内，两端都会返回 `UNCHANGED`，保留原文和原修订。正文去重会去掉结尾句号等标点，再统一全半角、大小写和连续空白。范围不同的两条规则可以分别生效。更正时排除正在修改的条目。

[偏好字段校验](../../backend/agent-core/src/main/java/com/donts/backend/agent/domain/memory/service/PreferenceValidator.java)、[偏好召回](../../backend/agent-core/src/main/java/com/donts/backend/agent/domain/memory/service/PreferenceRecallProjector.java)和变更规则只处理授权范围内的领域对象。宿主提供生效条目与容量。两端由 [PreferenceKeys](../../backend/agent-core/src/main/java/com/donts/backend/agent/infrastructure/persistence/preference/PreferenceKeys.java) 把规范化主题和场景编码成同一个索引键，无场景时保留 `null`。

- **保存**。`save` 收到相同主题和场景的已有条目时返回 `UNCHANGED`。要把「先写结论」改为「先列风险」，先核对现有条目，带 `id`、`revision` 和新正文调用 `correct`。`forget` 同样要求条目标识和修订号。修订过期时先重新查询。
- **本机来源**。[DesktopMemory](../../backend/agent-desktop/src/main/java/com/donts/backend/desktop/DesktopMemory.java) 要求新正文、新主题和新场景分别是本轮用户原话中的连续短句。引用、代码、文件和工具输出不能充当证据。只说「记住刚才那段」时应请用户重述。更正时可省略不变的主题和场景。批准时重新核对账号修订，把变更与成功回执一同提交。详见[本机长期记忆](../../backend/docs/designs/agent-core.md#本机长期记忆)。
- **云端来源**。用户可以指代前文，助手可据此组织 `assertion`。定时任务和系统合成任务不能修改个人记忆。写入时锁定账号，检查开关、条目修订和消息时间，防止早于清空或更正的消息恢复旧内容。启用向量检索时，语义高度相近的新增请求还可能收到 `memory_semantic_duplicate`，应核对已有条目。

## 后台归并机制

只有云端运行后台归并。保存用户任务或引导消息时登记消息 ID，聊天可以继续。默认每 5 秒检查队列，等账号安静 30 秒再处理。持续输入时，最早消息至多等 4 个静默窗口。每条消息最多尝试 3 次。

1. 领取后检查来源和前台写入记录。来源任务已通过工具修改记忆时，跳过后台模型分析。
2. [归并器](../../backend/agent/src/main/java/com/donts/backend/agent/application/memory/cloud/PreferenceConsolidation.java) 从用户原话中剔除引用块、代码块、HTML 和含凭据的行。过长时截取首尾，合计最多 8,192 字符。助手回答另取最多 600 字符帮助理解指代，只有用户原话能充当证据。
3. [分析器](../../backend/agent/src/main/java/com/donts/backend/agent/infrastructure/engine/memory/cloud/AgentPreferenceAnalyzer.java) 使用来源任务绑定且仍匹配的模型配置。输入连同生效和待印证条目限制在 120,000 字符内。分析不带工具，最多 45 秒、2,048 个输出 token，接收最多两项符合约定的 JSON 建议。
4. 明确的规则可保存、纠正或遗忘。重复表述不新增。隐含习惯先记为 `pending`，经另一独立任务印证后才转为 `active`。待印证条目 90 天后失效。后台推理期间释放账号锁，提交前复查领取令牌、来源、前台修改、设置和记忆快照。建议中的目标和修订必须来自本次快照。

### 参考实现与取舍

[ChatGPT 的记忆设置](https://help.openai.com/en/articles/8590148-memory-in-chatgpt)提供了用户管理偏好的参考。[Letta 的后台记忆计算](https://www.letta.com/blog/sleep-time-compute/)和 [LangMem 延迟处理示例](https://langchain-ai.github.io/langmem/guides/delayed_processing/)用于比较归并时机。DontsApp 在云端延迟分析，提交时仍以账号状态和消息时间为准。本机只采纳用户逐项确认的变更。

## 冷层混合检索与异步向量化

以下检索和向量索引只在云端运行。

**什么时候会把内容发给向量服务？**

- 前台检索先核对当前任务、账号开关和查询内容。新增偏好在语义去重前也要检查原消息是否仍有写入资格。无法通过敏感内容检查的文本不发给向量服务。等待网络期间不占用业务事务，取回结果时再核对当前授权。
- [后台索引](../../backend/agent/src/main/java/com/donts/backend/agent/infrastructure/execution/embedding/MemoryEmbeddingIndexer.java) 要求个人记忆和语义检索同时开启。选取候选、提交请求和保存向量时核对两个设置的修订。若等待时关闭记忆又重新开启，本次响应也不能按新授权入库。已发出的请求无法撤回。
- 同一页全是敏感内容时，继续检查下一页。索引总数可能包含被跳过的记录，排查完成度时应同时查看错误和退避状态。知识库搜索与工具发现使用各自的授权。

| 调用 | 范围与排序 |
| --- | --- |
| `memory(action="list", query=...)` | 在生效偏好中按关键词查找。启用向量后融合子串与语义候选，不按年代降权，同分时先看近期更新 |
| `memory(action="recall", query=...)` | 可合并 `query` 和 `queries[]`，去重后最多 4 组近义查询。可用 `recentDays` 限制最近 1 至 365 天。只传天数时直接按更新时间浏览。每次最多 8 个任务，每项附来源会话、任务标识、摘录和至多 4 项交付 |

[经历检索](../../backend/agent/src/main/java/com/donts/backend/agent/application/memory/cloud/EpisodeMemorySearch.java)按结构取最多 40 个词项。单字符拉丁字母或数字不参与匹配。两字符词如 `Go`、`UI` 按词边界查找，更长的词和连续汉字可做子串匹配。关键词与向量各取前 30 个候选，向量查询合并时取每个任务的最佳排名，跳过余弦距离大于 0.78 的结果。倒数排名融合中，缺席一路就将该项计为零。只有任务经历再乘以 30 天的时间权重。

$$
\mathrm{rrf}=\frac{1}{60+r_{\mathrm{sparse}}}+\frac{1}{60+r_{\mathrm{dense}}}
$$

$$
\mathrm{score}_{\mathrm{episode}}=\mathrm{rrf}\,(0.75+0.25e^{-\max(0,\mathrm{ageDays})/30})
$$

- **配置和隔离**。账号的 `embedding` 设置引用已有模型服务配置。偏好向量和经历向量分别保存在 `agent_memory_embeddings` 与 `agent_episode_embeddings`。查询同时核对账号、模型指纹和维度。768、1024、1536、3072 维使用 `halfvec` 部分 HNSW 索引并开启迭代扫描，其他维度按范围过滤后做精确余弦检索。
- **后台索引**。`MemoryEmbeddingWorker` 默认空闲时每 5 秒检查一次，覆盖生效偏好与最近最多 2,000 个已结束任务。每类一批最多 16 条，建索引请求限时 20 秒。每分钟清理失效向量。失败后按 30 秒、2 分钟、10 分钟退避。
- **检索降级**。查询向量缓存最多 512 项，有效期 10 分钟。未启用向量、服务不可用或查询超过 5 秒时仍可按文字检索。此时换个更接近原话的关键词通常更有用。

## AgentScope 的职责

两端使用 AgentScope Java `2.1.0-beta2`，关闭框架默认记忆工具、钩子和自动技能加载。主模型通过[请求级偏好注入](../../backend/agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/memory/PersonalMemoryContext.java)读取当前范围的生效条目，取得并发许可后再查，尚未输出时的重试也会重查。按更新时间优先，默认最多 100 条、正文投影预算 12,000 字符。超出的部分可用 `list` 查询。这段临时注入不写入检查点，也不单独注入后台分工或摘要请求。

[`memory` 协议](../../backend/agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/memory/MemoryToolProtocol.java)定义动作、输入和回执。技能由 `load_skill` 按需读取本轮冻结的版本，执行步骤仍受[工具与审批范围](agent-tool-contract-audit.md#内置-agent-工具逐项决定)约束。

## 验证

在仓库根目录运行 `python3 backend/scripts/test_agent.py --scenario memory --skip-browser`，检查跨会话保存、更正、遗忘和关闭。用 `python3 backend/scripts/test_agent.py --scenario memory-consolidation --skip-browser` 核对后台归并和前台已写入时的跳过行为。隔离数据库测试包括 `AgentHybridMemoryAcceptanceIT`、`AgentEpisodeMemoryAcceptanceIT`、`AgentPersistenceAcceptanceIT` 和 `AgentMemoryReviewQueueAcceptanceIT`。

本机用[随包 JVM 场景](../../backend/docs/testing.md#本机-agent-与随包-jvm)的 `--capability memory` 核对同项目召回、换项目隔离、更正和遗忘。这项检查会调用真实模型。客户端与发布检查见[测试说明](../testing-and-environments.md)。
