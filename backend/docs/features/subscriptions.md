# 订阅抓取与阅读状态

[用户操作](../../../docs/subscriptions.md) · [HTTP 契约](../contracts.md#订阅) · [卡片写入](captures.md) · [订阅建表](../../backend-app/src/main/resources/db/migration/V9__capture_subscriptions.sql) · [同批顺序](../../backend-app/src/main/resources/db/migration/V10__subscription_feed_order.sql) · [条件抓取与索引](../../backend-app/src/main/resources/db/migration/V11__subscription_conditional_fetch_and_index.sql) · [自定义标题](../../backend-app/src/main/resources/db/migration/V12__subscription_source_customization.sql)

`capture` 模块独立维护 `capture_subscription_` 前缀的来源、单层分组、条目、已读批次和批次成员五张表。只在用户主动收集时创建独立卡片。更新来源、阅读和标星不进入全局检索、收集统计或模型处理。

## 从预览到更新

[订阅接口](../../capture/src/main/java/com/donts/backend/capture/interfaces/http/subscription/SubscriptionController.java)从当前会话取账号。发现只读（用户输入缺少协议时自动补全 `https://`，HTML 未显式声明 `alternate` 链接时在同预算内探测常见标准 Feed 路径），确认时重新读取并校验新来源。按账号和最终规范地址的 SHA-256 去重，保留路径和查询参数，去除片段和默认端口。已订阅时返回现有来源。支持自定义来源显示名称（后台刷新更新源原标题时不覆盖用户自定义名称）与彻底删除来源及其未收集条目（已关联的独立收集卡片完整保留），并通过 [OPML 服务](../../capture/src/main/java/com/donts/backend/capture/application/subscription/SubscriptionOpmlService.java)提供安全 XML 导入/导出。有效空源可入库，无效响应不替换上次成功记录。

[读取器](../../capture/src/main/java/com/donts/backend/capture/infrastructure/web/SubscriptionWebReader.java)复用网页传输。直连与代理均每跳校验公网地址，最多跟随 5 次跳转。发现页最多检查 5 个不同的声明地址，共用 15 秒网络预算。单次响应与 `gzip` / `x-gzip` / `deflate` 解压后各限 2 MiB。[解析器](../../capture/src/main/java/com/donts/backend/capture/infrastructure/web/SubscriptionXml.java)兼容 RSS 0.91/0.92/1.0/2.0、Atom 0.3/1.0 与 [JSON Feed](../../capture/src/main/java/com/donts/backend/capture/infrastructure/web/SubscriptionJsonFeed.java)（`application/feed+json`），禁止 DTD、外部实体和外部资源，XML 深度最多 64 层；单源超过 500 个条目时按发布时间截断保留最新 500 篇。正文只保留可读结构和公开 HTTP(S) 链接，移除脚本、嵌入和远程图片（`<figure>` 内图片同样保留 `alt` 文本）。仅收到提取请求时访问原文，失败保留原内容。

账号启用出站代理后，订阅请求要求 HTTPS。先更新[出站代理](../../../ops/cf-proxy/src/index.ts)的 `/fetch`。当服务端请求 `X-Donts-Require-Final-URL: 1` 时，代理只根据自己校验过的最后一跳返回 `X-Donts-Final-URL`，供服务端解析相对链接，并透传 `If-None-Match` / `If-Modified-Since` 与 `ETag` / `Last-Modified` / `304`。旧代理缺少这个头时返回 `subscription_proxy_unsupported`，不会回退直连。代理凭据只在代理这一跳使用。

[更新工作线程](../../capture/src/main/java/com/donts/backend/capture/infrastructure/worker/subscription/SubscriptionRefreshRunner.java)沿用 `backend.capture.workers.enabled`。手动刷新写入持久任务并在提交后唤醒。正常更新间隔 30 分钟加 0 至 299 秒错峰，连续失败的基础间隔依次为 1、2、4、8 小时，成功后或管理页重新启用来源时清空失败状态并恢复。后台抓取携带源记录的 `ETag` / `Last-Modified` 条件请求头：命中 `304 Not Modified` 时刷新成功时间与调度并跳过解析合并；收到 `200` 时落库新校验头。后台从数据库领取 2 分钟租约，在事务外抓取，提交时再次校验令牌、有效期和来源启用状态，过期已读批次清理每 10 分钟最多执行一次。退订清空令牌，旧任务不能重新启用来源。进程退出后，过期任务可重新领取。联合备份前须按[停写步骤](../operations.md#停写式联合备份与空目标恢复)停止整个应用。

## 顺序与翻页

首次入库固定排序时间，有发布日期时用发布日期（超过当前时间 5 分钟的异常未来日期钳制为本批发现时间），缺失时用本批发现时间。时间相同时先按本批来源顺序排列，最后按条目 ID 确保排序唯一。首次保留十篇未读、各视图和翻页游标共用这三个字段。来源改稿或重新排列都不会改变旧条目的排序键。V10 之前导入的同时间条目没有原始位次，迁移保留它们原来的相对顺序和已读状态。

例如，来源按顺序给出 30 篇没有日期的文章。首次导入将前十篇保留为未读。桌面打开其中第九篇后，未读列表可能因移除已读项目而向后补位。继续阅读使用本次阅读队列自己的游标。跨过第九篇时，读者仍能看到第十篇。已载入的列表可独立刷新，不能用它的新游标推进正在阅读的队列。

## 一条文章的三个版本

以「工程手记」的《一次请求为什么执行了两遍？》为例。

1. **内容版本**。同源先用 GUID 或 Atom ID，再用原文链接，最后用标题、作者、发布时间的摘要匹配。[合并条目](../../capture/src/main/java/com/donts/backend/capture/infrastructure/persistence/subscription/SubscriptionEntryMapper.java)保留首次排序时间及用户状态。内容改变才换版本，原文链接变化会清除旧提取结果。只返回列表投影，正文在详情读取。
2. **阅读状态修订**。设置已读或星标时分别写目标值。确认批量已读前冻结账号、范围和未读条目修订。预览后又手动改过的文章和新到文章都不会被覆盖。撤销比对本次写入后的修订。应用和撤销都能重复提交，服务端自预览起保留批次 24 小时，过期返回 404，空闲时分批清理。
3. **独立卡片**。[存入收集箱](../../capture/src/main/java/com/donts/backend/capture/application/subscription/SubscriptionEntries.java)取得收集账号锁及条目行锁。若旧卡仍存在，先返回关联及回收状态。否则核对显示版本和摘录范围，在同一事务创建卡片、回执和关联。源正文或提取正文保存为服务端快照，站点字段区分来源。只有摘要时保留摘录并排队网页快照。来源改稿不会覆盖已存卡片。

[抓取测试](../../capture/src/test/java/com/donts/backend/capture/infrastructure/web/SubscriptionReaderTest.java)覆盖相对链接、gzip、恶意输入、内容清洗和代理策略。[卡片测试](../../capture/src/test/java/com/donts/backend/capture/application/SubscriptionCollectionTest.java)核对不同内容和摘录限制。[HTTP 集成](../../backend-app/src/test/java/com/donts/backend/integration/SubscriptionReaderIT.java)用专用 PostgreSQL、Redis 和可控的外部响应验证账号隔离、租约、分页、撤销与并发重试。
