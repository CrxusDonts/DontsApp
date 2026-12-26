package com.donts.backend.agent.infrastructure.engine.superagent;

import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Assignment;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Job;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Result;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Task;
import com.donts.backend.common.json.JsonUtils;
import io.agentscope.durable.DelegatedJobExecutor;
import io.agentscope.durable.DurableException;
import io.agentscope.durable.DurableJson;
import io.agentscope.durable.DurableRuntime.HarnessBundle;
import io.agentscope.durable.DurableRuntime.Registration;
import io.agentscope.durable.DurableTypes.AppliedResult;
import io.agentscope.durable.DurableTypes.BackgroundCompletion;
import io.agentscope.durable.DurableTypes.Commit;
import io.agentscope.durable.DurableTypes.ExecutionState;
import io.agentscope.durable.DurableTypes.Frame;
import io.agentscope.durable.DurableTypes.Signal;
import io.agentscope.durable.DurableTypes.ThreadBinding;
import io.agentscope.durable.DurableTypes.ThreadKey;
import io.agentscope.durable.DurableTypes.ToolCall;
import io.agentscope.durable.DurableTypes.ToolExecution;
import io.agentscope.durable.DurableTypes.TurnStatus;
import io.agentscope.durable.HarnessAdapter;
import io.agentscope.durable.HarnessContext;
import io.agentscope.durable.SessionBackend;
import io.agentscope.durable.ToolBinding;
import io.agentscope.durable.TransactionalSessionBackend;
import io.agentscope.durable.agentscope.AgentScopeAdapter;
import io.agentscope.durable.agentscope.DurableSubagentTools;
import io.agentscope.harness.agent.HarnessAgent;
import io.agentscope.harness.agent.subagent.AsyncSubagent;
import io.agentscope.harness.agent.subagent.SubagentDeclaration;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import lombok.RequiredArgsConstructor;

/**
 * 主 Agent 已决定分工，路由只提交这次授权的 Job 并消费框架发回的完成消息。
 * 官方注册的子 Harness、异步执行器、唤醒和恢复逻辑保持不变。
 */
@RequiredArgsConstructor
final class SuperAgentRouter implements HarnessAdapter {
  /** 路由定义固定在当前宿主。 */
  static final String NAME = "donts-jobs";

  /** 注册版本。 */
  static final String VERSION = "1";

  /** 路由只保存最后提交的回合号。 */
  static final String STATE = "donts-jobs-v1";

  /** 独立的只读子角色，不能由模型切换到其他能力。 */
  private static final String READER = "reader";

  /** 本宿主的会话存储。 */
  private final SessionBackend backend;

  /** 子任务业务归属与完成通知。 */
  private final SuperAgentHost host;

  /** 绑定当前注册角色和路由摘要的官方工具定义。 */
  private final ToolBinding start;

  /**
   * @param items 按业务准入顺序保存的启动请求
   */
  record Batch(List<Assignment> items) {
    Batch {
      items = List.copyOf(items);
    }
  }

  static HarnessBundle module(SessionBackend backend, SuperAgentHost host) {
    AsyncSubagent worker =
        SubagentDeclaration.async(READER, "只读核对与调研", SuperAgentWorker::builder)
            .includeParentContext(false)
            .wakeOnCompletion(true);
    HarnessAgent.Definition router =
        HarnessAgent.definition(NAME, VERSION, HarnessAgent::builder).subagents(List.of(worker));
    HarnessBundle registered = AgentScopeAdapter.forHarness(router).bind(backend, true);
    Registration child = registered.children().getFirst();
    String route = registered.executors().keySet().iterator().next();
    // forHarness 只公开执行器与子注册。使用同一官方目录生成调用摘要，避免自行推算内部路由或摘要格式。
    ThreadBinding binding =
        new ThreadBinding(
            child.harness(),
            child.definitionVersion(),
            child.adapter().capabilities().stateVersion());
    DurableSubagentTools.Child role =
        new DurableSubagentTools.Child(
            worker.name(),
            worker.description(),
            binding,
            true,
            worker.includeParentContext(),
            worker.wakeOnCompletion());
    DurableSubagentTools catalog = new DurableSubagentTools(backend, route, true, List.of(role));
    ToolBinding start = ToolBinding.catalog(catalog.bindings()).get(DelegatedJobExecutor.START);
    SuperAgentRouter adapter = new SuperAgentRouter(backend, host, start);
    Registration root = new Registration(NAME, VERSION, adapter);
    SuperAgentWorker guarded = new SuperAgentWorker(backend, host, child.adapter());
    Registration reader = new Registration(child.harness(), child.definitionVersion(), guarded);
    return new HarnessBundle(root, List.of(reader), registered.executors());
  }

