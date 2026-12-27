# 测试与环境说明

[首页](../README.md) / [文档中心](README.md) / 开发、测试与运维

日常测试、类型检查、格式化与隔离验收在本地或专用环境执行。GitHub Actions 没有常规 PR/Push 测试任务。构建和发布流程会检查产物，例如 macOS 构建会启动随包 JVM 并验证签名组件。修改代码后按实际影响范围选择验证层级，报告执行的命令与覆盖边界。

## 默认确定性检查

客户端检查要求 Node >= 22.22 与仓库固定的 `corepack pnpm`：

```sh
corepack pnpm install --frozen-lockfile
corepack pnpm test:changed        # 受影响包单测
corepack pnpm check:changed       # 受影响包类型检查
corepack pnpm check:docs          # 本地文件、章节锚点、README 图片检查
corepack pnpm test:tooling        # 依赖方向、feature 边界与工具链测试
corepack pnpm verify              # 全量确定性聚合检查（含 lint/format/check/build/tooling）
```

- `test` 与 `check` 禁用 Turbo 测试缓存，构建依赖允许缓存；默认单测不依赖模型密钥或数据库。
- `corepack pnpm test:unit` 会先构建内嵌编辑器，再运行它的浏览器测试。页面来自 Flutter 的 `assets/editor`，在包目录之外。直接用 Playwright 单跑用例时，先执行 `corepack pnpm --filter @dontsapp/editor-host build`，避免测到上次生成的界面。
- Web Vitest 分为 `logic`（纯 TS）与 `components`（jsdom）两套项目；焦点、选区与输入事件顺序需通过真实浏览器校验。
- `test:tooling` 同时校验平台层到应用层、共享包到应用的依赖方向，以及 `apps/web/feature-boundaries.json` 跨 feature 入口。
- `verify` 中的 Caddy 代理测试会构建并回收本次临时 Docker 容器。若当前环境禁用 Docker，应分别运行无需 Docker 的子命令并在报告中写明未覆盖项，不将部分通过标为 `verify` 通过。

