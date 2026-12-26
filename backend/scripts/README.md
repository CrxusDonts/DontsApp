# 后端开发、验收与运维脚本

[项目首页](../../README.md) · [后端首页](../README.md) · [后端文档](../docs/README.md) · [测试说明](../docs/testing.md)

> `backend/scripts/` 提供本地开发、隔离验收、本机助手打包、E2B 模板构建、模型上下文窗口刷新和停写备份恢复脚本。排查 Agent 问题时，先确认会话固定在哪个执行端，再选对应入口。

## 脚本目录

| 入口 | 作用 |
| --- | --- |
| `dev.py`、`workspace.py` | 启停本地中间件、初始化账号、启动后端或 Java + Web 联合调试环境 |
| [build-desktop-agent.sh](build-desktop-agent.sh)、[desktop_modules.py](desktop_modules.py) | 在 Apple Silicon Mac 上打包 JVM 与助手。用 `jdeps` 检查依赖，交给 `jpackage` 和 `jlink` 生成运行时。构建末尾会离线检查冷启动与回执 |
| [test_desktop_agent.py](test_desktop_agent.py) | `--verify-bundle` 接受启动器文件，向临时 SQLite 库放入中断记录再恢复。`--provider` 选择付费模型，检查实际读取、重启和重发 |
| [test_desktop_capabilities.py](test_desktop_capabilities.py) | `--provider` 与 `--capability` 必填。可选 `memory`、`history`、`delegation`、`controls` 或 `mcp`。`delegation` 让三项只读分工完成后由主任务提请保存 `review.md` |
| [test_macos_shell.py](test_macos_shell.py) | 用本机 Shell 客户端与 XPC 服务测试命令隔离、超时和取消。`--runtimes` 另测已安装的签名工具链 |
| [test_macos_desktop_agent.py](test_macos_desktop_agent.py) | 临时签名宿主验证目录授权与冷启动。`--app` 接受 Flutter 外层应用。加 `--real` 后可用付费模型验证待审重启或分工期间插入新任务 |
| [test_agent.py](test_agent.py) | 云端 Java、数据库、HTTP/SSE 与浏览器验收。默认 `experience` 使用合成模型。`--scenario real-core --real-provider openai` 或换成 `gemini` 会调用付费模型 |
| [test_agent_sandbox.py](test_agent_sandbox.py) | 默认使用沙箱和模型替身。`--database-only` 可单测持久化。真实 E2B 需 `--real-e2b --env-file` 和私有文件路径，另加 `--real-model` 才调用实际模型 |
| `test_client.py` | 客户端联调验收，以及各验收脚本共用的隔离容器与进程生命周期管理 |
| `test_blog.py` | Java 博客资源打包、公开站点与预览页面验收 |
| `test_tavily.py`、`test_rich_content.py` | Tavily 联网搜索、模型配置与 SQL 基线专项验收 |
| `agent_performance_acceptance.py` | 流式负载性能验证（`test_agent.py --scenario performance` 内部也调用它） |
| `acceptance/agent/` | 按场景拆分的 Agent 验收模块与合成协议服务（由 `test_agent.py` 调度，不直接执行） |
| `agent_config.py` | 读取开发及验收的私有配置，并过滤子进程环境变量 |
| `refresh_model_context_windows.py` | 从 `models.dev` 与 OpenRouter 同步内嵌模型上下文窗口目录 `context-windows.json` |
| `build_e2b_sandbox.py`、`e2b-renderer/` | E2B 沙箱模板构建脚本、远端图表渲染程序与固定 vendor 依赖 |
| `ops/maintenance.py` | 停写备份、空目标恢复与数据库/对象存储一致性核查 |
| `check_docs.py`、`smoke_jar.py` | 后端 Markdown 相对链接检查、隔离配置下的可执行 JAR 健康探测 |
| `tests/` | 上述 Python 脚本的 `unittest` 单元测试 |

生产版本的发布与激活脚本单独放在 [deploy/activate.py](../deploy/activate.py)，不与验收工具混放。

## 常用命令

以下命令均在 `backend/` 执行。先检查本机助手时，用 JDK 25 跑测试。打包和签名检查需要 Apple Silicon Mac 与 Apple 命令行工具。这一组不调用付费模型。

```bash
./mvnw -pl agent-desktop -am package
bash scripts/build-desktop-agent.sh
python3 scripts/test_macos_shell.py
python3 scripts/test_macos_desktop_agent.py
```

打包成功会打印 `Built …/donts-agent.app`。若构建停在依赖扫描，先查 `agent-desktop/target/jdeps-missing.txt`。签名宿主通过后仍需单独核对发布签名和公证。实测目录授权、审批、三项读取和 MCP 的命令见[本机 Agent 与随包 JVM](../docs/testing.md#本机-agent-与随包-jvm)。

云端场景按需选一条。需要 Docker、博客构建产物和浏览器。前三条默认执行 Maven 集成验证并生成 JAR。最后一条沙箱验收直接使用 `backend-app/target/donts-backend.jar`，单独执行前先用 `./mvnw verify` 打包当前代码。

```bash
python3 scripts/test_agent.py --client-root .. --scenario conversation
python3 scripts/test_agent.py --client-root .. --scenario service-settings
python3 scripts/test_agent.py --client-root .. --scenario delegation
python3 scripts/test_agent_sandbox.py --client-root ..
```

`delegation` 使用可控模型，先看两项读取能否合并为一次答复，再检查追加、单独停止和跨账号隔离。要验证真实模型根据三个来源起草文章，并在批准后只保存一次，见[云端专项](../docs/testing.md#用真实模型验证三项读取和一次保存)。

查看模型窗口同步选项、运行脚本单测和检查文档链接可分别执行以下命令。

```bash
python3 scripts/refresh_model_context_windows.py --help
PYTHONPATH=.. python3 -m unittest discover -s scripts/tests
python3 scripts/check_docs.py
```

## 目录约束与边界

- 新增云端 Agent 场景放入 `acceptance/agent/`，通过 `test_agent.py` 选择。内部模块按 `scripts.acceptance.agent` 导入，入口会定位仓库根目录。需要独立管理应用签名、临时项目或外部服务等资源时，再增加单独的脚本。
- `experience` 要跑完数据库和浏览器验收。指定单个场景时，`--skip-browser` 跳过浏览器，`--skip-jdbc` 会跳过 Maven 测试与打包，直接复制已验证的 JAR。报告中注明跳过的部分。云端证据见 `.local/agent-tests/<run-id>/`，沙箱见 `.local/sandbox-tests/<run-id>/`。
- 本机实测和云端 `real-core` 优先从进程环境读取 `OPENAI_API_KEY` 或 `GEMINI_API_KEY`，其次读取 `backend/agent-model.env`。使用专用测试凭据，避免把密钥写进命令、日志和报告。沙箱与外部写入的配置要求见[测试说明](../docs/testing.md)。
- 本机助手验收使用临时账号库和临时项目。Java Harness 测试使用 JUnit `@TempDir` 自动清理。测试生成的 `.agentscope/` 不能提交或跨测试共享。

## 相关文档

- [后端测试说明](../docs/testing.md)
- [后端运维说明](../docs/operations.md)
- [Agent 上下文压缩设计](../../docs/designs/agent-context-compaction.md)