  @Override
  public Capabilities capabilities() {
    return new Capabilities(
        STATE, RecoveryBoundary.TOOL_BOUNDARY, EventDelivery.COMPLETED, true, List.of("text"));
  }

  @Override
  public void execute(HarnessContext context) {
    Frame frame = context.initialFrame();
    if (frame.tools().isEmpty() && frame.input() != null && !frame.input().isNull()) {
      launch(context, frame);
      return;
    }
    deliver(context, frame);
  }

  private void launch(HarnessContext context, Frame frame) {
    ThreadKey key = frame.definition().key();
    Task task = SuperAgentJobs.task(key);
    Batch batch = JsonUtils.fromJson(frame.input().toString(), Batch.class);
    List<ToolCall> calls = new ArrayList<>();
    for (Assignment assignment : batch.items()) {
      String childId = assignment.childId();
      String id = TransactionalSessionBackend.executionId(key, frame.turn().turnId(), childId);
      Job job = new Job(task, childId, id);
      host.accepted(job);
      Map<String, Object> input =
          Map.of(
              "agent",
              READER,
              "task",
              JsonUtils.toJson(assignment.assignment()),
              "wake_on_completion",
              true);
      calls.add(start.call(childId, DurableJson.value(input)));
    }
    Commit launch =
        new Commit(
            "launch:" + frame.turn().turnId(),
            frame.turn().revision(),
            frame.checkpoint(),
            calls,
            List.of(),
            List.of(),
            List.of(),
            TurnStatus.WAITING,
            null,
            null,
            null);
    context.commit(launch);
  }

  private void deliver(HarnessContext context, Frame frame) {
    ThreadKey key = frame.definition().key();
    List<AppliedResult> applied = new ArrayList<>();
    for (ToolExecution tool : frame.tools()) {
      String id = tool.request().executionId();
      if (tool.result().state() != ExecutionState.SUCCEEDED) {
        Job job = SuperAgentJobs.identity(backend, key, id);
        Result rejection = new Result(job, frame.turn().turnId(), "failed", "", false);
        report(rejection);
      }
      applied.add(new AppliedResult(id, null));
    }
    List<String> consumed = new ArrayList<>();
    for (Signal signal : frame.signals()) {
      if (!BackgroundCompletion.SIGNAL_KEY.equals(signal.key())) {
        throw new DurableException(DurableException.Code.INVALID, "Unexpected router signal");
      }
      BackgroundCompletion completion =
          DurableJson.convert(signal.value(), BackgroundCompletion.class);
      Result result =
          SuperAgentJobs.result(backend, key, completion.jobId(), completion.child().turnId());
      report(result);
      consumed.add(signal.id());
    }
    Commit done =
        new Commit(
            "delivered:" + frame.turn().turnId(),
            frame.turn().revision(),
            DurableJson.value(Map.of("turnId", frame.turn().turnId())),
            List.of(),
            applied,
            consumed,
            List.of(),
            TurnStatus.SUCCEEDED,
            null,
            null,
            null);
    try {
      context.commit(done);
    } catch (DurableException conflict) {
      // 另一项分工可能在通知和提交之间完成。释放所有权让框架重新装载，宿主按 wakeId 去重。
      if (conflict.code() != DurableException.Code.CONFLICT
          || context.pendingInputs().signals().stream()
              .allMatch(signal -> consumed.contains(signal.id()))) {
        throw conflict;
      }
    }
  }

  private void report(Result result) {
    Job job = result.job();
    String full =
        result.truncated()
            ? SuperAgentJobs.outputText(
                backend.job(SuperAgentJobs.thread(job.task()), job.jobId(), result.turnId()))
            : result.summary();
    host.completed(result, full);
    host.wake(result);
  }
}