接口样例与事件回放可在本地单独验证，见[协议样例检查](documentation.md#让例子接受检查)。其中 OpenAPI 样例校验单独用 uv 运行，不包含在 `verify` 中。

## 真实 Java 与全栈隔离验收

先按[本地构建顺序](development.md#本地全栈启动)构建博客资源，确保 Docker 可用。客户端和博客脚本使用已有的 JAR，先到 `backend/` 运行 `./mvnw verify`。云端 `test_agent.py` 默认会执行集成测试并打包当前代码。回到仓库根目录，按需要运行以下命令。

```sh
corepack pnpm test:e2e                                           # 等价于 test:integration，执行 backend/scripts/test_client.py
python3 backend/scripts/test_agent.py --scenario delivery         # Agent 交付、审批、只读和回执
python3 backend/scripts/test_blog.py --client-root "$PWD" --caddy # 隔离博客发布、预览、撤回与 Caddy 代理验收
```

以上脚本为本次验收创建专用 PostgreSQL、Redis、SeaweedFS S3 和测试账号。Agent 的 JDBC 测试由脚本传入 `TEST_DATABASE_URL`，不能指向日常或生产库。脚本结束时只回收本次创建的资源。证据与截图保存在被 Git 忽略的 `backend/.local/{client-tests,agent-tests,blog-tests}/<run-id>/`。

## 专项与跨端验收矩阵

下表默认在仓库根目录执行。带 `--jar` 的 Flutter 联调和沙箱完整流程需要预先构建 `backend/backend-app/target/donts-backend.jar`。macOS 上既能用云端会话，也能用本机会话。检查云端会话时，Flutter 连接隔离 Java 服务。本机会话由随包 JVM 执行，测试使用临时项目和 SQLite，无需启动云端服务。

| 验证目标 | 命令入口 | 隔离方式与覆盖要点 |
| --- | --- | --- |
| Agent 提示词、模型与工具 | `python3 backend/scripts/test_agent.py --scenario behavior` | [13 项行为评测](../backend/docs/features/agent-behavior.md)覆盖日志与代码分析、只读、审批、失败恢复、交付和费用对比。每题使用独立账号，默认使用脚本模拟模型。 |
| Agent 综合体验 | `corepack pnpm test:agent` | 对同一份 JAR 验证交付与审批、队列、会话流式输出与恢复、模型设置。见[场景与专项入口](../backend/docs/testing.md#agent-端到端与专项场景test_agentpy)。 |
| 端云共用会话契约 | 在 `backend/` 执行 `./mvnw -pl agent-local -am test` 和 `python3 scripts/test_agent.py --scenario delegation --skip-browser` | [同一组断言](../backend/docs/testing.md#agent-持久层集成-pagent-integration)分别读写 SQLite 和 PostgreSQL，使用可控模型。检查 31 轮问答后的重发、压缩、待审恢复、取消和分工中途插入独立问题 |
| 云端后台分工（Web） | `python3 backend/scripts/test_agent.py --client-root "$PWD" --scenario delegation` | 可控模型并行读取两份材料。Chromium 检查首答、一次汇总和重载后的详情。HTTP 检查跨账号隔离、追加指令及停止一项或全部 |
| 云端后台分工（Flutter macOS） | `python3 apps/flutter_client/scripts/test_java_workspace.py --agent-delegation --jar backend/backend-app/target/donts-backend.jar --flutter "$(command -v flutter)"` | 通过云端 API 检查原生界面的分工与会话重开 |
| macOS 增量更新 | [构建后在仓库根目录运行 Sparkle 验收](../apps/flutter_client/README.md#正式版怎样生成和验证增量) | 用实际 Release 应用的临时副本生成两个构建，核对发布基线、全量回退、清单与差分签名、回放后的助手及 XPC。普通 `test:tooling` 未指定应用时只跑可跨平台执行的部分。 |
| Mac 本机离线恢复 | `bash backend/scripts/build-local-agent.sh` | Apple Silicon 和 arm64 JDK 25。生成随包 JVM 后注入中断记录，重启检查 SQLite 回执。已批准且结果不明的命令不能重放 |
| Mac 应用权限 | 先执行上一行，再分别运行 `python3 backend/scripts/test_macos_shell.py` 和 `python3 backend/scripts/test_macos_local_agent.py` | 检查 Shell 隔离和临时签名宿主的目录授权。要用 Flutter Release 产物，见[签名与发布检查](../backend/docs/testing.md#检查应用权限和签名)。Apple 公证需单独核对发布记录 |
| Mac 本机审批重启与中途提问 | `python3 backend/scripts/test_macos_local_agent.py --real openai --approval-restart` | 付费模型。在待审时强杀 JVM，重新授权并恢复原审批，批准后只写一次。换成 `--real gemini --workers --interleave`，检查中途插入的写入请求审批后，原有三项只读结果才汇总 |
| Mac 本机真实模型分工与 MCP | `python3 backend/scripts/test_local_capabilities.py --provider gemini --capability delegation` | 需要 Docker、已打包的 `backend-app` 和付费模型。隔离服务按临时账号配置模型。三项读取完成后主任务提请保存 `review.md`。把 `delegation` 换成 `mcp` 会连接公开文档服务，分别审批发现与只读查询。见[本机实测](../backend/docs/testing.md#真实模型与审批恢复) |
| 云端真实模型分工 | `python3 backend/scripts/test_agent.py --scenario real-core --real-provider openai --real-delegation-only` | 付费模型。核对三个来源，批准后保存一篇文章，重复确认不多写。可换用 `gemini`。分工运行中重启、插入新问题后待审重启、追加与停止见[云端实测](../backend/docs/testing.md#用真实模型验证三项读取和一次保存) |
| 排队与引导交互 | `python3 backend/scripts/test_agent.py --client-root "$PWD" --scenario queue` | 真实 HTTP + 桌面/移动 Chromium 验证队列编辑与补充 |
| 输出截断与检查点续作 | `python3 backend/scripts/test_agent.py --client-root "$PWD" --scenario gemini-stream` | 在隔离服务模拟 Gemini 断流与截断，检查恢复和策略调整。原生端另到 `apps/flutter_client/` 执行 `flutter test -d macos integration_test/agent_progress_test.dart` |
| 分层记忆与后台归并 | `python3 backend/scripts/test_agent.py --scenario memory --skip-browser` 与 `--scenario memory-consolidation --skip-browser` | 偏好写入、跨会话召回、静默窗口归并、更正/忘记与重启恢复 |
| 首页活动跨端（Workspace Activity） | `python3 apps/flutter_client/scripts/test_java_workspace.py --workspace-activity --jar backend/backend-app/target/donts-backend.jar --flutter "$(command -v flutter)"` | 同一隔离 Java 服务下校验 Web 与 macOS 首页热图、范围切换与按日明细 |
| 跨端会话重命名 | `python3 apps/flutter_client/scripts/test_java_workspace.py --agent-rename --jar backend/backend-app/target/donts-backend.jar --flutter "$(command -v flutter)"` | Chromium 首条发消息改名 → macOS 再次改名 → 回到 Web 核对 |
| 真实图文 / 收集整理 / 改图工作流 | `python3 backend/scripts/test_agent_sandbox.py --client-root "$PWD" --scenario document-workflows --real-model --model-supports-vision --real-e2b --env-file "$DONTS_AGENT_ACCEPTANCE_ENV_FILE" --runs 3` | 把私有配置文件路径放在 `DONTS_AGENT_ACCEPTANCE_ENV_FILE`，需视觉模型、E2B 模板及 `TEST_TAVILY_API_KEY`。可多次传入 `--workflow-case`，每次选 `note`、`link`、`mermaid`、`drawio` 或 `chat` |
| 真实图文端到端（MySQL 场景） | `python3 backend/scripts/test_agent_sandbox.py --client-root "$PWD" --real-e2b --real-model --model-supports-vision --env-file "$DONTS_AGENT_ACCEPTANCE_ENV_FILE" --scenario mysql --runs 3` | 使用真实模型、E2B 与浏览器，分别核对业务结果和[远端清理状态](../backend/docs/testing.md#e2b-沙箱) |
| GitHub 官方 MCP 真实写入 | `python3 backend/scripts/test_agent.py --scenario github-mcp --skip-browser` | 仅在获准的测试仓库执行。通过私有环境预先注入 `TEST_GITHUB_MCP_REPOSITORY` 和 `TEST_GITHUB_MCP_TOKEN`，脚本会创建、读回并关闭带唯一标记的 Issue |
| 流式微批性能对照 | `python3 backend/scripts/agent_performance_acceptance.py --mode batched --output backend/.local/agent-tests/measure-batched` | 用隔离数据库测量 WAL 与提交延迟。再用 `--mode legacy` 比较，每次都要给出尚不存在的目录 |

需要局部重跑时，显式选择单个云端场景。`--skip-jdbc` 跳过 Maven 测试与打包，只能用于已验证的同一份 JAR。`--skip-browser` 跳过浏览器。报告里写明实际范围。默认的 `experience` 不接受这两个开关。

## 纯 UI 夹具、凭据安全与真机边界

纯 UI 布局与交互夹具位于 `apps/web/tests/e2e/`，拦截 `/api/**` 请求、不依赖后端或真实账号。启动本地 Web 后可运行：

```sh
corepack pnpm test:e2e:fixtures                                                 # 默认 http://localhost:5173，支持 E2E_BASE_URL / E2E_BROWSER 覆盖
E2E_LAYOUT_FIXTURE=true corepack pnpm --filter @dontsapp/web exec playwright test # 运行布局夹具（含 agent 27 步分页等）
```

认证相关 E2E 遵循以下安全护栏：

- 禁用 Playwright `trace`、`video` 与自动失败截图；测试密码仅经环境变量 `DONTSAPP_TEST_PASSWORD` 注入，在提交后立即清空密码框，不写入文件、日志或失败诊断快照。
- 认证 spec 复用 `apps/web/tests/e2e/support/auth.ts`，把当前 origin 的 opaque 会话写进 `0600` 权限且被 Git 忽略的临时文件 `test-results/.auth/<随机标识>.json`，只存会话令牌而不存密码，避免测试凭据落盘泄露。
- 套件固定单 worker 且不自动重试，避免触发测试后端同账号每分钟 10 次的登录限流。

> [!IMPORTANT]
> 浏览器自动化、Web 窄屏截图与合成模型端点不能代替物理中文输入法合成、真实手机软键盘、折叠屏硬件、macOS/Android 原生壳、屏幕阅读器或真实大模型供应商质量验收。

## 镜像与容器检查

客户端自托管回退镜像由 `apps/web/Dockerfile` 与 `compose.yaml` 定义（仅含 Web/Caddy）。`test:tooling` 通过本次专用临时镜像与容器验证非 root Caddy、静态资源权限、公开博客去凭据与 API 代理，结束即清理自身容器。本地校验根 Compose 需显式传入 `JAVA_API_UPSTREAM` 并使用 `--env-file /dev/null` 避免加载无关 `.env`。

服务端详细单测、Testcontainers 与 Maven profile 说明见[后端测试说明](../backend/docs/testing.md)。
