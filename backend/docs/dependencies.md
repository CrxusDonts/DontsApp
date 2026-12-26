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
| Google GenAI `2.6.0` | `agent-core` 使用，`google-genai.version` | [Maven 源码](https://repo.maven.apache.org/maven2/com/google/genai/google-genai/2.6.0/google-genai-2.6.0-sources.jar) | Gemini 原生传输与 `ClientOptions.customHttpClient` 出站代理注入 |
| OpenTelemetry SDK / OTLP `1.68.0` | `opentelemetry.version` | [OTel Java](https://opentelemetry.io/docs/languages/java/)、[Langfuse OTel](https://langfuse.com/integrations/native/opentelemetry) | `agent-core` 使用追踪 API。云端 `agent` 通过 Spring 管理独立 SDK，以 `BatchSpanProcessor` 和 JDK HTTP 发送器异步导出至 Langfuse，排除 OkHttp 发送器 |
| CommonMark `0.32.0` | `knowledge` / `agent` 已使用，`commonmark.version` | [官方源码](https://github.com/commonmark/commonmark-java/tree/commonmark-parent-0.32.0)、[Javadoc](https://javadoc.io/doc/org.commonmark/commonmark/0.32.0/) | `commonmark` + `gfm-strikethrough` + `gfm-tables` + `task-list-items`；受解析预算与 AST 领域预算约束，不执行 HTML 或请求 URL |
| jsoup `1.24.1` | `knowledge` / `capture` / `blog` / `agent` 已使用，`jsoup.version` | [官方文档](https://jsoup.org/)、[版本说明](https://jsoup.org/news/release-1.24.1) | HTML 导入解析、网页主文抽取与博客隔离作品构建，服务端不执行脚本或自动下载远端图片 |
| Apache HttpClient `5.6.5` | `common` / `capture` / `agent` 已使用，`httpclient5.version` | [官方文档](https://hc.apache.org/httpcomponents-client-5.6.x/) | 受控出站传输：每跳验证全部 DNS 并钉住实际连接 IP，关闭默认重定向、Cookie 与自动重试，具全程 deadline |
| Commons Compress `1.28.0` | `knowledge` / `agent` 已使用，`commons-compress.version` | [文档与 Javadoc](https://commons.apache.org/proper/commons-compress/) | 工作区 ZIP 导入导出与技能/沙箱有界归档校验，路径穿越与解压预算由应用限制 |
| Commons Lang `3.21.0` | 已使用，`commons-lang3.version` | [Lang](https://commons.apache.org/proper/commons-lang/) | 直接声明于 `identity`、`asset`、`knowledge`、`capture`、`blog`、`agent`、`backend-app`；用于 `StringUtils`、`ExceptionUtils`（`common` 保持无依赖） |
| Commons IO `2.22.0` | 已使用，`commons-io.version` | [IO](https://commons.apache.org/proper/commons-io/) | 直接声明于 `knowledge`、`agent`；用于 `FilenameUtils`、`IOUtils` 路径与流辅助 |
| Guava `33.8.0-jre` | 已使用，`guava.version` | [Guava](https://github.com/google/guava/wiki) | 直接声明于 `identity`、`knowledge`、`blog`、`agent`；用于 `Utf8.encodedLength` 零拷贝 UTF-8 字节计数与集合辅助 |
| Caffeine `3.2.4` | `agent` 已使用，Boot BOM 管理 | [Caffeine](https://github.com/ben-manes/caffeine/wiki) | 直接声明于 `agent`；用于 `PinnedSkillUrlFetcher` 远程归档有界权重/TTL 本地缓存 |
| Commons Text / Codec、MapStruct、WireMock | 规划候选（未引入） | [MapStruct](https://mapstruct.org/documentation/)、[WireMock](https://wiremock.org/docs/) | 出现明确需求时再评估引入 |

## 模块依赖分布与边界

- `common` 仅承载 `common.error`（禁止依赖 Jackson/Spring/第三方工具库）、共用 DTO、`JsonUtils` 与 `common.net` 代理策略；`identity` 承载认证、Redisson/Sa-Token 会话、限流与账号偏好（直接依赖 `commons-lang3`、`guava`）；`asset` 承载私有附件元数据与 AWS SDK v2 S3 适配（直接依赖 `commons-lang3`；预签名与 CORS 见 [S3直传端点与CORS](operations.md#s3直传端点与cors)）。
- `knowledge` 承载正文、历史、页面树、标签与导入导出（使用 CommonMark、jsoup、Commons Compress、`commons-lang3`、`commons-io`、`guava`）；`capture` 使用 jsoup、Apache HttpClient 5 与 `commons-lang3` 承载收集箱与网页抓取；`blog` 使用 Thymeleaf、jsoup、Redisson、`commons-lang3` 与 `guava` 承载公开渲染与有界缓存。
- [agent-core](../agent-core/pom.xml) 提供两端共用的模型、工具和恢复逻辑。[agent](../agent/pom.xml) 负责云端的 PostgreSQL、MCP、E2B 和 OTLP 导出。[agent-desktop](../agent-desktop/pom.xml) 负责本机 SQLite 与项目访问。`backend-app` 组装 Web、Actuator、PostgreSQL JDBC、Flyway 与 `commons-lang3`。
- OpenAPI 是静态文件，不引入 springdoc 运行依赖。
- Redis 会话、登录限流（`RRateLimiter` OVERALL：每账号 10 次/60 秒、每直接来源地址 60 次/60 秒，空闲 5 分钟清理）与健康探测共用单一 `RedissonClient`，不引入 Jedis、Lettuce 或 `RedisTemplate`。

## AgentScope 与模型传输

[父 POM](../pom.xml) 固定 AgentScope Java `2.1.0-beta2`。这是预发布版。升级时要实测运行中断、审批恢复、后台分工完成后接续与写操作防重放。框架直接使用 Maven Central 工件，未替换其类或 JAR。AgentScope、OpenAI 和 MCP 的 Jackson 2 类型封装在 Agent 适配层内，产品 HTTP 与 JSONB 使用 Jackson 3。

`agentscope-harness` 和 `agentscope-durable-adapter-harness-agentscope` 由两端共用。云端和本机通过 `agentscope-extensions-durable-jdbc` 分别装配 `PostgresBackend` 和 `LocalBackend`。`DurableRuntime` 持有调度、租约和检查点，宿主保留账号归属、授权、预算和业务回执。详见[运行架构](agent-runtime.md#后台调度租约并发与数据库事务)。

- [AgentModelFactory](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/model/AgentModelFactory.java) 按账号配置装配模型。`SelectedTaskModel` 在请求前绑定模型版本与额度，并筛选可重放的历史消息。
- **OpenAI Responses** 使用 `agentscope-extensions-model-openai-official` 传递的 `com.openai:openai-java:4.116.0`。`OpenAIResponsesChatModel` 的请求固定 `store=false`，不传 `previous_response_id`。超时由 `GenerateOptions.executionConfig.timeout` 指定。无法核实用量时保留输出预留并标明来源。可核对[扩展 POM](https://repo.maven.apache.org/maven2/io/agentscope/agentscope-extensions-model-openai-official/2.1.0-beta2/agentscope-extensions-model-openai-official-2.1.0-beta2.pom)和[接入决策](decisions/0014-responses-controlled-client.md)。
- **Gemini** 使用 `agentscope-extensions-model-gemini` 和 `com.google.genai:google-genai:2.6.0`。[GeminiRequestModel](../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/model/GeminiRequestModel.java) 依据模型能力选择思考强度或预算，支持思考且预算非零时才按设置请求摘要。`GeminiVisualFormatter` 处理系统指令、图片与工具回执。SDK 通过 `ClientOptions.customHttpClient` 使用受控传输，单次请求只尝试一次。任务层为允许重试的请求分配新的 `requestId`。工具调用沿用框架对 [thought signatures](https://ai.google.dev/gemini-api/docs/thought-signatures) 的处理。

## 记忆、MCP 与 Tavily 适配

- **分层记忆**：统一通过 `memory` 工具（`action = save | correct | forget | recall`）路由至受账号、来源与任务租约约束的 PostgreSQL 记忆服务与情景召回服务；会话开启记忆时由上下文注入有界个人偏好，详见 [分层记忆设计](../../docs/designs/agent-layered-memory.md)。
- **远程 MCP** 使用 AgentScope 的 `McpAsyncClientWrapper` 和 [MCP Java SDK `2.2.0`](https://repo.maven.apache.org/maven2/io/modelcontextprotocol/sdk/mcp-core/2.2.0/mcp-core-2.2.0-sources.jar)。[McpGateway](../agent/src/main/java/com/donts/backend/agent/infrastructure/mcp/McpGateway.java) 支持 Streamable HTTP 和 SSE，按需分页发现工具。`BoundedMcpHttpClient` 通过 Apache HttpClient `5.6.5` 校验 DNS、固定连接地址并应用账号代理。Streamable HTTP 可协商 `2025-03-26`、`2025-06-18` 或 `2025-11-25`。本地验收模拟服务使用 `2025-06-18`，仅返回 `2024-11-05` 会在初始化时失败。业务调用通过 `tool_search` 和 `mcp_call` 进入[外部操作审批与回执](agent-runtime.md#经审批的外部服务操作)。
- **Tavily 联网工具**：直接使用 Java 25 的 `java.net.http.HttpClient`（不新增第三方 SDK），支持走账号出站代理 `/proxy`，响应经 `JsonUtils` 解析为 JDK 值，收敛为 `web_search` 与 `web_fetch` 两个原语工具，详见 [Tavily 联网工具](features/tavily.md)。

## E2B 远端沙箱与作品渲染

云端 `agent` 使用 [agentscope-extensions-sandbox-e2b](https://repo.maven.apache.org/maven2/io/agentscope/agentscope-extensions-sandbox-e2b/2.1.0-beta2/agentscope-extensions-sandbox-e2b-2.1.0-beta2-sources.jar)。当前版本的 `E2bSandboxClient.delete(Sandbox)` 会调用 `shutdown()`。产品释放账号槽位前，[E2bControlClient](../agent/src/main/java/com/donts/backend/agent/infrastructure/sandbox/e2b/E2bControlClient.java) 按原 `sandboxId` 或创建操作标签核实实例，发送 `DELETE` 并确认 `GET` 返回 `404`。

- **无宿主浏览器依赖**：Java 业务 JAR 不包含 Playwright、Chromium 或前端图表渲染包，也不在业务宿主机启动浏览器或容器渲染进程。Mermaid / draw.io / HTML 离线渲染（`render_diagram` 与 `write_doc`/`edit_doc` 内嵌校验）与通用代码执行统一走 `E2bRuntime` / `E2bRunSession` 访问同一份远端 E2B 私有模板，并优先复用任务当前活跃沙箱免冷启。
- **远端模板固定版本**：模板构建脚本（`scripts/build_e2b_sandbox.py`，使用 Python `e2b 2.63.0`）在远端私有镜像内固定安装 Node Playwright `1.62.0` + Chromium `1234`、Python `playwright==1.62.0`（通过 `PLAYWRIGHT_BROWSERS_PATH=/ms-playwright` 与 `NODE_PATH=/opt/dontsapp-render/node_modules` 共享浏览器与依赖）、图表供应包，以及 Python `numpy 2.3.4`、`pandas 2.3.3`、`matplotlib 3.10.7`、`Pillow 12.0.0`。`render.cjs` 按 2x DPI 与 SVG `viewBox` 尺寸固化输出高清预览图。由于 SDK 命令 stdout 在 `512 KiB` 处截断，渲染结果通过有界文件通道回传。
- **文件传输与标准技能**：通用执行使用 `PinnedSandboxFilesystem`、`RuntimeContext.externalSandbox` 与 `SandboxFileTransfer` SPI 传输工作区文件；内置与自定义标准 `SKILL.md` 技能由 `SkillToolHandler`（`load_skill`）在读取时同步经 R2 预签名 URL 按需挂载并持久化至 `agent_tasks.activated_skills`，路径访问兜底防并行竞态。详见 [Agent 原生语义与作品准备](features/agent-rich-content.md) 与 [E2B 代码执行与可复用作品](features/agent-sandbox.md)。
