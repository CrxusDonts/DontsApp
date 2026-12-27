# 客户端与后端边界

[首页](../README.md) / [文档中心](README.md) / 架构与公开契约

DontsApp 在同一代码仓库中维护多端客户端（`apps/`、`packages/`）与唯一业务后端（`backend/`）。双方只通过 Java 公开 HTTP 契约协作，客户端不依赖后端内部实现或直接访问数据库。

## 职责划分

- **客户端与共享包（`apps/`、`packages/`）**：维护 Web、Flutter 原生客户端（macOS / Android）、内嵌编辑器宿主、浏览器扩展与 CLI，以及公共 UI、编辑器模型、API 客户端和 SDK。Node 只用于这些包的构建和测试，不再运行业务 API。
- **唯一业务后端（`backend/`）**：Java 25 / Spring Boot 4.1.2 / Spring MVC 模块化单体，集中负责业务接口、Flyway 迁移、数据库/Redis/S3 存取、云端 Agent 任务与审批、博客渲染以及开发和停写维护工具。
- **云端对话**由 `agent` 通过 Java HTTP 接口受理，SSE 与快照可跨设备查看。审批和写入由服务端验证。Web、Android 和 Mac 均可使用。
- **本机对话**由 Apple 芯片 Mac 中的 `agent-local` 通过私有管道受理，进程使用随包 JVM，在本机 SQLite 保存进度。它不开放网络监听。Flutter 用当前登录会话向同一服务请求模型生成。获批的本机外部工具由 Mac 直接访问。详见[本机数据范围](agent-local.md#哪些内容会离开这台-mac)。
- **两端的共同规则**由 [`agent-core`](../backend/docs/designs/agent-core.md) 实现。每段会话固定归一个宿主，任务、授权和回执都在原处。模型目录、版本校验、凭据和供应商调用统一由服务端管理。本机执行器只拿到模型引用和生成结果。
- **权威契约与类型生成**：服务端静态 OpenAPI 文件 [openapi.yaml](../backend/backend-app/src/main/resources/static/openapi.yaml) 是唯一 HTTP 协议源。修改服务端接口后，通过生成脚本同步 [backend-openapi.yaml](../packages/api-client/backend-openapi.yaml)、[backend-schema.d.ts](../packages/api-client/src/backend-schema.d.ts) 及 CLI schema，不手改生成产物。`@dontsapp/sdk` 通过根入口导出 `createClient`。

## 开发、部署与 Origin 边界

- **本地开发**：仓库根目录执行 `corepack pnpm dev`，默认委托 `backend/scripts/workspace.py` 同时启动 Java（`127.0.0.1:8080`）与 Vite（`localhost:5173`）；需要指向外部后端目录时可用 `DONTS_BACKEND_ROOT` 覆盖。
- **生产部署**：前端由 [.github/workflows/deploy-web.yml](../.github/workflows/deploy-web.yml) 在 GitHub Actions 构建 `@dontsapp/web` 并通过 `wrangler deploy` 部署至 Cloudflare Workers + Static Assets（`dontsapp-web`），将 `/api*`、`/health*`、`/blog*` 与 `/robots.txt` 流式代理至后端并剥离公开博客路径的应用凭据；后端由 [.github/workflows/deploy-backend.yml](../.github/workflows/deploy-backend.yml) 通过 SSH 触发目标服务器检出完整 SHA 并在 Docker 内多阶段构建运行镜像。根 `compose.yaml` 与 `deploy/compose.yaml` 保留为独立 Caddy 前端回退方案。
- **数据维护**：联合备份与空目标恢复统一使用 `backend/scripts/ops/maintenance.py`，详见[生产运维手册](operations.md)。
- **Origin 配置**：`BACKEND_APP_ORIGIN` 指定主 Web origin；`BACKEND_BLOG_PUBLIC_ORIGIN` 默认与它相同，可显式配置独立公开博客域名；`BACKEND_BLOG_APP_ORIGINS` 列出允许承载博客后台预览的可信应用来源，不使用通配符，不放宽 iframe CSP 或消息来源检查。

## 认证与 CLI 协议边界

所有私有业务接口均使用 Java 签发的不透明 Bearer 会话（默认 30 天有效期，活跃会话低于 15 天自动滑动续期），不使用 JWT、刷新令牌接口或 Cookie 授权。

`dontsapp` CLI 正式发行采用三段式版本号，配置、会话与本地恢复记录存放在独立的 `java-v1` 目录命名空间，按规范化服务器 origin 与账号隔离；安装与自更新脚本严格校验归档 SHA-256、版本与协议标识。详见[CLI 使用指南](cli.md)。

> [!NOTE]
> 早期 Node/Nest/Pi 后端链路与旧存储协议均已彻底退役。客户端不认领旧命名空间凭据或历史离线队列，数据库与对象存储不提供从旧 Node 栈自动迁移的兼容模式。
