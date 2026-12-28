# 测试与可测性

[首页](../../README.md) / [后端文档](README.md) / 入门与工程约定

> [!NOTE]
> 本文汇总 `backend/` 的分层测试矩阵、Maven 验证配置、隔离验收脚本及环境隔离纪律。实际交付结果以当次命令输出与报告为准，测试定义和历史报告不能替代当前重跑。

## 测试分层与命令速查

| 测试层级 | 命令（在 `backend/` 执行） | 覆盖范围 | 环境前提 |
| --- | --- | --- | --- |
| 快速单测与架构守卫 | `./mvnw test` | 编译、Spotless、Checkstyle、全模块 Mockito 业务回归、协议与 ArchUnit 守卫 | JDK `25`，无需 Docker |
| 单模块快速测试 | `./mvnw -pl <module> -am test` | 指定模块及上游依赖的快速测试（如 `knowledge`、`blog`、`agent`） | JDK `25`，无需 Docker |
| 快速检查与打包 | `./mvnw verify` | 上述全部检查并构建 `backend-app/target/donts-backend.jar`（不跑 `*IT`） | JDK `25`，已构建 `@dontsapp/blog` 资产 |
| 标准真实集成 | `./mvnw verify -Pintegration` | Testcontainers 专用 PG/Redis/SeaweedFS + 真实 JAR HTTP + 正式 Docker 镜像启动 | Docker 可用 |
| 客户端全栈联调 | `python3 scripts/test_client.py --client-root /abs/path/DontsApp` | 隔离 PG/Redis/S3 + 冻结 JAR + Web + CLI + MV3 扩展 + Java 博客（Chromium） | Docker、Node/pnpm、Playwright |
| 本机 Agent | `./mvnw -pl agent-local -am package` | 共享执行入口、临时项目和 SQLite，另见[随包 JVM 验证](#本机-agent-与随包-jvm) | JDK 25 |
| 云端 Agent | `python3 scripts/test_agent.py --client-root ..` | `agent-integration` 持久层、合成模型、HTTP/SSE 与浏览器 | JDK 25、博客资产、Docker、Playwright |
| 博客与缓存专项 | `python3 scripts/test_blog.py --client-root /abs/path/DontsApp --caddy` | 博客预览/发布/撤回、Caddy 公开路径、PG 停机缓存 HIT 与 Redis 故障降级 | Docker、Playwright |
| 代码沙箱专项 | `python3 scripts/test_agent_sandbox.py --client-root /abs/path/DontsApp` | 默认验证沙箱归档和拒绝边界。远端参数见[沙箱专项](#沙箱迁移联网与性能专项) | 已构建当前 JAR、Docker、Playwright |
| 模型配置与迁移专项 | `python3 scripts/test_rich_content.py --test-class <类名>` | 独立空库运行 `SchemaBaselineAcceptanceIT`、`AgentUxMigrationIT`、`ModelProfilesPersistenceTest` 等 | Docker |
| Tavily 联网专项 | `python3 scripts/test_tavily.py` | 独立 PG 验收 Tavily 持久化；加 `--live --agent-env <文件>` 实测四类接口 | Docker |
| 文档与脚本检查 | `python3 scripts/check_docs.py` 与 `PYTHONPATH=.. python3 -m unittest discover -s scripts/tests` | 后端 Markdown 相对链接检查与运维、开发脚本单测 | Python 3 |

## 快速回归与架构守卫

快速测试由 Surefire 执行（匹配 `*Test`），默认无需模型密钥、外网、PostgreSQL 或 Redis。桌面会话测试使用临时 SQLite 库。外部依赖在 Repository、Mapper、存储或网络端口处用 Mockito 或本机确定性 `HttpServer` 隔离，核心业务规则和对象协作保持真实执行（详见 [开发规范](coding-conventions.md#91-按功能组织回归测试并完成真实集成验收)）。

核心快速回归与守卫分布如下：

- **架构与代码质量守卫（`backend-app/src/test/java/com/donts/backend/bootstrap/`）**：
  - `ArchitectureTest`、`ModuleTopologyTest`、`ModuleComponentTest`：零豁免约束多模块无环、跨模块只走 `*.api.*`、领域纯度、`interfaces` 不依赖 `infrastructure`、逐表验证 MyBatis SQL 仅访问本模块表。
  - `SandboxRuntimeArchitectureTest`：约束 E2B 统一入口并禁止业务进程启动宿主浏览器或子进程渲染器。
  - `DtoBuilderContractTest`、`DtoConstructionArchitectureTest`、`ProductionExpressionStyleTest`、`AgentStoreNamingTest`、`TaskCapabilityArchitectureTest`、`MigrationBaselineContractTest`：校验长参数 DTO Builder、表达式风格、命名规范与迁移基线约定。
- **公共与运行基建**：`JsonUtilsTest`、`JsonConfigurationTest`、`ProtocolErrorsTest`、`VirtualThreadsConfigurationTest`、`TestProcessEnvironmentTest`、`OutboundProxyConfigTest`、`PostgresOwnerLocksTest`。
- **业务核心流**：
  - 身份与 Redis：`IdentityFlowTest`、`RedisInfrastructureTest`。
  - 知识与正文：`DocumentFlowTest`、`SearchFlowTest`、`HistoryFlowTest`、`NavigationFlowTest`、`TrashFlowTest`、`TagFlowTest`、`DocumentAttachmentFlowTest`、`MarkdownCodecFlowTest`、`MarkdownExchangeFlowTest`、`ContentAssetFlowTest`、`NativeContentContractTest`、`SemanticOperationsTest`、`TableSemanticTest`。
  - 附件、收集与博客：`AssetFlowTest`、`AssetProtocolTest`、`S3StorageTest`、`CaptureWorkerAndMapperSqlTest`、`WebMetadataAndSnapshotFlowTest`（其余收集单测见 [收集模块](features/captures.md)）、`RedisBlogPageCacheTest`。
  - Agent 执行入口、审批和分工从 `AgentRuntimeTest`、`UnifiedHarnessTest`、`AgentToolPolicyTest`、`UserInputHitlTest`、`BypassApprovalTest`、`ContextCompactionMiddlewareTest` 和 `DelegateTasksToolTest` 查起。
  - Agent 模型与工具见 `AgentModelFactoryTest`、`ModelSettingsRetirementTest`、`ModelCredentialsTest`、`BoundedToolOutputTest`、`DocumentAuthoringServiceTest`、`McpTransportTest`、`McpActionHarnessTest`、`DemandSandboxTest`、`E2bArtifactRendererTest` 和 `OpenApiContractTest`。

## 真实 JAR 与容器集成验收

`backend-app/pom.xml` 定义两个互斥的 Failsafe profile（不要同时启用），缺少 Docker 或中间件启动失败时必须失败，禁止跳过冒充通过：

### 标准集成（`-Pintegration`）

由 [BackendTestSupport](../backend-app/src/test/java/com/donts/backend/integration/BackendTestSupport.java) 统一拉起专用 `postgres:17.6-alpine`、`redis:7.4.2-alpine`、`chrislusf/seaweedfs:4.52`，加载 `backend-app/target/donts-backend.jar` 并等待 `/health/ready` 就绪后发起真实 HTTP 请求：

| 集成测试类 | 验收核心链路 |
| --- | --- |
| `BackendHttpIT` | 登录与跨 JVM 重启会话保持、账号隔离 404、并发保存 CAS、历史失败事务回滚、未知字段与 `8 MiB` 请求体拒绝、注销、登录限流 429、搜索、历史恢复、页面树防环与并发移动咨询锁 |
| `KnowledgeLifecycleIT` | 标签唯一性与整集合替换、回收站分页/恢复与回滚、私有附件直传与对象损坏校验、文档附件列表、Redis 暂停 503 与恢复就绪 |
| `DirectAssetUploadIT` | 预签名并发幂等、条件写 412、20 张 pending 配额、未完成上传过期清理、微秒级时间戳一致性 |
| `RichContentIT` / `DocumentMediaIT` / `NativeEditorIT` | 原生 `schemaVersion=4` 正文与 Markdown 预览/导出往返、正文媒体归属与历史引用保护、拒绝旧原型版本与 `root` 字段 |
| `ContentOperationsIT` / `DocumentCreationIT` / `NavigationPreferencesIT` / `KnowledgeWorkflowIT` | 对外内容有界读取与语义编辑提交、幂等创建与父位置、收藏/最近访问与账号偏好 |
| `ProdCutoverParityIT` / `DocumentAuthoringAndSkillPersistenceIT` | 全新 `V1` 与生产切库脚本 `prod_cutover_v3_harness.sql` 结构等价校验；`write_doc`/`edit_doc` Bypass 原子提交、Default 单跳审批暂停与 `agent_tasks.activated_skills` 持久化 |
| `CaptureIT` / `CaptureSearchIT` / `CaptureSnapshotIT` | 收集卡片、追记、标签、快照抓取、转正与跨模块搜索 |
| `PublishingIT` / `PublishingTagsIT` | 站点/草稿/冻结预览/不可变快照发布、独立媒体授权、撤回与批量标签 CAS |
| `WorkspaceExchangeIT` / `WorkspaceActivityIT` / `DeviceAuthorizationIT` | 多文件/ZIP 导入导出、V23 工作区首页活动汇总与按日分页、设备授权挑战/轮询/撤销 |
| `UnifiedAgentIT` / `AgentSkillsIT` / `AgentApprovalModeIT` / `AgentCapabilityStoreIT` | 统一 `agent` 入口与 `ask_user`、技能导入管理、V26 默认/Bypass 审批模式与自动入队 |
| `MaintenanceIT` | 停写式联合备份（`pg_dump` + S3 全量对象）与空目标恢复、损坏归档和非空目标拒绝 |
| `ContainerStartupIT` | 使用本地运行时 [Dockerfile](../Dockerfile) 与本次 JAR 构建临时镜像，验收迁移、readiness、登录拒绝及 UID `10001` |

以下测试需要专用环境，普通 `-Pintegration` 不收集它们。请在 `backend/` 按表运行。缺少隔离库时直接执行 Agent 集成类会失败。

| 测试 | 运行入口 |
| --- | --- |
| `Agent*AcceptanceIT`、`AgentQueueSignalIT` | `python3 scripts/test_agent.py` 创建隔离库、Redis 和本地协议服务后运行 `-Pagent-integration` |
| `AgentStreamPerformanceIT` | `python3 scripts/test_agent.py --scenario performance` 单独创建测量库并采集流式写入指标 |
| `SchemaBaselineAcceptanceIT`、`EmailUsernameMigrationIT`、`AgentUxMigrationIT` | `python3 scripts/test_rich_content.py --test-class <类名>` 每次创建独立空库 |

### Agent 持久层集成（`-Pagent-integration`）

在 `backend/` 执行下面的命令，可分别验证同一套会话契约在两个宿主上是否成立。第一条只需 JDK 25 和项目依赖。第二条还需要 Docker 和[博客构建产物](../../docs/development.md#本地全栈启动)，并会继续跑云端分工的 HTTP 验收。

```bash
./mvnw -pl agent-local -am -Dtest=LocalConversationContractTest -Dsurefire.failIfNoSpecifiedTests=false test
python3 scripts/test_agent.py --scenario delegation --skip-browser
```

[共享会话契约](../agent-core/src/test/java/com/donts/testing/agent/ConversationContract.java)用同一个可控模型驱动 [SQLite 桌面宿主](../agent-local/src/test/java/com/donts/backend/agent/local/LocalConversationContractTest.java)和 [PostgreSQL 云端宿主](../backend-app/src/test/java/com/donts/backend/integration/AgentConversationContractAcceptanceIT.java)。两端都实际读写各自的存储。排查差异时，对照 `agent-local/target/surefire-reports` 和 `backend-app/target/failsafe-reports` 中的对应测试。

| 输入与时机 | 应看到的结果 |
| --- | --- |
| 连续问答 31 轮，重开会话，重发第一页以外的首轮操作 | 内容相同返回原任务，改投其他内容报冲突。压缩后重发同一压缩请求只生成一份摘要，下一次追问用到摘要，历史仍能读到全部原文 |
| 请求写入，在等待审批时重开会话 | 恢复审批不多发模型请求，批准后只写一次，沿用原预算。上一轮的批准不能用于下一轮。取消新请求后重发，原有写入和用量保持不变 |
| 后台读取期间先问完另一个问题 | 原任务接续时看不到中间问答。原任务含分工计四次模型请求，独立问题计一次。压缩原文依次出现原答、独立问答、接续答复，原问题只出现一次 |

第二条命令会建专用 PostgreSQL、Redis 和对象存储，给 Maven 子进程显式传入 `TEST_DATABASE_URL`、`TEST_DATABASE_USER`、`TEST_DATABASE_PASSWORD`、`TEST_REDIS_PORT` 和存储端点。`./mvnw -Pagent-integration verify` 还覆盖任务接管、审批回执、执行预算、记忆归并、定时任务和 MCP 授权。具体收集范围见 [Failsafe 配置](../backend-app/pom.xml)。缺少专用连接时从脚本入口重跑，不要把日常连接填进测试环境。

## 端到端与专项隔离脚本

[脚本导航](../scripts/README.md)列出各入口。云端联调用本次创建的容器和随机端口。本机助手用临时账号目录、项目和 SQLite 库，打包与签名检查无需 Docker。下文命令均从 `backend/` 执行。

### 客户端全栈联调（`test_client.py`）

```bash
./mvnw verify
python3 scripts/test_client.py --client-root /absolute/path/to/DontsApp
```

脚本拉起本轮专用的 PostgreSQL / Redis / SeaweedFS 与冻结 JAR，启动真实 Web、Java 博客、构建后 CLI 和 MV3 浏览器扩展。Chromium 随后走一遍核心读写链路：登录、Tiptap 正文自动保存与刷新重开、修订冲突保护、预签名直传与 CDP 故障重试、搜索与历史恢复、收集卡片与博客预览发布，以及 CLI 语义编辑提交。证据输出到 `.local/client-tests/<run-id>/`，全程禁用 trace/HAR 且不记录密码或令牌。

### 博客与 HTML 缓存专项（`test_blog.py`）

```bash
./mvnw -pl blog -am test
python3 scripts/test_blog.py --client-root /absolute/path/to/DontsApp --caddy
```

验证博客预览隔离、发布、公开页面与撤回；加 `--caddy` 时经 Caddy 校验公开路径与页面缓存 `MISS`/`HIT`、更新/撤回失效、专用 PG 暂停时命中缓存仍返回 200，以及专用 Redis 暂停时优雅降级 `BYPASS`。若单独验证真实 Redis 博客缓存集成类，针对本轮专用 Redis 端口运行：

```bash
./mvnw -pl blog -am -Dtest=RedisBlogPageCacheTest,RedisBlogPageCacheIntegrationTest \
  -Dsurefire.failIfNoSpecifiedTests=false -Dblog.cache.test.redis.port=<本轮专用端口> test
```

### 本机 Agent 与随包 JVM

下面的命令都在 `backend/` 执行。先确定要验证哪一层。比如出现“重启后还在等待批准”，先查原审批能否恢复，再查签名应用能否重新取得目录权限。Java 测试、打包和默认签名检查都不调用付费模型。

#### 先验证 Java 和 SQLite

```bash
./mvnw -pl agent-local -am package
```

用 JDK 25 运行。该命令执行 `agent-core` 与桌面宿主的快速测试，打包 JAR 并写出 `agent-local/target/runtime-classpath`。独立宿主用[内存检查点](../agent-core/src/test/java/com/donts/backend/agent/embedding/AgentRuntimeTest.java)验证只读执行和审批能力缺失时的拒绝。桌面用临时项目和账号库，覆盖同一操作重发、审批时文件变化、拒绝、取消、分页与账号隔离。模型响应可控，测试使用真实执行循环和 SQLite。端云相同行为的断言见[共享会话契约](#agent-持久层集成-pagent-integration)。

#### 打包并离线检查同一份 JVM

需要 Apple Silicon Mac、Apple 命令行工具和带 `jdeps`、`jlink`、`jpackage` 的 arm64 JDK 25。多套 JDK 共存时先检查 `JAVA_HOME`。[构建脚本](../scripts/build-local-agent.sh)会让 Maven 跳过测试重新打包，首次解析依赖可能需要联网。离线检查从生成应用后开始。

```bash
bash scripts/build-local-agent.sh
```

1. [模块分析](../scripts/local_modules.py)对照 `agent.jar` 的 `Class-Path` 和实际 JAR，再用 `jdeps` 递归扫描。清单不符时先核对 `runtime-classpath`。如果自有代码缺少依赖，或引用的 JDK 类、自有类、已打包依赖中的类缺失，构建会中止。第三方引用未打包的可选组件或缺少 JetBrains 注解时会告警。扫描详情见 `agent-local/target/jdeps-missing.txt`。
2. Apple 公证会检查 JAR 里的原生库。构建发现内嵌的 `.dylib` 或 `.jnilib` 时会列出 JAR 和库路径并停止。遇到这类错误，先核对本机是否使用该依赖。例如项目命令通过签名的 XPC 服务执行，本机模块排除了未使用的 Tree-sitter 解析器和仅面向 Intel 的 Netty DNS 原生库。必须使用的 SQLite 驱动则保留官方纯 Java 包，单独打包和签名 arm64 动态库。
3. `jpackage` 按 `jlink roots` 所列模块构建压缩运行时，连同 arm64 SQLite 动态库一起装入应用。输出的 `MODULES=` 列出最终模块，构建后也能在 `agent-local/target/donts-agent.app/Contents/runtime/Contents/Home/release` 复查。用户运行时无需另装 Java。
4. 脚本对临时构建做本地签名并启动它，向临时 SQLite 库写入故障现场，再冷启动核对命令和 Git 回执、已过期的批准、记忆设置及取消记录。缺少可恢复运行的审批应过期。已批准却没有结果的命令必须保持 `unknown`，不能重复执行。只有看到 `Built …/donts-agent.app`，本次构建才完成替换。

要复查已经生成的包，可直接执行下面的离线检查。`--verify-bundle` 接受启动器文件。看到 `Offline SQLite approvals, independent memory, cold restart and cancellation passed.` 表示这些恢复断言通过。该脚本构造中断记录，真实审批期间强杀进程的检查见下文。

```bash
python3 scripts/test_local_agent.py --verify-bundle agent-local/target/donts-agent.app/Contents/MacOS/donts-agent
```

#### 检查应用权限和签名

要从 [Flutter 测试进程](../../apps/flutter_client/README.md#验证本机交互)检查管道和待发恢复，请使用 `agent-local/target` 下的独立启动器。检查已嵌入应用的助手时，用签名宿主提供父进程沙箱和目录授权。两种入口分别验证客户端协议和应用权限。

```bash
python3 scripts/test_macos_shell.py
python3 scripts/test_macos_local_agent.py
```

[Shell 隔离脚本](../scripts/test_macos_shell.py)用确定的输入驱动实际客户端和 XPC 服务，检查脚本、管道、Git 只读、编译、退出码、超时与取消。要同时核对进程无法连接临时监听端口、无法读取相邻文件或敏感路径，命令结束后没有遗留后台进程。已安装受支持的签名 JDK 和 Node.js 时，加 `--runtimes` 验证临时项目内的工具链和下一次调用的权限隔离。

[签名宿主脚本](../scripts/test_macos_local_agent.py)使用一次性目录书签和临时签名的测试宿主。默认从刚生成的 `donts-agent.app` 嵌入助手，冷启动时不授予目录权限，检查新请求被拒，重新授权后核对目录身份。成功时输出 `Signed restart and grant release passed.`。要核对 Flutter Release 产物，在构建完成后执行以下命令。这里 `--app` 接收外层应用，脚本复制并保留内层 JVM 助手、Shell 客户端和 XPC 服务的签名。

```bash
python3 scripts/test_macos_local_agent.py --app ../apps/flutter_client/build/macos/Build/Products/Release/DontsApp.app
```

[macOS 构建流程](../../.github/workflows/build-flutter-macos.yml)使用 arm64 Corretto 25 构建随包 JVM，运行 Shell 隔离检查。Flutter Release 构建完成后，先用 `macos_agent.sh verify` 检查内嵌组件，再执行上面的 `--app` 命令。启用签名发布时，流程另用 Developer ID 签名并提交 Apple 公证，从 DMG 取回应用后再次验签和执行 `--app`。临时宿主通过只能说明所测权限与组件协作正常。公证和票据附加请查发布步骤，真实选目录界面需另行操作。参见[应用签名](../../apps/flutter_client/README.md#本机-agent-与-macos-构建)。

#### 真实模型与审批恢复

以下命令会调用付费模型。先启动 Docker，在 `backend/` 运行 `./mvnw -B -pl backend-app -am package -DskipTests` 和 `bash scripts/build-local-agent.sh`。本机付费场景使用独立的 Java 服务、PostgreSQL、Redis、对象存储和临时账号。测试只把供应商密钥交给隔离服务的模型设置接口。`openai` 和 `gemini` 默认分别使用 `gpt-6.2-sol` 和 `gemini-4-hydrogen`。用专用测试凭据，脚本优先读取进程环境中的 `OPENAI_API_KEY` 或 `GEMINI_API_KEY`，其次查找已有的 `backend/agent-model.env` 普通文件。不要将凭据写入命令行或报告。

```bash
python3 scripts/test_local_agent.py --provider openai --edits --features
python3 scripts/test_local_capabilities.py --provider gemini --capability delegation
python3 scripts/test_macos_local_agent.py --real openai --approval-restart
python3 scripts/test_macos_local_agent.py --real gemini --workers --interleave
python3 scripts/test_local_agent.py --provider openai --flutter
```

最后一条使用 Flutter 实际的账号目录、控制器与 HTTP 客户端。临时文件中的随机代号必须通过本机工具读取，重启后核对会话和模型版本，并确认没有新增云端会话。其他本机真实模型脚本用测试宿主复现同一条认证通道。

第一条直接运行随包启动器。脚本在临时项目生成随机代号，读取后重启、重发原操作，核对历史和用量。`--edits` 创建并修改 `answer.txt`，`--features` 检查项目搜索、内置技能与交互图表。可用 `--model` 指定模型，或加 `--shell` 只批准 `cat check.txt`。要验证应用内的命令权限，还需要签名宿主。

第二条让主任务一次派出三项只读分工。`first.txt`、`second.txt`、`third.txt` 各有一个随机代号。三项完成后，原任务用新的操作号接续一次。只有 `review.md` 尚不存在、预览里三个来源和代号完整且代号各出现一次并按序排列，脚本才批准 `write_file`。重启后重发原请求、重放旧决定，文件和会话都应保持不变。

如果没有收到写入申请，先看脚本打印的 `woke` 和 `readers`。`woke=true`、`readers=3`、`writes=0` 表示接续已发生、三项都读到了文件，主模型尚未提出写入。结合 `factsInAnswer` 区分是否已在回答中提到代号。诊断不记录代号、文件正文或模型回答。

第三条让签名宿主在 `cat evidence.txt >> receipt.txt && cat receipt.txt` 等待批准时强制结束 JVM。冷启动只能看到待审状态和可恢复标志，不能看到审批预览。重新授权同一目录并调用 `resume` 后，任务号、审批号、预览和用量都应与中断前一致。批准后文件只追加一行，重复决定返回 `approval_expired`。若冷启动仍显示等待审批，先确认有没有恢复原操作，避免另发一条新命令。

第四条测试同一会话中途插入新任务。原任务只读，三项分工分别循索引查来源编号。首答后发来的独立请求要新建 `memo.txt`。即使三个编号已经齐备，备忘录也应留在待审状态。批准后先显示备忘录的答复，再由原任务按只读权限汇总编号。重连后共五条消息，只有备忘录产生一次写入，汇总中不含备忘录的标记。

按要定位的问题选择以下参数。签名命令都可加 `--app`。`--workers`、`--history` 和 `--approval-restart` 互斥，也不能与 `--git`、`--runtimes`、`--capabilities` 或 `--mcp` 混用。

| 要检查的行为 | 独立启动器，在 `test_local_capabilities.py --provider openai` 后加 | 签名宿主，在 `test_macos_local_agent.py --real openai` 后加 |
| --- | --- | --- |
| 三项读取后审批写入 `review.md` | `--capability delegation` | `--workers` |
| 执行中强杀，重新授权后接着完成原任务 | 由签名宿主验证 | `--workers --interrupt` |
| 对第一项追加指令并重发，停止第三项，只汇总两份成功结果 | `--capability controls` | `--workers --controls` |
| 长会话中用到第一页以外的信息 | `--capability history` | `--history` |
| 同项目记忆召回、隔离、更正和遗忘 | `--capability memory` | `--capabilities` 会连同命令、三项分工和长会话一起运行 |
| 只读外部文档查询 | `--capability mcp` | `--mcp` 在命令检查后另用一个未授权项目的账号目录 |

长会话场景先写入 35 轮合成问答，最近一页 60 条消息里看不到首轮代号。真实模型压缩后关闭进程，重启再让模型回答代号，最后向前翻页核对全部原文和顺序。模型调用发生在摘要和追问阶段。

MCP 场景使用 `openai` 时查询 [Microsoft Learn](https://learn.microsoft.com/en-us/training/support/mcp) 的 Blob 存储文档，使用 `gemini` 时查询 [Cloudflare](https://developers.cloudflare.com/agents/model-context-protocol/mcp-servers-for-cloudflare/) 的 Durable Objects 文档。脚本分别核准发现目录和实际查询，检查两张回执、返回的文档域名、重启后重放和改投拒绝。外部文档服务不接收模型凭据。若需要由 Cloudflare `1.1.1.1` 解析该公开 MCP 域名，可在这两种 MCP 命令后加 `--public-dns`。日常回归可先用 `LocalMcpTest` 和 `LocalConversationTest` 验证回环服务及模型替身。

单独执行 `python3 scripts/test_macos_local_agent.py --real openai` 时，脚本只批准 `/bin/sh verify.sh && cat result.txt`，核对相邻文件和隐藏项不可读、命令结果及重启历史。加 `--git` 会再批准临时仓库的只读 `git diff -- note.md`。加 `--runtimes` 会再逐条审批 `javac Sample.java && java Sample` 和 `node --test sample.test.js`，需要应用可识别的签名工具链。

### Agent 端到端与专项场景（`test_agent.py`）

#### 用可控模型复现会话问题

先在仓库根目录运行 `corepack pnpm --filter @dontsapp/blog build`，确认 Docker、JDK 25 和 Playwright 的 Chromium 可用。再到 `backend/` 按需选择一条命令。第一条从仓库根目录也可用 `corepack pnpm test:agent` 启动。

```bash
python3 scripts/test_agent.py --client-root ..
python3 scripts/test_agent.py --client-root .. --scenario delegation
```

默认场景 `experience` 依次运行 `delivery`、`queue`、`conversation` 和 `model-settings`。第一项运行 JDBC 集成并打包，四项使用同一份 JAR，分别创建隔离环境。检查 `.local/agent-tests/<run-id>/experience-report.json` 中的 `passed`，再沿 `scenarios` 的 `runId` 查找各项日志。四个 `jarSha256` 应相同。要复现分工问题，请单独运行第二条命令。

[分工场景](../scripts/acceptance/agent/delegation.py)让两项后台读取同时进行。用户能先看到受理答复，再看到一次包含两份回执的汇总。Chromium 展开两项详情并重新加载，检查回执和任务归属。HTTP 还会用另一个账号访问详情、追加指令，预期都返回 `404`。同一指令重发只执行一次，改投其他内容返回 `409`。只停止一项时，成功的另一项仍能触发汇总。全部停止后，迟到的结果不能唤醒主任务。单场景报告在本次目录的 `report.json`，`syntheticModel` 表示模型由脚本控制。

#### 用真实模型验证三项读取和一次保存

下面的命令会产生模型费用。`--scenario real-core` 与 `--real-provider` 必须同时指定。可将 `openai` 换为 `gemini`，模型、官方端点和凭据来源与[本机实测](#真实模型与审批恢复)相同。

```bash
python3 scripts/test_agent.py --scenario real-core --real-provider openai
```

[云端实测](../scripts/acceptance/agent/real_core.py)在隔离的 Java 服务创建测试账号，检查跨对话记忆召回、删除、后台分工与 MCP。MCP 使用本机回环服务，目录探测不执行查询。批准访问后应查询一次、写入零次，撤销后没有有效授权。要实测公开文档服务，选本机 `--capability mcp`。云端这条命令不检查浏览器。

单独验证自动压缩和审批断点恢复时，在 macOS 上准备好 Docker、JDK 25 和真实模型凭据，在 `backend/` 运行以下命令。测试会产生模型费用。

```bash
./mvnw -B -pl backend-app -am package -DskipTests
bash scripts/build-local-agent.sh
python3 scripts/test_agent.py --scenario real-core --real-provider gemini --real-context --skip-jdbc --skip-browser
```

[双端验收](../scripts/acceptance/agent/real_context.py)为隔离账号设置 22,000 token 窗口和 4,096 token 输出上限。云端和本机分别沿五份测试档案找到随机回执，等待写入批准时强制停止对应进程。重启后检查原审批与请求账本未变，批准后核对写入内容、最终回答、压缩记录和全部模型请求结算。云端重复提交同一批准还应返回相同回执。测试目录的 `report.json` 记录模型、压缩次数、请求次数与审批恢复结果。

只查分工时，在基础命令后追加以下四个参数之一，跳过记忆和 MCP。前三种都要求同一批分工只接续一次，批准后只保存一篇文章。

| 参数 | 触发时机和检查点 |
| --- | --- |
| `--real-delegation-only` | 用户只发一条消息，三项只读分工分别核对青梅采摘、装箱和冷藏记录。首答后原任务自动拟稿，预览含三个随机回执编号。批准前没有新增文章。按提案摘要确认并重发同一决定，检查回执相同、正文与预览完全一致 |
| `--real-delegation-restart` | 首答已交付、分工仍有在途模型请求时，强制结束隔离的 Java 服务。用原库重启后核对分工身份和预算周期。只有强杀时已在途的请求可以缺少用量回执，缺失数记在 `missingOnInterrupt` |
| `--real-delegation-interleave` | 分工执行中插入独立问题。等原任务接续并提出写入后，在等待审批时强制结束隔离服务。用原库恢复，核对审批号、提案摘要和用量，再重复确认 |
| `--real-delegation-controls` | 给第一项追加复核码并重发同一指令，停止第三项。汇总只有两份成功回执，复核码只出现在指定分工和汇总中。已结束的分工拒绝新指令 |

在 `report.json` 中先确认 `model`、`jarSha256`、`realModel` 和本次 `cases`，成功时总的 `passed` 为 `true`。如果读到了三个编号却没有新文章，先看任务是否仍在 `waiting_confirmation`，再核对写入提案、确认回执和正文。首答与读取完成都不能证明文章已经保存。

#### 按工具、交付和会话定位

改动工具发现时，用 `ToolSearchTest` 检查名称、中文用途和可见范围，用 `AgentHybridMemoryAcceptanceIT` 验证真实 pgvector 计算与候选隔离。后者使用本地可控的 Embedding 响应。

改动[沙箱的工具参数和输入材料](features/agent-prompts.md#在同一轮任务中使用工具和代码)时，用 `PromptSnapshotHarnessTest` 检查模型看到的命令参数和清单提示，用 `SandboxWorkspaceEvolutionTest` 核对初始附件与增量材料在清单中的路径和实际文件。

要对比 Prompt、模型或工具变化，运行 `python3 scripts/test_agent.py --scenario behavior`。参见[行为评测场景、基线与真实模型选项](features/agent-behavior.md)。

改提示词、工具参数或审批恢复时，先运行 `AgentBehaviorTest`、`DocumentToolContractTest` 和 `SystemToolsAndProposalsTest`，再从 `backend/` 执行下面的命令。

```bash
python3 scripts/test_agent.py --client-root "$(cd .. && pwd)" --scenario delivery
```

| 场景 | 核对的行为 |
| --- | --- |
| 讨论 README.md、Node.js 或翻译一条保存指令 | 一次回答，不产生写入或下载任务 |
| 指定了编辑目标，模型声称已保存但缺少回执 | 补核一次，仍缺证据时阻塞任务，丢弃未经核实的答复 |
| 只读任务和中途收紧权限 | 查询参数不包含写动作和专属字段，越权调用被拒，旧提案无法生效 |
| 修改两篇笔记，中途补充要求 | 第一篇沿用已核验回执，第二篇需重新提案，两篇各只增加一个版本 |
| 改标题并发布报告 | 普通对话和显式清单各跑一次，核对文章版本、报告正文、下载摘要和调用次数 |
| 仅改文章标题 | 错误参数先被拒绝。同一提案重复确认只产生一个新版本，正文不变，恢复后的[编辑摘要](features/agent-prompts.md#怎么知道编辑有没有改对)不重复发送正文。先收到 `approval`，再收到完成任务的 `result` |
| 免审批删除指定文字 | 缺少 `newText` 不落库，显式传空字符串才删除。保留原段落 ID，同时核对模型实际收到的修改前后文本 |

该场景使用真实 HTTP、数据库与 SSE。模型响应由脚本提供，沙箱使用本地测试实现。文件经过发布和鉴权下载，校验实际内容与 SHA-256。`report.json` 除任务状态、模型请求次数、工具次数和事件顺序外，还按普通、只读、只读加载收集箱后、沙箱四种状态记录模型输入。

| 字段 | 如何解读 |
| --- | --- |
| `toolDefinitionBytes` | 首个带工具请求中每个 `function` 对象的 UTF-8 紧凑 JSON 字节数及总和，不含外层封装 |
| `toolDefinitionSha256` | 首个带工具请求的整个 `tools` 数组按原字段顺序重新编码为紧凑 JSON 后计算的指纹。相同配置、相同构建分两次启动，比较同一权限和加载状态下的指纹可发现顺序漂移 |
| `messageContentBytes` | 首个带工具请求中各条消息的角色和正文 UTF-8 字节数，按消息顺序记录 |

脚本要求权限和加载状态不变时各次请求的工具指纹相同，覆盖读取、编辑、审批恢复和发布。只读任务加载收集箱后，`readonly+capture` 比 `readonly` 多出一份查询定义。脚本会尝试创建卡片，检查服务端拒绝写入。这些指标不保留请求正文。字节数和指纹无法说明模型是否选对工具或命中缓存，实际 token 用量见[行为评测](features/agent-behavior.md)。

`--scenario memory` 验证跨会话保存、修正、撤回和召回。账号关闭个人记忆后，模型看不到 `memory`，读写请求均不应触发工具调用。`--scenario memory-consolidation` 另外检查后台任务。用户原话和回复摘录分开传入，只有原话可作为偏好证据。前台工具已成功修改记忆时，后台领取任务后直接结束，不再发起模型分析。

例如，排查“点击停止后还能看到回答吗”，可运行 `python3 scripts/test_agent.py --scenario conversation`。脚本在工具参数尚未接收完整时检查桌面和窄屏页面。然后在两条独立会话中分别停止正在输出的回答和只发出工具参数的请求。后者上游仍在等待，页面应能结束停止流程。刷新后核对保留的文字、空回答提示和执行详情中的模型。脚本也验证执行记录、状态查询、取消和进程重启后的恢复。若只想验证停止后的下一条排队消息能否编辑或撤回，选择 `queue`。

运行 `python3 scripts/test_agent.py --help` 查看完整列表。遇到以下情况，按需要收窄范围。

- 单场景可用 `--skip-browser` 跳过浏览器。只有已验证当前代码对应的 `backend-app/target/donts-backend.jar` 时才用 `--skip-jdbc`。脚本会复制该 JAR 到本次目录，跳过 Maven 测试和打包，仍为本次 HTTP 启动隔离服务。`experience` 不接受这两个参数，`performance` 不接受 `--skip-jdbc`。`--skip-format-check` 只跳过 Spotless。
- `--api-style` 只接受 `responses`。合成推理响应可用 `--reasoning-fixture summary-only` 或 `--reasoning-fixture encrypted`，`--scenario gemini-stream` 可复现 Gemini 断流与截断。以上场景均不需要模型密钥。
- `--scenario github-mcp --skip-browser` 会经 GitHub 官方 MCP 在指定仓库创建、读取并关闭测试 Issue。只在已获准的测试仓库执行，事先通过私有环境注入 `TEST_GITHUB_MCP_REPOSITORY` 和 `TEST_GITHUB_MCP_TOKEN`。

### 沙箱、迁移、联网与性能专项

#### E2B 沙箱

从 `backend/` 执行。若只改动了权限或归档，先运行第一条，使用专用数据库和对象存储。第二条还要提前执行 `./mvnw verify` 生成当前代码对应的 JAR，模型和沙箱都由本机提供测试响应。

```bash
python3 scripts/test_agent_sandbox.py --database-only --test-class SandboxSafetyPersistenceTest
python3 scripts/test_agent_sandbox.py --client-root ..
```

要验证远端执行，准备[沙箱专用配置](features/agent-sandbox.md)，把私有文件路径放入 `DONTS_AGENT_ACCEPTANCE_ENV_FILE`。以下命令只验证真实 E2B SDK，需要 `TEST_E2B_API_KEY` 和 `TEST_E2B_TEMPLATE_ID`，会使用远端资源。

```bash
python3 scripts/test_agent_sandbox.py --runtime-only --real-e2b --env-file "$DONTS_AGENT_ACCEPTANCE_ENV_FILE"
```

去掉 `--runtime-only` 可验证完整沙箱流程，需预先构建当前 JAR，配置中还需要沙箱状态加密密钥。要加入模型实测，需同时使用 `--real-e2b --real-model` 并配置测试模型。`--scenario mysql` 和 `--scenario document-workflows` 还要求 `--model-supports-vision`、浏览器和 `--runs 1` 至 `--runs 3`。后者须提供 `TEST_TAVILY_API_KEY`，可以重复传入 `--workflow-case` 指定用例。示例见[跨端验收矩阵](../../docs/testing-and-environments.md#专项与跨端验收矩阵)。

完整流程的证据在 `.local/sandbox-tests/<run-id>/`。检查业务报告后，再看 `remote-cleanup.json`。只有 `verified` 为 `true` 且 `forced` 为零，才能确认产品自行清理了远端资源。

#### 其他专项

- `python3 scripts/test_rich_content.py --test-class SchemaBaselineAcceptanceIT` 验证空库 V1 幂等、增量迁移与非空未管理 schema 拒绝。换成 `AgentUxMigrationIT` 检查消息引用、阅读证据与定时任务迁移，换成 `ModelProfilesPersistenceTest` 检查模型配置版本隔离与密文存储。
- `python3 scripts/test_tavily.py` 用隔离 PostgreSQL 验收持久化。加 `--live --agent-env "$DONTS_AGENT_ACCEPTANCE_ENV_FILE"` 会用指定私有配置中的 `TEST_TAVILY_API_KEY` 调用[四类 Tavily 接口](features/tavily.md)。
- `python3 scripts/test_agent.py --scenario performance` 默认运行 `legacy`。要对比流式微批，在下列命令中分别使用两个从未创建的输出目录。对照 `run.json` 的构建摘要、负载和数据库指标，单次样本只作回归参考。

```bash
python3 scripts/agent_performance_acceptance.py --mode legacy --output .local/agent-tests/measure-legacy
python3 scripts/agent_performance_acceptance.py --mode batched --output .local/agent-tests/measure-batched
```

- **手动产物冒烟（`smoke_jar.py`）**：在显式提供专用 PostgreSQL / Redis（及可选 S3）环境后校验打包 JAR 的 `/health/ready`、`/health/liveness` 与 `/env` 隐藏，不可指向日常或生产库，不能替代业务验收。

## 隔离纪律与报告边界

1. 云端数据库验收从空 PostgreSQL 执行正式 `V1__initial_schema.sql` 基线及后续增量迁移，不使用 H2，不读取日常 `.env` 或开发 Compose 连接。子进程按白名单继承系统变量，应用加载 `classpath:/application.yaml`。
2. **仅清理自有资源**：测试与脚本按本次专属标签回收自己创建的进程、容器、网络与临时凭据，不删除已有数据库/卷，不停止归属不明的容器，不重启 Docker Desktop。
3. **测试临时目录隔离**：直接创建的 AgentScope Harness 测试使用 JUnit `@TempDir`，仓库下忽略的 `.agentscope/` 与 `.local/` 互不混删。
4. **真实报告与未覆盖边界**：Maven 报告位于各模块 `target/surefire-reports` 与 `backend-app/target/failsafe-reports`；运行日志位于 `backend-app/target/backend-http.log` 等文件。报告交付须如实区分快速单测、合成模型联调、真实第三方服务（模型/E2B/Tavily/MCP）实测与未覆盖项；本地 Chromium 结果不能冒充物理中文输入法、原生 macOS/Android 真机或生产公网部署验收。
