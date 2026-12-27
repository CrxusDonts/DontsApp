# Agent 的远程 MCP 连接

[首页](../../README.md) / [文档中心](../README.md) / Agent 设计

请 Agent「查一下这个仓库有没有同类问题，没有就新建一个 Issue」。云端可以先查询，再按审批模式提交写入。Mac 本机只能通过单独配置的服务查询。**连接成功、拿到查询结果、创建 Issue 各有自己的回执。** 看到前两项时，还不能认定 Issue 已创建。

| | 云端对话 | Mac 本机对话 |
| --- | --- | --- |
| 连接从哪里来 | 在「设置 → 连接与授权 → MCP 服务」添加 GitHub 预设或自定义远程 HTTP 连接。收到聊天授权卡时也可添加 | 在输入区的「外部工具」设置一个可信的公网 HTTPS 服务，新消息发送前勾选，原任务的自动接续沿用该选择 |
| 谁决定范围 | 用户授予具体仓库或整条自定义连接的资源权限。任务只使用获准工具 | 用户列出 1 至 16 个完整工具名。首次读取对应工具定义和每次外发查询都要确认 |
| 能否写入 | 默认模式逐次确认。Bypass 可自动批准授权范围内的写入。新增或扩大访问范围始终要用户决定 | 仅支持只读查询，不开放写操作、OAuth、申请扩权或启动本机 stdio 服务 |
| 如何查看结果 | 查询返回带来源的材料，写入另查提案及外部操作回执 | 查询结果发给本轮所选模型。会话执行记录显示审批和查询状态 |

## 接入和执行

两端分别保管连接和凭据。模型按 `tool_search` 找到本任务能访问的定义，再通过 `mcp_call` 请求操作。远端名称、描述、只读提示和响应内容都不能扩大权限。实际派发处用 [McpCallGuard](../../backend/agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/mcp/McpCallGuard.java) 核对连接、工具与参数。

云端将凭据按账号加密保存，连接通过出站策略校验。工具目录分页读取且有数量和大小上限。[任务开始时](../../backend/agent/src/main/java/com/donts/backend/agent/application/capability/cloud/CapabilityAdmission.java)已有未撤销的连接或已授权范围，才会加入 `mcp_call`。账号尚无连接时先在设置中添加，再发送新任务。「本次只读」的云端任务不开放 MCP。[云端调用入口](../../backend/agent/src/main/java/com/donts/backend/agent/infrastructure/engine/mcp/cloud/McpCallToolHandler.java)区分三种操作。

| `mode` | 会发生什么 |
| --- | --- |
| `request_access` | 暂停任务，展示服务、资源范围和原因。批准或拒绝都要用原任务所绑定的有效登录会话。GitHub 按授权的仓库限制实际参数，未知自定义服务按整条连接授权 |
| `query` | 已获准的只读工具直接查询，保存带来源的材料。先返回最多 16 KiB 的正文，截断时可按材料引用和 `nextOffset` 续读 |
| `action` | 生成固定参数的写入提案。人工确认或自动批准后入队，主任务等外部回执再继续。操作可能已发出却没有可靠结果时标为 `unknown`，不自动重发 |

例如，用户要查一张装箱单，模型只能用 `request_access` 提交 `service` 和 `reason`，可以在 `resource` 中建议范围。GitHub 用 `owner/repo`，其他服务用 `connection`。具体连接由用户选择。若申请里还传了 `connectionId`，工具返回 `needs_correction`，指出哪一项需要去掉。此时没有产生授权提案，也没有发出查询。

批准后，模型用 `tool_search` 查询可用定义，再按 `query` 传入 `connectionId`、`toolName` 和对象类型的 `arguments`。这三种操作的说明和校验都来自[同一份字段定义](../../backend/agent-core/src/main/java/com/donts/backend/agent/application/execution/tool/ToolActionSchema.java)。纠正参数不能替代用户授权。

### Mac 本机怎样查询

