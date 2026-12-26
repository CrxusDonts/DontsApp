# Flutter 客户端（macOS / Android）

[项目首页](../../README.md) · [文档中心](../../docs/README.md) · [Android 客户端](../../docs/android.md) · [设计系统](../../docs/design/design-system.md)

> DontsApp 的统一原生客户端（`dontsapp_client`），一套代码同时覆盖 macOS 桌面端和 Android 手机与折叠屏。它直接接入同仓 Java 后端，提供与 Web 对齐的写作、首页活动、收集箱、博客管理与个人 Agent 体验。

## 常用命令

Flutter 版本固定在 [.flutter-version](.flutter-version)。准备仓库指定的 Node.js 和 Corepack pnpm。macOS 构建需要 Xcode。Android 按[移动端构建流程](../../.github/workflows/build-mobile.yml)准备 JDK 21 与 Android SDK 36，[应用 Gradle 配置](android/app/build.gradle.kts)将 Java 和 Kotlin 的编译目标设为 17，最低系统版本为 API 29。

```bash
# 1. 在仓库根目录预先构建内嵌编辑器与博客离线预览资源
corepack pnpm install --frozen-lockfile
corepack pnpm --filter @dontsapp/editor-host build
corepack pnpm --filter @dontsapp/blog build:desktop-preview

# 2. 进入本目录拉取依赖并启动
cd apps/flutter_client
flutter pub get
flutter run -d macos
flutter run -d android

# 3. 格式化、静态分析与测试
dart format --output=none --set-exit-if-changed lib test integration_test pigeons
flutter analyze --no-pub
flutter test --no-pub test
flutter test --no-pub integration_test/editor_test.dart -d macos

# 4. 平台构建与 Android 原生单测
flutter build macos --release --no-pub
./android/gradlew -p android :app:testDebugUnitTest
flutter build apk --debug --target-platform android-arm64
```

修改原生桥接口后，在 `apps/flutter_client` 重新生成 Pigeon 绑定：

```bash
dart run pigeon --input pigeons/editor.dart
dart format lib/platform/editor_messages.g.dart pigeons/editor.dart
```

## 联调、全栈验收与发布

- 指定后端地址：发布构建需传入 `--dart-define=DONTSAPP_API_ORIGIN=https://kb.example.com`（Release 强制 HTTPS）；本地隔离 Debug 联调可指向 `http://127.0.0.1:8080`。
- 真实 Java 全栈验收：构建好 `backend/backend-app/target/donts-backend.jar` 并启动 Docker 后，运行下方脚本即可。脚本会为本轮测试拉起临时的 PostgreSQL、Redis、S3、隔离账号和合成模型服务，结束后只清理本轮创建的资源：

```bash
cd apps/flutter_client
python3 scripts/test_java_workspace.py \
  --jar ../../backend/backend-app/target/donts-backend.jar \
  --flutter "$(command -v flutter)"
```

如需单独验证某一模块，可附加 `--blog`、`--capture-inbox`、`--document-export`、`--workspace-search`、`--agent-input`、`--agent-task-updates`、`--agent-first-send`、`--agent-rename` 或 `--cross-client` 等参数（完整选项见 `--help`）。如需联网验证真实 WKWebView 中的官方 Draw.io 画布，可在 `integration_test/editor_test.dart` 后加 `--dart-define=DONTS_TEST_DRAWIO_LIVE=true`。

## 本机 Agent 与 macOS 构建

Apple Silicon 上，先照上面的命令准备 Web 资源与 Flutter 依赖。构建机需要带 `jpackage` 和 `jlink` 的 arm64 JDK 25。安装多个版本时用 `JAVA_HOME` 指定。请在仓库根目录执行以下命令。

```bash
bash backend/scripts/build-desktop-agent.sh
cd apps/flutter_client
flutter build macos --release --no-pub
app=build/macos/Build/Products/Release/DontsApp.app
bash scripts/macos_agent.sh verify "$app"
codesign --verify --deep --strict "$app"
```

构建脚本用 `jdeps` 分析实际交付的 JAR，将模块列表交给 `jpackage`，由它调用 `jlink` 裁剪并压缩 Java 25 运行时。Xcode 将 `donts-agent.app` 装入 `Contents/Helpers`，由内向外签名。执行器继承应用沙箱，只有 JVM 启动器需要 JIT 权限。用户无需安装 Java。若要编译项目里的 Java 源码，另需本机 JDK 并逐次批准工具链。修改 Java 核心或本机宿主后需要先重建这个程序。没有二进制时，普通 Flutter 本地构建仍能使用云端，本机入口提示缺少执行器。发布工作流要求主应用包含 Intel 和 arm64 两个架构，同时检查 arm64 执行器的最低系统版本和权限。Intel、Android 和 Web 继续使用云端。

