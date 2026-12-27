# 依赖与官方资料

[首页](../../README.md) / [后端文档](README.md) / 入门与工程约定

> [!NOTE]
> 本文记录 `backend/` 实际接入的核心依赖、版本来源（以 [backend/pom.xml](../pom.xml) 与 Spring Boot `4.1.2` BOM 为准）、官方资料入口及关键适配边界。`dependencyManagement` 中的版本登记仅表示候选约束，不代表已接入生产代码。

## 查阅顺序

1. 从 [backend/pom.xml](../pom.xml) 的版本属性、Spring Boot BOM 与 `./mvnw dependency:tree` 核实实际生效版本。
2. 查阅对应版本的官方文档、Javadoc、Release Notes 与源码（必要时直接检视 Maven Central `-sources.jar`）。
3. 核对本仓库的配置、调用位置与自动化测试；没有实际使用位置就不标注为已接入。
4. 新增或升级依赖后运行受影响测试及必要集成验收，并同步更新本文与相关 ADR。

## 运行与测试基线

| 组件 | 版本来源 / 状态 | 官方资料 | 仓库入口与边界 |
| --- | --- | --- | --- |
| Java `25` | `java.version` / 已使用 | [Java 25 API](https://docs.oracle.com/en/java/javase/25/docs/api/) | Enforcer 约束 `[25,26)`，不启用 preview 特性 |
| Maven `3.9.16` | `.mvn/wrapper/maven-wrapper.properties` / 已使用 | [Wrapper](https://maven.apache.org/tools/wrapper/)、[Settings](https://maven.apache.org/settings.html) | [pom.xml](../pom.xml)、腾讯云优先的 [.mvn/settings.xml](../.mvn/settings.xml) |
| Spring Boot `4.1.2` | parent / 已使用 | [Boot 4.1 文档](https://docs.spring.io/spring-boot/4.1/index.html) | [DontsBackendApplication](../backend-app/src/main/java/com/donts/backend/DontsBackendApplication.java) |
| Spring MVC、Actuator | Boot BOM / 已使用 | [Spring 文档](https://docs.spring.io/spring-framework/reference/)、[Actuator](https://docs.spring.io/spring-boot/reference/actuator/index.html) | [application.yaml](../backend-app/src/main/resources/application.yaml)、[ProtocolErrorsTest](../backend-app/src/test/java/com/donts/backend/http/ProtocolErrorsTest.java)、[BackendHttpIT](../backend-app/src/test/java/com/donts/backend/integration/BackendHttpIT.java) |
| Thymeleaf | Boot BOM / `blog` 已使用 | [官方模板与转义说明](https://www.thymeleaf.org/doc/tutorials/3.1/usingthymeleaf) | [blog/pom.xml](../blog/pom.xml)、[page.html](../blog/src/main/resources/templates/blog/page.html)；模板字段默认转义，缓存默认启用 |
| Jackson 3 | Boot BOM / `common` 与 HTTP 共用 | [Jackson 官方仓库](https://github.com/FasterXML/jackson-databind) | `common.json.JsonUtils` 持有单一不可变 `JsonMapper`，`backend-app` 注册同一 HTTP Bean，领域无 Jackson 依赖 |
| SLF4J、Logback | Boot BOM / 已使用 | [SLF4J](https://www.slf4j.org/manual.html)、[Logback](https://logback.qos.ch/manual/) | 统一参数化日志；[ApiErrors](../backend-app/src/main/java/com/donts/backend/http/ApiErrors.java)、[BackendConfiguration](../backend-app/src/main/java/com/donts/backend/configuration/BackendConfiguration.java) |
| JUnit Jupiter、AssertJ、Mockito | Boot BOM / 测试 | [JUnit](https://docs.junit.org/current/user-guide/)、[AssertJ](https://assertj.github.io/doc/)、[Mockito](https://javadoc.io/doc/org.mockito/mockito-core) | 各模块 `src/test/java` |
| Awaitility | Boot BOM / 测试 | [官方使用指南](https://github.com/awaitility/awaitility/wiki/Usage) | [BackendTestSupport](../backend-app/src/test/java/com/donts/backend/integration/BackendTestSupport.java) 与收集后台异步条件等待 |
| Testcontainers `2.0.5` | `testcontainers.version` / 测试 | [PostgreSQL 模块](https://java.testcontainers.org/modules/databases/postgres/) | [BackendHttpIT](../backend-app/src/test/java/com/donts/backend/integration/BackendHttpIT.java)、[ContainerStartupIT](../backend-app/src/test/java/com/donts/backend/integration/ContainerStartupIT.java) |
| PostgreSQL JDBC、Flyway | Boot BOM / 已使用 | [PG JDBC](https://jdbc.postgresql.org/documentation/)、[Flyway](https://documentation.red-gate.com/flyway) | 2026-12-06 归并后的单文件 [V1 初始 schema](../backend-app/src/main/resources/db/migration/V1__initial_schema.sql)（后续变更从 `V2` 起增量追加） |
| PostgreSQL `17.6` | Compose 与 Testcontainers / 已使用 | [PostgreSQL 17](https://www.postgresql.org/docs/17/) | `postgres:17.6-alpine`；账号、文档 JSONB、历史、收集、博客与 Agent 状态 |
| Redis `7.4.2`、Redisson `4.8.0` | Compose 与 `redisson.version` / 已使用 | [Redis](https://redis.io/docs/latest/)、[Redisson](https://redisson.pro/docs/) | `redis:7.4.2-alpine`；会话、OVERALL 限流与博客有界 HTML 缓存；[compose.dev.yaml](../compose.dev.yaml) |
| SeaweedFS `4.52` | Compose 与测试 / 已使用 | [官方仓库](https://github.com/seaweedfs/seaweedfs) | `chrislusf/seaweedfs:4.52`；开发与验收用私有 S3 兼容服务 |
| AWS SDK for Java v2 `2.57.4` | `aws-sdk.version` BOM / `asset` 已使用 | [官方文档](https://docs.aws.amazon.com/sdk-for-java/latest/developer-guide/home.html) | `s3` + `url-connection-client`；`S3Presigner` 短时条件直传、path-style、显式凭据、单次尝试；样例见 [S3DirectUploadStorage](../asset/src/main/java/com/donts/backend/asset/infrastructure/storage/S3DirectUploadStorage.java) |
| ArchUnit `1.5.1` | `archunit.version` / 测试 | [用户指南](https://www.archunit.org/userguide/html/000_Index.html) | [ArchitectureTest](../backend-app/src/test/java/com/donts/backend/bootstrap/ArchitectureTest.java) 及 `bootstrap/` 守卫测试 |
| Checkstyle `13.5.0` / Maven 插件 `3.6.0` | 插件固定 / `validate` 强制 | [单文件行数](https://checkstyle.org/checks/sizes/filelength.html)、[圈复杂度](https://checkstyle.org/checks/metrics/cyclomaticcomplexity.html)、[重复字符串](https://checkstyle.org/checks/coding/multiplestringliterals.html) | [checkstyle.xml](../config/checkstyle.xml) 与 [checkstyle-agent.xml](../config/checkstyle-agent.xml) |
| Spotless `3.11.0` | `spotless.version` / `validate` 强制 | [Maven 文档](https://github.com/diffplug/spotless/tree/main/plugin-maven) | `google-java-format 1.30.0` + Markdown/YAML 去尾随空格与末尾换行 |

## 业务组件与基础工具

| 组件 | 版本与状态 | 官方资料 | 使用边界 |
| --- | --- | --- | --- |
| MyBatis-Plus `3.5.18` | 已使用，`mybatis-plus.version` | [Boot 集成](https://baomidou.com/getting-started/)、[持久层接口](https://baomidou.com/guides/data-interface/) | Boot 4 Starter；普通 CRUD 复用 `BaseMapper`（如 [AccountMapper](../identity/src/main/java/com/donts/backend/identity/infrastructure/persistence/AccountMapper.java)），JSONB 与修订 CAS 使用显式 SQL（如 [DocumentMapper](../knowledge/src/main/java/com/donts/backend/knowledge/infrastructure/persistence/document/DocumentMapper.java)） |
| Sa-Token `1.46.0` | 已使用，`sa-token.version` | [Boot 集成](https://sa-token.com/start/example.html)、[官方仓库](https://github.com/dromara/Sa-Token) | Boot 4 Starter + `sa-token-redisson` + `sa-token-jackson3`；[SaTokenSessions](../identity/src/main/java/com/donts/backend/identity/infrastructure/session/SaTokenSessions.java)，不透明 Bearer 30 天滑动续期（`X-Session-Expires-At`），不采用 JWT |
| Spring Security Crypto | Boot BOM / 已使用 | [密码存储](https://docs.spring.io/spring-security/reference/features/authentication/password-storage.html) | 仅使用 BCrypt cost 12 密码编码，不引入 Spring Security Web 过滤器链 |
| Lombok | Boot BOM / 已使用 | [官方文档](https://projectlombok.org/) | 各模块显式声明 `provided`，父 POM 配置 compiler 注解处理器；用于 `@RequiredArgsConstructor`、`@Getter`/`@Setter`、`@Slf4j` 及长参数 DTO `@Builder` |
| AgentScope Java `2.1.0-beta2` | `agentscope.version`，预发布版 | [Java 文档](https://java.agentscope.io/)、[该版本发布说明](https://github.com/agentscope-ai/agentscope-java/releases/tag/v2.1.0-beta2) | `agent-core` 共享 Harness、Durable 适配器、模型和后台分工。云端与本机分别装配 PostgreSQL 与 SQLite 后端，E2B 只在云端启用 |
| SQLite JDBC `3.53.4.0` | Spring Boot BOM 的 `sqlite-jdbc.version` | [Xerial SQLite JDBC](https://github.com/xerial/sqlite-jdbc) | [桌面 POM](../agent-local/pom.xml)使用官方 `without-natives` 驱动，构建时从同版 `natives-all` 提取 macOS arm64 动态库，随助手签名 |
| Google GenAI `2.6.0` | `agent-core` 使用，`google-genai.version` | [Maven 源码](https://repo.maven.apache.org/maven2/com/google/genai/google-genai/2.6.0/google-genai-2.6.0-sources.jar) | Gemini 原生传输与 `ClientOptions.customHttpClient` 出站代理注入 |
| OpenTelemetry SDK / OTLP `1.68.0` | `opentelemetry.version` | [OTel Java](https://opentelemetry.io/docs/languages/java/)、[Langfuse OTel](https://langfuse.com/integrations/native/opentelemetry) | `agent-core` 使用追踪 API。云端 `agent` 通过 Spring 管理独立 SDK，以 `BatchSpanProcessor` 和 JDK HTTP 发送器异步导出至 Langfuse，排除 OkHttp 发送器 |
| CommonMark `0.32.0` | `knowledge` / `agent` 已使用，`commonmark.version` | [官方源码](https://github.com/commonmark/commonmark-java/tree/commonmark-parent-0.32.0)、[Javadoc](https://javadoc.io/doc/org.commonmark/commonmark/0.32.0/) | `commonmark` + `gfm-strikethrough` + `gfm-tables` + `task-list-items`；受解析预算与 AST 领域预算约束，不执行 HTML 或请求 URL |
| jsoup `1.24.1` | `knowledge` / `capture` / `blog` / `agent` 已使用，`jsoup.version` | [官方文档](https://jsoup.org/)、[版本说明](https://jsoup.org/news/release-1.24.1) | HTML 导入解析、网页主文抽取与博客隔离作品构建，服务端不执行脚本或自动下载远端图片 |
| Apache HttpClient `5.6.5` | `common` / `capture` / `agent` 已使用，`httpclient5.version` | [官方文档](https://hc.apache.org/httpcomponents-client-5.6.x/) | 受控出站传输：每跳验证全部 DNS 并钉住实际连接 IP，关闭默认重定向、Cookie 与自动重试，具全程 deadline |
| Commons Compress `1.28.0` | `knowledge` / `agent` 已使用，`commons-compress.version` | [文档与 Javadoc](https://commons.apache.org/proper/commons-compress/) | 工作区 ZIP 导入导出与技能/沙箱有界归档校验，路径穿越与解压预算由应用限制 |
| Commons Lang `3.21.0` | 已使用，`commons-lang3.version` | [Lang](https://commons.apache.org/proper/commons-lang/) | `identity`、`asset`、`knowledge`、`capture`、`blog`、`agent-core`、`agent-local`、`agent` 和 `backend-app` 直接声明。用于 `StringUtils`、`ExceptionUtils` |
| Commons IO `2.22.0` | 已使用，`commons-io.version` | [IO](https://commons.apache.org/proper/commons-io/) | `knowledge`、`agent-core`、`agent-local` 和 `agent` 直接声明。用于路径与流处理 |
| Guava `33.8.0-jre` | 已使用，`guava.version` | [Guava](https://github.com/google/guava/wiki) | `identity`、`knowledge`、`blog`、`agent-core`、`agent-local` 和 `agent` 直接声明。用于 `Utf8.encodedLength` 与集合处理 |
| Caffeine `3.2.4` | `agent` 已使用，Boot BOM 管理 | [Caffeine](https://github.com/ben-manes/caffeine/wiki) | 直接声明于 `agent`；用于 `PinnedSkillUrlFetcher` 远程归档有界权重/TTL 本地缓存 |
| Commons Text / Codec、MapStruct、WireMock | 规划候选（未引入） | [MapStruct](https://mapstruct.org/documentation/)、[WireMock](https://wiremock.org/docs/) | 出现明确需求时再评估引入 |

## 模块依赖分布与边界

- `common` 仅承载 `common.error`（禁止依赖 Jackson/Spring/第三方工具库）、共用 DTO、`JsonUtils` 与 `common.net` 代理策略；`identity` 承载认证、Redisson/Sa-Token 会话、限流与账号偏好（直接依赖 `commons-lang3`、`guava`）；`asset` 承载私有附件元数据与 AWS SDK v2 S3 适配（直接依赖 `commons-lang3`；预签名与 CORS 见 [S3直传端点与CORS](operations.md#s3直传端点与cors)）。
- `knowledge` 承载正文、历史、页面树、标签与导入导出（使用 CommonMark、jsoup、Commons Compress、`commons-lang3`、`commons-io`、`guava`）；`capture` 使用 jsoup、Apache HttpClient 5 与 `commons-lang3` 承载收集箱与网页抓取；`blog` 使用 Thymeleaf、jsoup、Redisson、`commons-lang3` 与 `guava` 承载公开渲染与有界缓存。
- [agent-core](../agent-core/pom.xml) 是共用的 Java 执行库，仓库内只依赖 `common`。其生产代码无需 Spring、MyBatis 或指定数据库。云端 [agent](../agent/pom.xml) 连接 PostgreSQL、E2B 并导出 OTLP。本机 [agent-local](../agent-local/pom.xml) 连接 SQLite 并访问授权的项目目录。`backend-app` 组装 Web、Actuator、PostgreSQL JDBC 与 Flyway。
- OpenAPI 是静态文件，不引入 springdoc 运行依赖。
- Redis 会话、登录限流（`RRateLimiter` OVERALL：每账号 10 次/60 秒、每直接来源地址 60 次/60 秒，空闲 5 分钟清理）与健康探测共用单一 `RedissonClient`，不引入 Jedis、Lettuce 或 `RedisTemplate`。

## AgentScope 与模型传输

[父 POM](../pom.xml) 固定 AgentScope Java `2.1.0-beta2`。这是预发布版。升级时要实测运行中断、审批恢复、后台分工完成后接续与写操作防重放。框架直接使用 Maven Central 工件，未替换其类或 JAR。AgentScope、OpenAI 和 MCP 的 Jackson 2 类型封装在 Agent 适配层内，产品 HTTP 与 JSONB 使用 Jackson 3。

[AgentRuntime](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/AgentRuntime.java) 统一装配模型与工具循环。两端共享 `agentscope-harness` 和 `agentscope-durable-adapter-harness-agentscope`。[主回合适配器](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/durable/MainTurnHarness.java)接入 `HarnessAdapter`，[MainTurn](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/durable/MainTurn.java) 在当前框架租约内管理检查点和收尾。云端需要在 PostgreSQL 中关联业务运行，使用框架按租约生成的 `plannedRunId`。本机直接按任务与操作号关联回执。[后台分工](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/superagent/SuperAgentRouter.java)通过 `AgentScopeAdapter.forHarness` 注册只读 `AsyncSubagent`，由官方 Job 处理后续执行、追加、停止与完成通知。

`agentscope-extensions-durable-jdbc` 在 `agent-core` 仅用于测试。运行时由[云端](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/durable/cloud/CloudRuntimeConfiguration.java)和[本机](../agent-local/src/main/java/com/donts/backend/agent/local/LocalState.java)分别装配 `PostgresBackend` 与 `LocalBackend`。`DurableRuntime` 管理调度、运行租约和检查点。宿主保留身份、授权、预算和业务回执。见[后台调度与恢复](agent-runtime.md#后台调度租约并发与数据库事务)。

供应商 SDK 只进入 `agent`，升级时要用两端的实际请求验证协议和回执。升级共享依赖或 JDBC 驱动后，要在 Apple Silicon Mac 上重跑[随包 JVM 构建](testing.md#本机-agent-与随包-jvm)。[模块分析脚本](../scripts/local_modules.py)核对实际 JAR 与清单，拒绝包含 OpenAI、Google GenAI 或 AgentScope 供应商适配器的客户端，并用 `jdeps` 计算 `jlink` 的根模块。若编译通过但离线启动失败，先对照 `agent-local/target/jdeps-missing.txt`、构建日志的 `MODULES=` 和对应架构的 SQLite 动态库。

- [AgentModelFactory](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/model/provider/AgentModelFactory.java) 按宿主提供的配置装配模型。[SelectedTaskModel](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/model/SelectedTaskModel.java) 在请求前绑定模型版本与额度，并筛选可重放的历史消息。
- **OpenAI Responses** 使用 `agentscope-extensions-model-openai-official` 传递的 `com.openai:openai-java:4.116.0`。`OpenAIResponsesChatModel` 的请求固定 `store=false`，不传 `previous_response_id`。超时由 `GenerateOptions.executionConfig.timeout` 指定。无法核实用量时保留输出预留并标明来源。可核对[扩展 POM](https://repo.maven.apache.org/maven2/io/agentscope/agentscope-extensions-model-openai-official/2.1.0-beta2/agentscope-extensions-model-openai-official-2.1.0-beta2.pom)和[接入决策](decisions/0014-responses-controlled-client.md)。
- **Gemini** 使用 `agentscope-extensions-model-gemini` 和 `com.google.genai:google-genai:2.6.0`。[GeminiRequestModel](../agent/src/main/java/com/donts/backend/agent/infrastructure/engine/model/provider/GeminiRequestModel.java) 依据模型能力选择思考强度或预算，支持思考且预算非零时才按设置请求摘要。`GeminiVisualFormatter` 处理系统指令、图片与工具回执。SDK 通过 `ClientOptions.customHttpClient` 使用受控传输，单次请求只尝试一次。任务层为允许重试的请求分配新的 `requestId`。工具调用沿用框架对 [thought signatures](https://ai.google.dev/gemini-api/docs/thought-signatures) 的处理。

## 记忆、MCP 与 Tavily 适配

- [记忆工具协议](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/memory/MemoryToolProtocol.java)由两端共享。云端使用 PostgreSQL 持久化个人偏好与情景记忆。本机用账号 SQLite 库管理偏好，召回时检查项目范围。详见[分层记忆设计](../../docs/designs/agent-layered-memory.md)。
- 两端的 MCP 请求共用[目标地址校验](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/mcp/transport/McpEndpointPolicy.java)和[有界 HTTP 传输](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/mcp/transport/BoundedMcpHttpClient.java)。本机 [McpReadClient](../agent-local/src/main/java/com/donts/backend/agent/local/mcp/McpReadClient.java) 只用 Streamable HTTP，发现工具与执行只读查询分别审批。详见[本机 MCP](designs/agent-core.md#本机-mcp)。
- 云端 MCP 使用 AgentScope 的 `McpAsyncClientWrapper` 和 [MCP Java SDK `2.2.0`](https://repo.maven.apache.org/maven2/io/modelcontextprotocol/sdk/mcp-core/2.2.0/mcp-core-2.2.0-sources.jar)。[McpGateway](../agent/src/main/java/com/donts/backend/agent/infrastructure/mcp/McpGateway.java) 支持 Streamable HTTP 和 SSE，按需分页发现工具。`BoundedMcpHttpClient` 通过 Apache HttpClient `5.6.5` 校验 DNS、固定连接地址并应用账号代理。Streamable HTTP 可协商 `2025-03-26`、`2025-06-18` 或 `2025-11-25`。本地验收模拟服务使用 `2025-06-18`，仅返回 `2024-11-05` 会在初始化时失败。业务调用通过 `tool_search` 和 `mcp_call` 进入[外部操作审批与回执](agent-runtime.md#经审批的外部服务操作)。
- **Tavily 联网工具**：直接使用 Java 25 的 `java.net.http.HttpClient`（不新增第三方 SDK），支持走账号出站代理 `/proxy`，响应经 `JsonUtils` 解析为 JDK 值，收敛为 `web_search` 与 `web_fetch` 两个原语工具，详见 [Tavily 联网工具](features/tavily.md)。

## E2B 远端沙箱与作品渲染

云端 `agent` 使用 [agentscope-extensions-sandbox-e2b](https://repo.maven.apache.org/maven2/io/agentscope/agentscope-extensions-sandbox-e2b/2.1.0-beta2/agentscope-extensions-sandbox-e2b-2.1.0-beta2-sources.jar)。当前版本的 `E2bSandboxClient.delete(Sandbox)` 会调用 `shutdown()`。产品释放账号槽位前，[E2bControlClient](../agent/src/main/java/com/donts/backend/agent/infrastructure/sandbox/e2b/E2bControlClient.java) 按原 `sandboxId` 或创建操作标签核实实例，发送 `DELETE` 并确认 `GET` 返回 `404`。

- **无宿主浏览器依赖**：Java 业务 JAR 不包含 Playwright、Chromium 或前端图表渲染包，也不在业务宿主机启动浏览器或容器渲染进程。Mermaid / draw.io / HTML 离线渲染（`render_diagram` 与 `write_doc`/`edit_doc` 内嵌校验）与通用代码执行统一走 `E2bRuntime` / `E2bRunSession` 访问同一份远端 E2B 私有模板，并优先复用任务当前活跃沙箱免冷启。
- **远端模板固定版本**：模板构建脚本（`scripts/build_e2b_sandbox.py`，使用 Python `e2b 2.63.0`）在远端私有镜像内固定安装 Node Playwright `1.62.0` + Chromium `1234`、Python `playwright==1.62.0`（通过 `PLAYWRIGHT_BROWSERS_PATH=/ms-playwright` 与 `NODE_PATH=/opt/dontsapp-render/node_modules` 共享浏览器与依赖）、图表供应包，以及 Python `numpy 2.3.4`、`pandas 2.3.3`、`matplotlib 3.10.7`、`Pillow 12.0.0`。`render.cjs` 按 2x DPI 与 SVG `viewBox` 尺寸固化输出高清预览图。由于 SDK 命令 stdout 在 `512 KiB` 处截断，渲染结果通过有界文件通道回传。
- **文件传输与标准技能**：通用执行使用 `PinnedSandboxFilesystem`、`RuntimeContext.externalSandbox` 与 `SandboxFileTransfer` SPI 传输工作区文件；内置与自定义标准 `SKILL.md` 技能由 `SkillToolHandler`（`load_skill`）在读取时同步经 R2 预签名 URL 按需挂载并持久化至 `agent_tasks.activated_skills`，路径访问兜底防并行竞态。详见 [Agent 原生语义与作品准备](features/agent-rich-content.md) 与 [E2B 代码执行与可复用作品](features/agent-sandbox.md)。
