# Flutter 客户端（macOS / Android）

[项目首页](../../README.md) · [文档中心](../../docs/README.md) · [Android 客户端](../../docs/android.md) · [设计系统](../../docs/design/design-system.md)

> DontsApp 原生客户端（`dontsapp_client`）用同一套 Flutter 代码支持 macOS、Android 手机和折叠屏。写作、首页活动、收集箱、博客和云端 Agent 接入同仓 Java 后端。Apple 芯片 Mac 也能在[本机对话](#agent-操作)里阅读项目、修改文件和运行命令。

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

验证云端 Agent 时，每次选择一个场景。`--agent-first-send` 检查首次发送和草稿，`--agent-delegation` 检查后台分工和重开会话，`--agent-rename` 检查跨端改名。另有 `--agent-input`、`--agent-task-updates` 和 `--agent-mcp`。详见[客户端验收](../../docs/agent-frontend.md#复现跨端验收)。

其他模块可选 `--blog`、`--capture-inbox`、`--document-export`、`--workspace-search` 或 `--cross-client` 等参数，完整选项见 `--help`。如需联网验证真实 WKWebView 中的官方 Draw.io 画布，可在 `integration_test/editor_test.dart` 后加 `--dart-define=DONTS_TEST_DRAWIO_LIVE=true`。

## 本机 Agent 与 macOS 构建

**用户无需安装 Java。** 构建机需要 Apple 芯片 Mac、Xcode 和带 `jdeps`、`jpackage`、`jlink` 的 arm64 JDK 25。安装多个 JDK 时用 `JAVA_HOME` 指定。先按[常用命令](#常用命令)准备 Web 资源与 Flutter 依赖，再从仓库根目录执行。改动 `agent-core` 或 `agent-local` 后，重新构建本机助手再打包 Flutter。

```bash
bash backend/scripts/build-local-agent.sh
cd apps/flutter_client
flutter build macos --release --no-pub
app=build/macos/Build/Products/Release/DontsApp.app
bash scripts/macos_agent.sh verify "$app"
codesign --verify --deep --strict "$app"
python3 -B ../../backend/scripts/test_macos_local_agent.py --app "$PWD/$app"
```

1. [构建脚本](../../backend/scripts/build-local-agent.sh)用 `jdeps` 分析交付的 JAR。`jpackage` 调用 `jlink` 裁剪、压缩 Java 25 运行时。脚本用生成的启动器完成离线重启检查后，才替换 `backend/agent-local/target/donts-agent.app`。
2. Xcode 将助手装入 `Contents/Helpers`。[签名脚本](scripts/macos_agent.sh)从运行库向外逐层签名。助手继承应用沙箱，只有 JVM 启动器需要 JIT 权限。项目命令通过[签名 Shell 客户端与 XPC 服务](scripts/macos_shell.sh)执行。要编译项目中的 Java 源码，还需本机安装受支持的 JDK，并按次批准工具链。
3. 最后一条命令使用临时账号，在系统临时目录创建独立项目，检查包内助手、签名和目录授权。默认不调用模型。即使仓库在 `.codex/worktrees` 下也能验收，助手仍会拒绝把 `.codex` 内的路径当作用户项目。[macOS 工作流](../../.github/workflows/build-flutter-macos.yml)还检查主应用的 Intel、arm64 架构，以及 arm64 助手的最低系统版本和权限。签名发布时会从制成的 DMG 再取应用验收。

普通 Flutter 本地构建缺少 `donts-agent.app` 时仍可使用云端。若本机入口提示找不到助手，先检查构建产物和嵌入步骤。发布版本只启动包内程序。Intel Mac、Android 和 Web 使用云端。

### 验证本机交互

在 `apps/flutter_client` 下执行以下命令。首项用实际启动器核对私有管道、目录失效和待发恢复。其余场景使用模拟宿主覆盖审批中断、后台接续和历史分页。这里的测试不需要真实密钥。

`DONTS_AGENT_EXECUTABLE` 要指向构建脚本在 `target` 下生成的启动器。嵌进 `DontsApp.app` 后，助手已签入 `com.apple.security.inherit`，需要继承父应用的沙箱。直接从 `flutter test` 拉起包内副本，可能在首次连接时报 `disconnected`。验证包内副本请用上面的 `test_macos_local_agent.py --app`。

```bash
flutter test --no-pub \
  --dart-define=DONTS_AGENT_EXECUTABLE="$PWD/../../backend/agent-local/target/donts-agent.app/Contents/MacOS/donts-agent" \
  test/features/agent/local_agent_test.dart \
  test/app/local_agent_navigation_test.dart \
  test/features/agent/local_agent_approval_test.dart \
  test/features/agent/local_agent_workers_test.dart \
  test/features/agent/local_agent_history_test.dart
```

先启动 Docker 并构建 `backend-app`。真实场景会启动隔离后端并配置临时账号模型。在上面的 `test_macos_local_agent.py --app` 命令末尾加 `--real openai` 或 `--real gemini` 会产生模型费用。每次可另选一个[真实模型验收场景](../../backend/docs/testing.md#本机-agent-与随包-jvm)。`--approval-restart` 检查待审时中断、恢复预览和批准后文件只追加一行。`--workers --interleave` 检查第二条消息与第一项任务的唤醒顺序。签名宿主使用临时目录授权，系统选目录界面仍需在应用内核对。

## macOS 签名与自动更新

首次安装从[最新正式版](https://github.com/CrxusDonts/DontsApp/releases/latest)下载 DMG。已经安装正式版时，在设置中点「检查更新」，或等应用自动检查。确认安装后，Flutter、编辑器、本机 Agent 与 JVM 一起更新。退出前仍会检查未保存正文。`.delta` 由 Sparkle 使用，无需自行下载或解压。

### 哪些用户会下载差分包

假设上一正式版构建号是 101，新版是 102。构建号来自 `CFBundleVersion`，对应 `pubspec.yaml` 版本中 `+` 后面的数字。Sparkle 从[签名清单](https://github.com/CrxusDonts/DontsApp/releases/latest/download/appcast.xml)读取更新。

| 当前安装 | 实际下载 |
| --- | --- |
| 构建 101，清单提供 `deltaFrom="101"`，组件检查通过 | 优先下载差分包，在本机还原完整的 102 |
| 构建 100，或来源组件与记录不符 | 直接下载 102 的完整 ZIP，无需逐版安装 |
| 构建 101，差分下载中断、差分验签失败或补丁无法应用 | Sparkle 尝试重新下载同一版本的完整 ZIP。若最终应用签名验证失败，停止安装 |

差分只减少下载量，安装后仍是完整应用。首次加入 JVM 时，新文件也要下载，后续沿用同一套运行时的版本通常更省流量。使用 0.2.64 或更早版本时，请先从最新发布页手动安装一次新版。

### 正式版怎样生成和验证增量

本地完成 Release 构建后可用 [sign_macos.sh](scripts/sign_macos.sh) 签发 DMG 试用包。推送 `flutter-macos-vX.Y.Z` 标签后，[发布工作流](../../.github/workflows/build-flutter-macos.yml)用 `--notarize` 先签名、公证应用并装订票据，再制作、签名、公证和装订 DMG。正式版构建号必须递增。

同一构建号可能来自首次安装的 DMG，也可能来自 Sparkle 下载的 ZIP。即使两者签名有效，仅相差一份 `Contents/CodeResources` 公证票据也会让补丁校验失败，随后重新下载完整 ZIP。工作流只读挂载最终 DMG，从其中的应用直接生成 ZIP，解压后逐项核对文件、权限和符号链接，确保下次更新使用同一份基线。

Apple 公证返回 `Invalid` 时，[公证脚本](scripts/macos_notary.sh)会打印被拒组件的路径和原因，停止装订和发布。要补查一次已完成的 DontsApp 提交，在 `main` 手动运行该工作流，给 `notary_log` 填入公证提交 ID。此模式只查报告，不构建或发布应用。

1. [下载脚本](scripts/macos_update_source.sh)记录 GitHub Latest 的发布 ID 和标签，从该标签取清单和完整 ZIP。签名步骤单独运行，先核对清单签名和构建号，再用清单中的长度和签名核对 ZIP。验签前不会解包旧 ZIP。
2. [差分脚本](scripts/macos_delta.mjs)从两份最终 ZIP 解出应用，检查签名团队、应用标识、更新公钥和 Sparkle 版本，使用项目锁定的 `BinaryDelta` 生成并回放补丁。还原包须通过代码签名校验，文件内容、权限和符号链接必须与目标一致。
3. [清单脚本](scripts/prepare_macos_appcast.mjs)为完整 ZIP 和合格的差分包分别签名，最后签署包含发布说明的清单。下载上一版 ZIP 失败、差分无法验证、差分超过 ZIP 的 7/8 时，清单只提供完整 ZIP。清单签名错误或构建号倒退会停止发布。
4. 工作流从草稿重新下载资产，核对文件集合与 `SHA256SUMS`，再确认 Latest 和来源清单仍与生成时一致。若基线有变，需重新生成。重跑草稿时会移除同一目标版本已失效的差分，已发布标签不会被覆盖。

需要仅发布完整包时，把仓库变量 `DONTSAPP_MACOS_FULL_UPDATE_ONLY` 设为 `true` 再构建，恢复增量时清除该变量。这个开关只影响新构建，不会撤回已发布的资产。协议细节见 [Sparkle 增量更新文档](https://sparkle-project.org/documentation/delta-updates/)。

完成[本机 Agent 与 macOS 构建](#本机-agent-与-macos-构建)后，可从仓库根目录运行[更新验收](../../tests/tooling/macos-update.test.mjs)。测试使用临时应用副本和一次性签名密钥，不需要发布凭据，不替换已安装的应用。

```bash
DONTSAPP_UPDATE_TEST_APP="$PWD/apps/flutter_client/build/macos/Build/Products/Release/DontsApp.app" \
  node --test tests/tooling/macos-update.test.mjs
```

## 原生架构与主要能力

- 桌面端以侧栏和多列视图为主。Android 默认打开 Agent，手机用顶部切换栏，宽屏改为左侧导航轨。断点和系统入口见 [Android 客户端](../../docs/android.md)。
- 内嵌块编辑器与首页活动：正文复用随应用打包的 `apps/editor-host`（macOS 跑在 `WKWebView`，Android 跑在 Hybrid Composition `WebView`），支持 HTML 块进入视口自动预览、Draw.io、Mermaid 和明暗自适应代码块；首页同步提供 Workspace Activity 活动热图与按日明细。
- 收集箱与系统分享：完整支持收集卡片的阅读、书签与快照视图，支持追记和一键转正；Android 端额外接入系统分享收件箱与签名覆盖升级。
- 全端采用 [Soft 设计系统](../../docs/design/design-system.md)。[主题色板](lib/ui/core/da_soft_palette.dart)与 Web 公共组件对齐。[卡片与输入区](lib/features/agent/agent_soft_theme.dart)沿用工作区的明暗配色、系统字体、实色面板和蓝色强调。代码和耗时等使用随应用打包的 JetBrains Mono。应用通过 [LicenseRegistry](lib/main.dart) 登记 [DesignMe](licenses/DesignMe-MIT.txt)、[JetBrains Mono](licenses/JetBrainsMono-OFL.txt) 和[其他第三方声明](licenses/third-party-notices.txt)。
- 离线博客预览：复用 `@dontsapp/blog` 构建出的静态资源，在内存中为每个嵌入式 HTML 作品分配独立沙箱地址，与文章主页面、登录会话和原生剪贴板桥完全隔离。

### Agent 操作

在 Apple 芯片 Mac 上，Agent 侧栏合并展示带位置标记的云端和本机对话。新对话从输入框选择位置。**首条消息受理后位置固定。** 已有对话的位置菜单只提供在另一端新建对话。云端任务可以在手机上接着看。本机任务在切换页面后仍可运行，退出账号时断开本机进程。

**在云端整理本周收集。** 首页按待确认、执行中、排队中和最近更新排列对话。点待确认项定位到任务或提案，审阅后再决定。

- 用 `@` 引用资料、`/` 选择命令或技能。发送前可以移除附件或更换模型。任务执行时，输入区为空可停止当前任务，写入新要求可排队发送。上下文窗口按类别显示用量，点选类别可突出对应分段，选择压缩会先把 `/compact` 填入输入框。
- 在右侧概览打开执行轨迹、子任务、提案和产物。文章提案附带多个文件时，展开「工作区文件」按版本打开。文件树按完整路径筛选，清空搜索后恢复先前的折叠状态。
- 云端支持默认审批、Bypass 免审批、检查点回滚和对话分支。设置中可以搜索长期记忆、筛选「有来源对话」的条目和核对远程 MCP 授权。定时任务目录可暂停或恢复计划。会话已满时，需要在新会话重新安排。

**在本机修改项目文件。** 新对话选择「本机」，直接使用账号默认模型，或在模型选择器调整模型和思考强度。「设置 → 模型服务」统一维护账号可用模型。消息和读入上下文的项目内容会通过 DontsApp 服务端发给所选模型。

- 可以直接提问。要处理项目，在首次发送前点「选择项目」。目录随对话固定。「项目权限」默认只读，可为当前轮选择「可编辑」。隔离检查通过后还可选「可执行 · 任意 Shell（/bin/sh）」。每次编辑或执行都要确认，批准一条命令包括它调用的脚本，可能改删项目文件。命令不能联网。
- 打开「本机执行记录」查看操作回执。批准后掉线，先核实结果。重启时按提示匹配原模型、原目录和所需的外部工具。尚未决定的审批在授权恢复后重新展示，重连不会自动批准。等待审批也计入本机任务的 15 分钟，原任务和后台接续合计最多请求模型 24 次。
- 向上滚动按每页 30 轮读取历史。空闲时点「压缩上下文」或输入 `/compact`，压缩后仍能读原文。「本机记忆」默认关闭，开启后按项目隔离。在输入框的「外部工具」配置只读 MCP 连接，每轮单独勾选，读取目录和实际查询分别审批。

**跟进后台分工。** 收到首答后可以继续问新问题。点「追加指令」只补充给选中的子任务。可以单独停止它，或点「停止整组」。同批全部结束且有可用结果时，主 Agent 沿用原任务继续，保留中间问答。见[消息与审批顺序](../../docs/agent-protocol.md#后台分工怎样唤醒原任务)和[本机权限与恢复](../../backend/docs/designs/agent-core.md)。

回答由 `gpt_markdown` 流式渲染，代码产物用 `val_highlight` 着色。超过 120,000 个 UTF-16 码元或 20,000 个 token 时改用纯文本。

## 开发约定与边界

- 登录令牌放在平台安全存储中。[文档草稿](lib/data/document_draft_store.dart)持久化到本机，按服务地址、账号与文档隔离。恢复时核对基准修订，保留冲突和未来版本的草稿。[Agent 待受理请求](lib/features/agent/agent_submission_store.dart)单独按会话存储。
- [本机进程](lib/features/agent/local/local_agent_process.dart)使用版本 6 的私有管道。[模型传输](lib/features/agent/local/local_model_transport.dart)用当前会话接收生成流，按调用号取消和返回结果。断线后按会话、原操作号和原文核对待发消息。后台唤醒沿用 `taskId`，每轮另有 `operationId`。按轮次和角色区分首答、用户输入与续答。参见[恢复逻辑](lib/features/agent/local/local_agent_recovery.dart)和[本机协议](../../docs/agent-protocol.md#本机怎样区分每一轮)。
- API 适配层：接口契约以 [Java OpenAPI](../../backend/backend-app/src/main/resources/static/openapi.yaml) 为准。由于 Dart OpenAPI 生成器仍存在 [探针记录的契约与生成问题](tool/openapi_probe/README.md)，客户端目前由 Dio 适配层统一校验响应并解析数据。
- 真机验收边界：自动化集成测试用测试替身模拟 Keychain，重点覆盖协议与真实 WebView 桥接；物理中文输入法与 VoiceOver 仍需在真机人工核验。

## 相关文档

- [Android 客户端开发与发布](../../docs/android.md)
- [原生编辑器宿主](../editor-host/README.md)
- [博客浏览器资源](../../backend/blog/frontend/README.md)
- [测试与环境说明](../../docs/testing-and-environments.md)
