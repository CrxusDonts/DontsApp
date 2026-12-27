# DontsApp 后端

[项目首页](../README.md) · [开发环境](docs/development.md) · [API 契约](backend-app/src/main/resources/static/openapi.yaml) · [服务端文档](docs/README.md)

[父 POM](pom.xml)聚合 10 个 Maven 模块。Web、macOS、Android、浏览器扩展和 CLI 共用一个 Java 服务。`backend-app` 把写作、分享、博客和云端 Agent 打包成 `donts-backend.jar`。macOS 客户端另带本机助手和裁剪后的 JVM。两端共用 `agent-core`，会话创建时选定执行端。

![客户端经 Spring Boot 应用访问 PostgreSQL、Redis 与私有对象存储](../docs/assets/system-map.svg)

## 从哪段代码读起

| 你在产品里做的事 | 对应模块 | 值得看的边界 |
| --- | --- | --- |
| 登录或授权另一台设备 | [identity](identity) | [设备授权](docs/features/device-authorization.md)与[会话续期](docs/features/redis.md) |
| 在正文插入图片 | [asset](asset) | [直传票据、确认和私有下载](docs/features/assets.md) |
| 修改一段正文 | [knowledge](knowledge) | [块级编辑](docs/features/content-operations.md)、[版本历史](docs/features/document-history.md)与[资源引用](docs/features/content-assets.md) |
| 收下网页或追记想法 | [capture](capture) | [网页快照、后台理解和转为文章](docs/features/captures.md) |
| 分享最新稿或发布定稿 | [blog](blog) | [实时分享](blog/src/main/java/com/donts/backend/blog/application/share/DocumentShareService.java)、[发布快照](docs/features/publishing.md)与[阅读页资源](blog/frontend/README.md) |
| 查看一次模型调用怎样执行 | [agent-core](agent-core) | 从 [AgentRuntime](agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/AgentRuntime.java) 读到[最小宿主测试](agent-core/src/test/java/com/donts/backend/agent/embedding/AgentRuntimeTest.java) |
| 请云端助手改写一段话 | [agent](agent) | [跟读一次改稿](../docs/internal-agent.md#一次改稿经过哪些代码)、[审批与后台执行](docs/agent-runtime.md) |
| 请 Mac 助手核对项目文件 | [agent-desktop](agent-desktop) | [私有管道入口](agent-desktop/src/main/java/com/donts/backend/desktop/DesktopMain.java)、[目录授权和重启恢复](docs/designs/agent-core.md) |
| 跨模块搜索或查看活动 | [backend-app](backend-app) | 应用装配、[全局检索](docs/features/search.md)、[活动统计](backend-app/src/main/java/com/donts/backend/application/activity/WorkspaceActivityService.java)和[数据库迁移](backend-app/src/main/resources/db/migration) |
| 处理公共错误与响应 | [common](common) | [JSON 信封和 HTTP 例外](docs/contracts.md) |

各业务模块通过公开 API 合作。知识库负责正文和修订的原子提交，Agent 负责提出变更并保存审批结果。参见[模块依赖与事务边界](docs/architecture.md)。

## 在本机运行

需要 JDK 25、Python 3.10+、Node.js ≥ 22.22、Corepack、Docker 和 Docker Compose。Maven 使用仓库的 Wrapper。**从仓库根目录开始**，先构建随 JAR 一起提供的博客浏览器资源。

```sh
corepack pnpm install --frozen-lockfile
corepack pnpm --filter @dontsapp/blog build
cd backend
./mvnw verify
python3 scripts/dev.py up
python3 scripts/dev.py init-user owner@example.test
python3 scripts/dev.py run
```

已有账号时跳过 `init-user`。运行后检查 [readiness](http://127.0.0.1:8080/health/ready)。如果还要同时运行 Web，用[全栈入口](../docs/development.md#本地全栈启动)替代最后的 `run`。

## 维护服务

以下命令在 `backend/` 下执行。快速单测不需要启动日常数据库。打包前需已构建上面的博客资源。

| 命令 | 用途 |
| --- | --- |
| `./mvnw test` | 快速单测和架构检查 |
| `./mvnw -pl agent,agent-desktop -am test` | 两个宿主和共用核心的快速测试，另见[端云会话契约](docs/testing.md#agent-持久层集成-pagent-integration) |
| `bash scripts/build-desktop-agent.sh` | 在 Apple Silicon Mac 上[构建本机助手并离线检查 SQLite 恢复](docs/testing.md#本机-agent-与随包-jvm) |
| `./mvnw verify` | 检查并打包到 `backend-app/target/donts-backend.jar` |
| `./mvnw verify -Pintegration` | 运行需要 Docker 的隔离集成测试 |
| `python3 scripts/check_docs.py` | 检查后端 Markdown 文件链接 |

新库从 V1 初始化，再依序应用增量迁移。旧迁移链的数据库请先读[基线说明](docs/operations.md#v1-数据库基线)。生产部署与开发环境分开配置。

[测试矩阵](docs/testing.md) · [生产部署](docs/production-deployment.md) · [联合备份和恢复](docs/operations.md#停写式联合备份与空目标恢复) · [脚本导航](scripts/README.md) · [贡献约定](CONTRIBUTING.md)