例如，[用 Microsoft Learn 查询 Blob 存储文档](../agent-local.md#查询外部文档)。在「设置外部工具」填入带路径的公网 HTTPS 地址和完整工具名 `microsoft_docs_search`。地址不能带账号、查询串或片段。需要认证时使用独立的 Bearer 令牌，避免把模型密钥或应用登录凭据交给外部服务。未选项目也能使用这一连接。勾选它不会授予文件或命令权限。

1. **核对服务与工具**。模型用 `connectionId=local`、`kind=read` 和完整工具名请求发现。批准 `mcp_discover` 后才连接并读取目录。仅接受已列出、明确声明只读、无破坏性标记且参数可校验的定义。至此还没有发出查询。
2. **核对将要发出的内容**。`mcp_call` 只接受 `mode=query`。检查服务地址、工具名和完整参数，确认可以把这些内容交给该服务再批准。宿主会重新读取目录并核对定义，变更后的工具不能沿用原批准。只读声明来自服务方，请先核对服务是否可信。
3. **阅读结果**。[本机查询客户端](../../backend/agent-desktop/src/main/java/com/donts/backend/desktop/mcp/McpReadClient.java)优先取文本块，没有文本时才尝试从结构化对象生成文本。`externalText` 最多 12 KiB，`truncated` 标明截断。需要更多信息时可缩小范围另查。没有可用结果时不能据此推断「没有匹配项」。实际查询已发出却收不到可核实的答复时，记录为结果待核实，禁止自动重放。
4. **断线后核对原连接**。已受理任务恢复时核对原模型、项目授权和连接指纹。指纹包含端点、工具列表、解析方式及是否使用令牌，不保存令牌或其哈希。尚未发出的消息另按连接版本核对，更换令牌后需[改回草稿再选连接](../agent-frontend.md#恢复本机任务和待发消息)。重新打开待审任务不会替你同意请求。

默认用系统 DNS。可选的 Cloudflare 解析仅在用户批准后发送服务域名，解析失败不会自动切换。移除连接无法撤回已发出的请求或模型已收到的结果。网络限制和审批回执见[本机 MCP](../../backend/docs/designs/agent-core.md#本机-mcp)。

## 用户从聊天接入 GitHub

1. 云端 Agent 提交访问申请。选择已有连接或连接 GitHub。使用浏览器授权时，回调通过一次性 `state`、PKCE 和原账号核对身份。连接认证后仍要选择愿意开放的仓库。
2. 客户端检测工具后，核对仓库并点「授权并继续」。服务端在同一事务中保存资源授权和决定，重新排队原任务。拒绝时原任务也会收到决定。刷新后可查原回执。
3. 原任务按目标和刚获准的连接发现工具，读取 Issue 并保存查询材料。授权已撤销或目录失效时不能继续沿用原权限。管理页可以查看状态和撤销授权。
4. 默认模式下，核对提案中的连接、工具、仓库、标题、正文和参数再批准。Bypass 模式下，已授权范围内的操作可以直接进入执行队列。
5. 成功后查服务返回的文本、对象引用和结构化内容。若看到 `unknown`，到目标仓库按标题和唯一标识核实实际结果，避免重复创建。

## 部署与验证

云端 GitHub 预设固定使用 `https://api.githubcopilot.com/mcp/`，可直接使用访问令牌。要启用浏览器授权，在 GitHub 登记应用并配置 `BACKEND_AGENT_MCP_GITHUB_CLIENT_ID`、`BACKEND_AGENT_MCP_GITHUB_CLIENT_SECRET` 和 `BACKEND_AGENT_MCP_OAUTH_CALLBACK_URL`。公开回调路径为 `/api/v1/agent/mcp/oauth/callback`。OAuth App 默认申请公开仓库权限 `public_repo`，确有私库需求时可将 `BACKEND_AGENT_MCP_GITHUB_OAUTH_SCOPES` 设为 `repo`。应用内仍按授权范围核对实际工具参数。

- **云端真实写入**。仅在已获准的测试仓库执行。先用有权限的 GitHub CLI 登录，供独立读回与关闭验收 Issue。在私有环境注入 `TEST_GITHUB_MCP_REPOSITORY` 和 `TEST_GITHUB_MCP_TOKEN` 后，从仓库根目录运行 `python3 backend/scripts/test_agent.py --scenario github-mcp --skip-browser`。场景使用隔离数据库和确定性模型，经真实 GitHub MCP 创建、读回并关闭带唯一标记的 Issue。若代理 DNS 返回保留地址，可用 `TEST_GITHUB_MCP_IP` 为隔离 JVM 指定核实过的公网 A 或 AAAA 记录。TLS 仍校验原域名。
- **本机真实查询**。按[随包 JVM 验收](../../backend/docs/testing.md#本机-agent-与随包-jvm)运行 `--capability mcp`。该场景会调用真实模型和外部文档服务，检查两次审批、查询来源以及重启后的重放与改投保护。日常可先用 `DesktopMcpTest` 检查回环服务。
