# DontsApp CLI 与 Agent 工具契约审计

[首页](../../README.md) / [文档中心](../README.md) / Agent 设计

同样是「把评审日期改成周三」，先确认要改的内容在哪里。选定对象后，再选能核实结果的回执。

| 操作入口 | 怎样修改 | 用什么确认成功 |
| --- | --- | --- |
| 外部助手通过 [CLI](../cli.md) 改知识库文章 | `docs read` 读取修订，`changes prepare` 生成计划，审阅后用 `changes commit` 提交 | 核对操作号、基础修订、保存修订和变更清单 |
| 内置云端 Agent 改同一篇文章 | `read_doc` 查版本与目标块，`edit_doc` 提交提案 | 按任务审批模式处理后，查看 `applied` 回执中的修订 |
| 内置 Mac 本机 Agent 改项目中的 `note.md` | 在原项目授予编辑权限，`read_file` 读取原文，`edit_file` 提议精确替换 | 批准后看本机执行记录，再打开文件核对。修改不会同步到知识库 |

## 从三个实现取什么

| 来源 | 公开证据 | 在 DontsApp 的取舍 |
| --- | --- | --- |
| Pi | 作者解释早期版本为何只选少量可组合的操作。现行 read 实现限制单页行数和字节并给出续读位置，edit 要求旧文本可唯一定位，并返回变更细节。[作者文章](https://mariozechner.at/posts/2025-11-30-pi-coding-agent/) · [read 源码](https://github.com/earendil-works/pi/blob/main/packages/coding-agent/src/core/tools/read.ts) · [edit 源码](https://github.com/earendil-works/pi/blob/main/packages/coding-agent/src/core/tools/edit.ts) | 给分页指定单位，返回可直接传回的游标。整写、局部编辑以及面向人的差异预览有各自的输入成本与使用场景。 |
| Codex | 工程文章解释模型、工具执行和下一轮输入的循环。公开的 patch 处理器解析调用并检查权限。服务端协议向客户端报告进度和审批。[工程文章](https://openai.com/index/unrolling-the-codex-agent-loop/) · [处理器源码](https://github.com/openai/codex/blob/main/codex-rs/core/src/tools/handlers/apply_patch.rs) · [App Server](https://openai.com/index/unlocking-the-codex-harness/) | 模型只要足以决定下一步的结果。服务端保留归属、版本和操作记录，界面沿同一执行记录显示进度。 |
| Claude Code | 产品文档列出 Read、Edit、Write、Bash 等工具。官方仓库的 Bash 校验 hook 示例读取工具名和参数，拒绝时给出可执行的改法。Anthropic 的工程文章建议按任务评测工具、消除歧义并控制返回量。[工具文档](https://code.claude.com/docs/en/tools-reference) · [官方 hook 示例源码](https://github.com/anthropics/claude-code/blob/73c7bd6fae369805f1298a1c590d9ce16a330850/examples/hooks/bash_command_validator_example.py) · [工程文章](https://www.anthropic.com/engineering/writing-tools-for-agents) | 错误要能区分改参数、重新读取、查询结果和安全重试。对 Claude Code 的源码核对限于公开扩展代码。上述文章讨论 Anthropic 的通用工程经验。 |

## CLI 命令逐项决定

[命令定义](../../apps/cli/src/cli-arguments.ts)同时驱动参数解析和帮助，以下按 71 个入口列出用途。用 `dontsapp --help` 找命令组，再用组或子命令的 `--help` 查参数。脚本从标准输出读取 JSON，从标准错误和退出码判断失败。

| 命令 | 参数、结果与决策 |
| --- | --- |
| `update` | 检查并更新 CLI 与随包 Skills。`--check` 只读查询当前版本、最新稳定版与发布页，不写入安装目录。实际升级校验 SHA-256、版本号与随包 Skills 后再原子切换。 |
| `skills list` | 离线列出随 CLI 交付的 5 项内置 Skills 名称、用途与路径。 |
| `skills show` | 离线输出指定 Skill 的完整 `SKILL.md` 说明，供外部 Agent 或用户核对。 |
| `skills install` | 通过目录符号链接在 `--agent codex\|claude\|pi` 或 `--dir <path>`（二选一）启用随包 Skills。遇到用户已有同名文件或目录时返回冲突（退出码 6）并保留原内容。 |
| `auth login` | 通过设备授权登录。无人值守调用可关闭自动打开浏览器。登录结果只含身份和服务地址。 |
| `auth status` | 保留本地已存身份检查，未登录也是有效状态。 |
| `auth logout` | 保留单独的会话撤销动作。 |
| `config use` | 配置名和服务地址共同决定凭据绑定，非法地址在本地拒绝。 |
| `config list` | 只读配置目录，适用于选择已有配置。 |
| `docs list` | 返回文章概览。 |
| `docs tree` | 返回层级，移动前用它确定父级和顺序。 |
| `docs get` | 获取完整原生结构和修订，供需要无损内容的调用者使用。 |
| `docs read` | 有界的正文、提纲或 Markdown 阅读。返回下一页游标，修订变化后重新读取。 |
| `blocks get` | 读取一个已知原生块及编辑依据，避免为局部修改取整篇。 |
| `changes prepare` | 输入操作或计划文件，得到绑定修订的预览与摘要。 |
| `changes preview` | 可在提交前单独核对已准备文件，保持只读。 |
| `changes commit` | 用冻结的计划与预览核对生效修订、哈希和变化清单。无法核验的成功响应按结果未知处理，保留原操作号。 |
| `media prepare` | 媒体资源有专门的校验规则，生成同格式的编辑计划，复用已有提交入口。 |
| `schema edits` | 按需离线查看单项操作及引用组件。字段校验失败时，CLI 返回字段路径与对应的查询命令。 |
| `docs save` | 全文替换必须携带基础修订。冲突后重新读取，断线后先核对修订。 |
| `docs create` | 原生输入与 Markdown 文件互斥。创建结果未知时保留原操作号及输入。 |
| `docs move` | 位置与父级是树操作，成功后可由树读取验证。 |
| `docs trash` | 把指定修订移入回收站。与恢复分开，便于表达操作意图。 |
| `docs restore` | 从回收站按修订恢复。 |
| `docs versions` | 分页发现历史修订，游标供下一页使用。 |
| `docs version` | 读取一个确定的历史修订。 |
| `docs restore-version` | 同时需要历史版本与当前基础修订，冲突时重新确认。 |
| `docs checkpoint` | 为当前修订建检查点，结果不明时读取版本列表核对。 |
| `docs attachments` | 列出现有关联，供后续按资源 ID 操作。 |
| `docs attach` | 关联已有资源，与上传字节的生命周期分开。 |
| `docs detach` | 解除指定关联，结果不明可查附件列表。 |
| `docs backlinks` | 返回引用本文的来源。 |
| `docs outbound-links` | 返回本文引用的目标，保留方向明确的名字。 |
| `docs tags` | 读取当前标签集合。 |
| `docs set-tags` | 替换集合用可重复的 tag-id。清空改为显式 clear，省略两者或同时提供均报错。 |
| `docs export` | 导出单篇 Markdown 到新文件，目标已存在时保留原文件。 |
| `docs preview-markdown` | 检查交换文本如何转为原生结构，独立于写入。 |
| `tags list` | 列出文章标签 ID 与名称。 |
| `tags create` | 创建标签，结果不明时先查已有标签。 |
| `tags rename` | 用 ID 定位后改名，名称通过命名参数提供。 |
| `tags delete` | 按精确 ID 删除，单独暴露破坏性操作。 |
| `search` | 跨文章与卡片搜索，支持范围、过滤及游标。按结果中的对象类型精读。 |
| `captures create` | 支持文字、链接、附件组合，首条追记有明确输入方式。回执丢失可用原内容和同一操作号重试。 |
| `captures list` | 视图、种类和筛选只影响列表，默认有界，续页用返回游标。 |
| `captures get` | 查一张卡片的正文、快照、追记和理解状态，也是写后核对入口。 |
| `captures patch` | 用显式布尔值设置置顶和归档状态，可与标题和基础修订一起在一个 PATCH 中生效。 |
| `captures tag add` | 一次添加一个标签。卡片和标签均用位置参数，取消同义的 name 选项。 |
| `captures tag remove` | 用相同位置参数移除标签。 |
| `captures entry add` | 追加一条追记，正文或正文文件二选一。丢失响应先查卡片，自动重发可能追加两次。 |
| `captures entry update` | 输入具体追记 ID 与正文，保留与追加不同的定位要求。 |
| `captures entry delete` | 按卡片和追记两级身份删除。 |
| `captures trash` | 可恢复地移入回收站，与永久删除分开。 |
| `captures restore` | 恢复已移入回收站的卡片。 |
| `captures delete` | 永久删除需要服务端验证回收站前置状态。 |
| `captures refresh-snapshot` | 发起原始网页重新抓取，接收后可查卡片状态。 |
| `captures re-enrich` | 重新排队理解任务。与重新抓取的数据来源和成本不同。 |
| `captures promote` | 创建正式文章的独立操作。即使调用者省略操作号，也在发送前生成，断线返回该号。 |
| `captures tags` | 查询收集箱标签分布，用于筛选卡片。 |
| `captures stats` | 直接返回视图计数，省去全量翻页。 |
| `assets upload` | 先申请短时票据再上传字节。初次申请若丢失响应，客户端尚未发送文件。取得资源 ID 后可恢复同次上传。 |
| `assets get` | 查询资源元数据与状态，适合上传后核对。 |
| `assets download` | 下载到新文件，以本地路径和字节数交付。 |
| `navigation get` | 读取导航状态。 |
| `navigation favorite` | 显式 true/false 设置目标状态，一个命令覆盖两种值。 |
| `navigation visit` | 记录实际访问事件，与读取导航分离。 |
| `settings get` | 获取当前偏好。 |
| `settings patch` | 只发送指定字段。空更新或不受支持的主题、字体、宽度在本地报错，帮助列举可选值。 |
| `exchange preview` | 对导入文件预检，得到随后确认所需的 digest。 |
| `exchange confirm` | 原文件、digest 和操作号共同标识一次导入。 |
| `exchange operation` | 丢失确认响应时按原操作号查结果。 |
| `exchange export` | 将多篇文章或子树导出为归档。单篇 Markdown 用 `docs export`。 |

## 内置 Agent 工具逐项决定

[工具枚举](../../backend/agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/AgentTool.java)列出两个宿主合计 27 个工具名。每段对话固定在一端，模型只看到当前任务有权使用的子集。

- **云端**。[CapabilityAdmission](../../backend/agent/src/main/java/com/donts/backend/agent/application/capability/cloud/CapabilityAdmission.java) 在受理时记录模型可用的工具、技能、连接和审批模式。[CloudTools](../../backend/agent/src/main/java/com/donts/backend/agent/infrastructure/engine/cloud/CloudTools.java) 按快照注册。「本次只读」按工具和具体动作限制整个任务，不能委派、写入、执行命令或调用 MCP。
- **本机**。[LocalEngine](../../backend/agent-local/src/main/java/com/donts/backend/agent/local/LocalEngine.java) 根据本轮项目授权、隔离能力、连接和记忆开关装配工具。项目「只读」只限制项目访问。它仍允许只读分工，记忆和外部查询另行授权。未选项目时没有文件和命令工具。
- **共享校验**。[TaskToolCatalog](../../backend/agent-core/src/main/java/com/donts/backend/agent/application/capability/TaskToolCatalog.java) 检查宿主允许的工具及审批集合。模型可以发现尚未展示参数的工具，不能通过发现工具扩大权限。

### 查询、写作和任务控制

| 云端专有工具 | 模型什么时候用 | 如何核实结果 |
| --- | --- | --- |
| `search` | 用关键词从文章、收集和会话引用里找候选对象 | 搜索命中只能帮忙定位，引用前还要读材料 |
| `read_ref` | 按短句柄、文章 ID 或卡片 ID 读材料。「本次只读」可通过 `input:1` 等句柄[读本次附件](../../backend/docs/features/agent-sandbox.md#只读任务怎样读附件) | 看材料来源与下一页偏移，沿用冻结的内容 |
| `read_doc` | 读 Markdown、大纲或指定块 | 编辑前取当前修订号和目标块 ID |
| `write_doc` | 生成一篇新文章 | 预览候选内容，按审批和保存回执确认是否新建 |
| `edit_doc` | 局部替换、插入、删除或修改表格 | 按 `baseRevision` 核对原文，示例见[一次改稿](../internal-agent.md#一次改稿经过哪些代码) |
| `capture` | 查看、创建、追记、整理卡片或转为文章 | 新建用 `action=create`，按具体动作查卡片和文档回执 |
| `manage_doc` | 操作页面树、标签、历史、附件与回收站 | 区分元数据和正文版本，恢复前先查版本 |
| `manage_blog` | 管理博客发布和单篇分享 | 对外发布和创建分享在 Bypass 下也要人工确认 |
| `workspace` | 查询活动和导航，用 `references_list` 列出本会话最近引用，管理偏好与技能 | 核对具体动作的输入范围，凭据和审批模式不在此工具中 |
| `ask_user` | 需要用户选择方向或补充信息 | 等待回复后再从原调用继续 |
| `manage_schedule` | 查看和维护原会话计划 | 核对时区、下次执行时间与设备会话。定时触发时不挂载此工具 |

### 按条件加入的能力

| 工具 | 开放范围 | 如何核实结果 |
| --- | --- | --- |
| `tool_search` | 两端[按需加载](../../backend/docs/features/agent-prompts.md#管理工具怎样按需加载)工具定义，也可发现本轮有权使用的外部工具 | 发现结果只说明拿到定义。本机读取外部目录还有独立的 `mcp_discover` 审批 |
| `show_interactive` | 两端可生成结构化流程或数值演示，云端定时任务不提供 | 核对会话中可操作的演示。生成演示不会发布网页 |
| `delegate_tasks` | 两端可发起一批 1 至 3 项[后台只读分工](agent-subagents.md#资料在哪里读取) | 首答后仍可继续提问、追加分工指令或停止。等主 Agent 接回结果，再查最终答复或写入回执 |
| `load_skill` | 云端按冻结的内置或个人技能版本读取。本机只读随包的 `technical-writing` 和 `interactive-visual` | 核对技能版本、`SKILL.md` 及附带文件，后续操作仍受本轮权限约束 |
| `memory` | 开启[长期记忆](agent-layered-memory.md)后可用 `list`、`save`、`correct`、`forget`。`recall` 仅云端提供 | 云端按账号查询，本机按项目查询，本机改动逐项确认。看回执中的条目标识和修订 |
| `mcp_call` | 云端已有连接或授权范围时可查询、申请访问、发起外部写入。本机仅当本轮勾选连接后可查询 | 见[两端的授权和结果](agent-mcp-connections.md#接入和执行)。外部写入结果未知时先到目标服务核实 |
| `list_files`、`search_files` | 仅本机，列出授权项目目录或搜索文件名和文本 | 用相对路径和 `nextOffset` 续读。遇到 `scanLimited` 先缩小搜索范围 |
| `read_file` | 云端读取沙箱文件，可用图片预览检查绘图结果。本机读取授权目录内最多 1 MiB 的 UTF-8 文本 | 本机按 `nextOffset` 续读。父任务编辑前需要自己读过目标文件 |
| `write_file`、`edit_file` | 云端写沙箱文件，本机在可编辑或可执行项目内逐项审批 | 新文件用 `write_file`，已有文件用 `edit_file`。本机替换的原文必须唯一，文件在批准前有变化时先重读 |
| `execute` | 云端在可用的远端沙箱运行。本机通过隔离检查并获得可执行权限后，逐条批准 `/bin/sh` 命令 | 核对完整命令、退出码和实际文件。失败、超时或停止都可能已产生修改。详见[一次允许的范围](../agent-local.md#允许一次的范围) |
| `publish_output` | 仅云端，主动将沙箱文件作为工作区产物交付 | 核对产物 ID 和版本。自动采集的文件也要查产物回执 |
| `render_diagram` | 仅云端，依赖 E2B 和资产上传能力 | 核对图表预览和私有资产标识 |
| `web_search`、`web_fetch` | 仅云端，需要 Tavily | 先选来源，再提取网页正文并按材料句柄续读 |

### AgentScope 装配时检查什么

[HarnessFactory](../../backend/agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/HarnessFactory.java) 在创建 Harness 前后各核对一次工具名。框架补入的未授权工具会导致装配失败。`PermissionMode.DONT_ASK` 配合已准入的工具清单使用，涉及业务审批时，工具先保存待定操作，再通过 `ToolSuspendException` 挂起。重启后从原决定和回执继续，不能把框架允许调用工具当成用户已批准执行。

- 两端关闭框架默认网页工具、自动工作区上下文、`@` 路径展开、动态技能、默认技能装载、记忆工具和钩子。技能与记忆只走上表列出的入口。
- 关闭默认子 Agent 与动态创建入口，移除 `wait_async_results`。`delegate_tasks` 使用[受控的 Super Agent 和 Durable Job](agent-subagents.md#哪些由框架负责)，工作范围、预算和审批由原任务限定。
- 关闭框架默认压缩、工具结果淘汰、对话转录、Harness 日志和默认追踪日志。两端使用同一套[上下文预算与自动压缩](agent-context-compaction.md#自动压缩如何保留最近的操作)。执行检查点、业务记录和操作回执各自保留。
- 只有已启用远端沙箱的云端任务才挂接框架文件系统，去掉其隐式目录、通配搜索和文本搜索工具。其他任务关闭框架文件和 Shell 工具。本机同名操作由[项目工具](../../backend/agent-local/src/main/java/com/donts/backend/agent/local/workspace/WorkspaceTools.java)实现，命令经过签名的 macOS 宿主。

具体权限、限额与挂起行为见[云端运行实现](../../backend/docs/agent-runtime.md)和[本机授权与恢复](../agent-local.md#掉线或重启后怎么继续)。

## 如何验证这些取舍

- 从编译后的 CLI 启动独立进程，检查组和叶子帮助、一次组合 PATCH 的请求体、非法参数的零写入。模拟服务端收完请求即断开，检查追加追记与可幂等创建返回不同的恢复指令，并核对实际请求次数。
- 隔离 Agent 会话先读取文章、提出一次修改并拒绝。另行更新文章修订后发后续消息，让确定性模型通过真实工具搜到旧引用，再逐页打开，最后读当前修订。校验搜索返回的字段、正文连续性、已拒绝提案、最终答复和跨账号隔离。
- 本机从只读项目开始，核对只有查询工具能访问文件。另发一轮并授权编辑，在修改预览处重启，重新授权后核对原预览，批准一次再读文件。用[审批重启验收](../../backend/docs/testing.md#本机-agent-与随包-jvm)的 `--approval-restart` 检查命令只追加一次。该场景会调用真实模型。
- 与真实模型比较工具选择收益时，保持任务、模型、权限、预算相同，分别记录成功率、无效工具调用、重复写入和工具结果字节数。契约测试可验证参数与数据效果。模型自行选对工具的概率需要另外测量。

编译后的 CLI 进程回归使用 `corepack pnpm --filter @dontsapp/cli test:process`。隔离会话、Java 数据层和 Chromium 验收使用 `python3 backend/scripts/test_agent.py --scenario conversation`，模型传输由本机模拟。