测试私有管道可在本目录执行 `flutter test --no-pub --dart-define=DONTS_AGENT_EXECUTABLE="$PWD/../../backend/agent-desktop/target/donts-agent.app/Contents/MacOS/donts-agent" test/features/agent/local_agent_test.dart test/app/local_agent_navigation_test.dart`。发布版本只从应用包启动。另见[模型验收](../../backend/docs/testing.md#本机-agent-与随包-jvm)和[本机权限与恢复](../../backend/docs/designs/agent-core.md)。

## macOS 签名与自动更新

本地完成 release 构建后可用 `scripts/sign_macos.sh` 签发 DMG 试用包。推送 `flutter-macos-vX.Y.Z` 标签后，[macOS 发布工作流](../../.github/workflows/build-flutter-macos.yml) 会完成签名和公证，将安装包、更新归档和签名清单一起发布到 GitHub Release。正式版构建号必须高于当前版本。

Sparkle 从 [GitHub 最新正式版的更新清单](https://github.com/CrxusDonts/DontsApp/releases/latest/download/appcast.xml) 检查更新，校验清单与 ZIP 的签名。安装退出前仍会检查未保存正文。使用 0.2.64 或更早版本时，请先从 [最新发布页](https://github.com/CrxusDonts/DontsApp/releases/latest) 手动安装一次新版。

## 原生架构与主要能力

- 桌面端以侧栏和多列视图为主。Android 默认打开 Agent，手机用顶部切换栏，宽屏改为左侧导航轨。断点和系统入口见 [Android 客户端](../../docs/android.md)。
- 内嵌块编辑器与首页活动：正文复用随应用打包的 `apps/editor-host`（macOS 跑在 `WKWebView`，Android 跑在 Hybrid Composition `WebView`），支持 HTML 块进入视口自动预览、Draw.io、Mermaid 和明暗自适应代码块；首页同步提供 Workspace Activity 活动热图与按日明细。
- 收集箱与系统分享：完整支持收集卡片的阅读、书签与快照视图，支持追记和一键转正；Android 端额外接入系统分享收件箱与签名覆盖升级。
- 个人 Agent 的原生交互参考 [DesignMe Soft](https://designme.dev/library)。[卡片与输入区](lib/features/agent/agent_soft_theme.dart)沿用工作区的明暗配色、系统字体、玻璃表面和琥珀色强调。代码和耗时等使用随应用打包的 JetBrains Mono。应用通过 [LicenseRegistry](lib/main.dart) 登记 [DesignMe](licenses/DesignMe-MIT.txt)、[JetBrains Mono](licenses/JetBrainsMono-OFL.txt) 和[其他第三方声明](licenses/third-party-notices.txt)。
- 离线博客预览：复用 `@dontsapp/blog` 构建出的静态资源，在内存中为每个嵌入式 HTML 作品分配独立沙箱地址，与文章主页面、登录会话和原生剪贴板桥完全隔离。

### Agent 操作

- 首页按待确认、执行中、排队中和最近更新排列对话。点击待确认项会定位到相应任务或提案，仍需审阅后确认。默认审批、Bypass 免审批、检查点回滚和对话分支沿用原有权限与状态。
- 以“整理本周收集”为例，可用 `@` 引用资料、用 `/` 选择命令或技能，发送前仍可移除附件或更换模型。任务执行时，输入区为空可停止当前任务，写入新要求后可排队发送。上下文窗口按类别显示用量，点选类别可突出对应分段，选择压缩会先把 `/compact` 填入输入框。
- 右侧概览可进入执行轨迹、派生任务、提案和产物。文章提案同时附带多个文件时，展开“工作区文件”可按版本打开对应产物。文件树按完整路径筛选，清空搜索后恢复先前的折叠状态。回答由 `gpt_markdown` 流式渲染，代码产物用 `val_highlight` 着色。超过 120,000 个 UTF-16 码元或 20,000 个 token 时改用纯文本。
- 设置中可搜索分层记忆、筛选“有来源对话”的条目和核对远程 MCP 服务的授权范围。定时任务目录可直接暂停或恢复计划。会话已满时，需在新会话重新安排。

## 开发约定与边界

- 登录令牌放在平台安全存储中。[文档草稿](lib/data/document_draft_store.dart)持久化到本机，按服务地址、账号与文档隔离。恢复时核对基准修订，保留冲突和未来版本的草稿。[Agent 待受理请求](lib/features/agent/agent_submission_store.dart)单独按会话存储。
- API 适配层：接口契约以 [Java OpenAPI](../../backend/backend-app/src/main/resources/static/openapi.yaml) 为准。由于 Dart OpenAPI 生成器仍存在 [探针记录的契约与生成问题](tool/openapi_probe/README.md)，客户端目前由 Dio 适配层统一校验响应并解析数据。
- 真机验收边界：自动化集成测试用测试替身模拟 Keychain，重点覆盖协议与真实 WebView 桥接；物理中文输入法与 VoiceOver 仍需在真机人工核验。

## 相关文档

- [Android 客户端开发与发布](../../docs/android.md)
- [原生编辑器宿主](../editor-host/README.md)
- [博客浏览器资源](../../backend/blog/frontend/README.md)
- [测试与环境说明](../../docs/testing-and-environments.md)
