# ADR 0016：按执行宿主隔离 Java Agent 的依赖

- 状态为 accepted
- 日期为 2026-12-26
- 接续 [ADR 0013](0013-consolidate-business-modules.md) 与 [ADR 0015](0015-architecture-hardening-and-single-track-agent.md)

## 为什么需要单独构建

一段对话固定在本机或云端。两端使用同一账号模型目录，按各自权限处理工具、审批、预算和后台分工，也都要能在原宿主重启后接着工作。服务器持有账号、文章、业务事务与外部服务连接。Mac 持有本机项目授权、钥匙串和应用内命令服务。这两组资源有不同的信任边界和交付方式。

仅靠启动参数关闭功能，桌面构建仍会带入 Spring、数据库映射和知识库服务。若分别组装两份 AgentScope 主循环，工具准入、审批暂停和任务恢复又会各自演进。需要在编译时区分共享实现和宿主资源。

## 决策

1. [agent-core](../../agent-core/pom.xml) 是可直接嵌入的 Java 库。项目内只依赖 `common`。[AgentRuntime](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/AgentRuntime.java) 按一次获准的执行装配模型、工具、上下文、Harness、检查点、事件消费和收尾。通过 `EnginePersistencePorts` 传入预算、租约与记录能力，通过 `RunBindings` 提供已准入工具、审批及可选资源。缺少此次任务需要的能力时，在调用模型前拒绝。
2. [agent](../../agent/pom.xml) 是云端宿主，随 `backend-app` 部署。它处理 Spring 装配、HTTP/SSE、业务身份、文章修订、外部服务与 PostgreSQL。模型供应商 SDK 和密钥只在这里使用。云端提案通过正式的业务接口写入。跨设备观察同一任务不改变执行位置。
3. [agent-local](../../agent-local/pom.xml) 是本机宿主，随 Mac 应用内置压缩的 Java 25 运行时。Flutter 通过私有管道通信，用现有登录态请求[一次模型生成](../designs/agent-core.md#本机执行怎样请求模型)。服务端不持有本机会话或工具执行权。本机账号使用独立的 SQLite 业务库，项目授权、文件与命令执行只在这台 Mac 生效。应用退出后恢复仍要核对原授权。
4. AgentScope Durable 负责执行顺序、租约、检查点、挂起恢复和后台 Job。云端连接 `PostgresBackend`，桌面每段对话使用独立的 `LocalBackend`。业务侧记录已受理输入、目标、预算、授权、步骤与真实回执。两次提交之间发生中断时，按相同操作号核实和补送。由共享的 [MainTurnHarness](../../agent-core/src/main/java/com/donts/backend/agent/infrastructure/engine/durable/MainTurnHarness.java) 把宿主落盘的结果提交给框架。执行权以框架为准，是否真正写入以操作结果为准。
5. 用户在另一端开始的是新对话。端点不可用、身份失效或资源缺失时，原任务只能在原处重新授权、继续或停止。

## 成本与约束

- **依赖方向。** 三个构件属于同一业务域。每个 Java 包只归一个构件，生产和测试源码都在检查范围内。共享规则和端口归 `agent-core`，两个宿主按需实现。相同功能可以使用父子包，例如共享的 `application.task` 与服务端的 `application.task.cloud`。新增类由[模块检查](../../backend-app/src/test/java/com/donts/backend/bootstrap/ModuleTopologyTest.java)核对包归属和源码路径。
- **交付。** `jdeps` 分析随包 JAR，`jpackage` 使用 `jlink` 裁剪和压缩，再逐层签名启动器、动态库与命令服务。安装包中包含 JVM 和模型 SDK。静态依赖分析无法证明全部动态加载行为，必须验证实际生成物。
- **框架边界。** 框架可以恢复程序进度，无法推断中断前的外部命令是否已经改变文件。应用保留单次决定、操作摘要、执行回执与结果待核实状态。重启不代表批准。
- **升级。** 工程固定 AgentScope Java `2.1.0-beta2` 预发布版。变更依赖时运行[最小宿主测试](../../agent-core/src/test/java/com/donts/backend/agent/embedding/AgentRuntimeTest.java)、[端云会话契约](../../agent-core/src/test/java/com/donts/testing/agent/ConversationContract.java)与[随包 JVM 验收](../testing.md#本机-agent-与随包-jvm)。检查真实模型、后台接续、审批重启和重复写入，另核对签名命令路径。

[实现与调用示例](../designs/agent-core.md) · [后端运行说明](../agent-runtime.md) · [客户端协议](../../../docs/agent-protocol.md)
