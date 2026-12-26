package com.donts.backend.agent.infrastructure.engine.superagent;

import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Assignment;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Job;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Result;
import com.donts.backend.common.json.JsonUtils;
import io.agentscope.core.agent.Agent;
import io.agentscope.core.agent.RuntimeContext;
import io.agentscope.core.event.AgentEvent;
import io.agentscope.core.message.ContentBlock;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.MsgRole;
import io.agentscope.core.message.TextBlock;
import io.agentscope.core.message.ToolResultBlock;
import io.agentscope.core.message.ToolResultState;
import io.agentscope.core.message.ToolUseBlock;
import io.agentscope.core.middleware.MiddlewareBase;
import io.agentscope.core.middleware.ModelCallInput;
import io.agentscope.core.model.ChatResponse;
import io.agentscope.core.model.GenerateOptions;
import io.agentscope.core.model.Model;
import io.agentscope.core.model.ToolSchema;
import io.agentscope.core.permission.PermissionBehavior;
import io.agentscope.core.permission.PermissionContextState;
import io.agentscope.core.permission.PermissionMode;
import io.agentscope.core.permission.PermissionRule;
import io.agentscope.durable.DelegatedJobExecutor;
import io.agentscope.durable.DurableJson;
import io.agentscope.durable.DurableRuntime.HarnessBundle;
import io.agentscope.durable.DurableRuntime.Registration;
import io.agentscope.durable.DurableTypes.BackgroundCompletion;
import io.agentscope.durable.DurableTypes.Lease;
import io.agentscope.durable.DurableTypes.ThreadKey;
import io.agentscope.durable.HarnessContext;
import io.agentscope.durable.SessionBackend;
import io.agentscope.durable.agentscope.AgentScopeAdapter;
import io.agentscope.harness.agent.HarnessAgent;
import io.agentscope.harness.agent.subagent.AsyncSubagent;
import io.agentscope.harness.agent.subagent.SubagentDeclaration;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.function.Consumer;
import java.util.function.Function;
import lombok.RequiredArgsConstructor;
import reactor.core.publisher.Flux;
import reactor.core.scheduler.Schedulers;

/**
 * 主模型已经完成分工。官方 Router 在本地把已准入批次转换成 start_job 工具请求，
 * 将官方唤醒消息交还业务宿主。任务的执行、挂起、恢复和消息消费均由 AgentScopeAdapter 管理。
 */
@RequiredArgsConstructor
final class SuperAgentRouter implements Model, MiddlewareBase {
  /** 只在当前执行端注册的路由。 */
  static final String NAME = "donts-jobs";

  /** 官方 Harness 的注册版本。 */
  static final String VERSION = "1";

  /** 该路由唯一可调起的角色。 */
  static final String READER = "reader";

  /** 仅从官方 Job 读取已终结的正文。 */
  private final SessionBackend backend;

  /** 持久化分工准入、结果和聚合通知。 */
  private final SuperAgentHost host;

  /** @param items 主任务已经准入的有序分工 */
  record Batch(List<Assignment> items) {
    Batch {
      items = List.copyOf(items);
    }
  }

  static HarnessBundle module(
      SessionBackend backend, SuperAgentHost host, Consumer<Lease> afterWorker) {
    AsyncSubagent reader =
        SubagentDeclaration.async(READER, "只读核对与调研", SuperAgentWorker::builder)
            .includeParentContext(false)
            .wakeOnCompletion(true);
    HarnessAgent.Definition root =
        HarnessAgent.definition(NAME, VERSION, () -> new SuperAgentRouter(backend, host).builder())
            .subagents(List.of(reader));
    HarnessBundle registered = AgentScopeAdapter.forHarness(root).bind(backend, true);
    Registration child = registered.children().getFirst();
    SuperAgentWorker authorized = new SuperAgentWorker(backend, host, child.adapter(), afterWorker);
    Registration guarded = new Registration(child.harness(), child.definitionVersion(), authorized);
    return new HarnessBundle(registered.root(), List.of(guarded), registered.executors());
  }

  private HarnessAgent.Builder builder() {
    String start = DelegatedJobExecutor.START;
    PermissionRule rule = new PermissionRule(start, null, PermissionBehavior.ALLOW, NAME);
    PermissionContextState permissions =
        PermissionContextState.builder()
            .mode(PermissionMode.DONT_ASK)
            .addAllowRule(start, rule)
            .build();
    return SuperAgentWorker.isolated(permissions)
        .name("DontsAppRouter")
        .agentId(NAME)
        .model(this)
        .middleware(this)
        .maxRetries(1)
        .maxIters(4)
        .sysPrompt("仅执行主任务已准入的分工。");
  }

  @Override
  public String getModelName() {
    return NAME;
  }

  @Override
  public Set<ExtensionPoint> activePoints() {
    return Set.of(ExtensionPoint.ON_MODEL_CALL);
  }

  @Override
  public Flux<AgentEvent> onModelCall(
      Agent agent,
      RuntimeContext context,
      ModelCallInput input,
      Function<ModelCallInput, Flux<AgentEvent>> next) {
    HarnessContext current = context.get(HarnessContext.class);
    return next.apply(input).contextWrite(ctx -> ctx.put(HarnessContext.class, current));
  }

  @Override
  public Flux<ChatResponse> stream(
      List<Msg> messages, List<ToolSchema> tools, GenerateOptions options) {
    return Flux.deferContextual(ctx -> Flux.just(route(ctx.get(HarnessContext.class), messages)))
        .subscribeOn(Schedulers.boundedElastic());
  }

  private ChatResponse route(HarnessContext current, List<Msg> messages) {
    ThreadKey thread = current.lease().thread();
    String inputId = current.initialFrame().turn().inputMessageId();
    String turnId = current.lease().turnId();
    List<ContentBlock> calls = new ArrayList<>();
    int index = messages.size();
    while (index > 0 && messages.get(index - 1).getRole() != MsgRole.ASSISTANT) {
      index--;
    }
    // 同一个模型边界可能同时收到多个完成通知和新的准入消息，不重新解释历史轮次。
    for (Msg message : messages.subList(index, messages.size())) {
      Object notice = message.getMetadata().get("backgroundCompletion");
      if (notice != null) {
        BackgroundCompletion completed =
            DurableJson.convert(DurableJson.value(notice), BackgroundCompletion.class);
        report(
            SuperAgentJobs.result(backend, thread, completed.jobId(), completed.child().turnId()));
      } else if (message.getId().equals(inputId)) {
        Batch batch = JsonUtils.fromJson(message.getTextContent(), Batch.class);
        for (Assignment assignment : batch.items()) {
          String id = assignment.childId();
          Job job = SuperAgentJobs.job(thread, turnId, id);
          host.accepted(job);
          Map<String, Object> data =
              Map.of("agent", READER, "task", JsonUtils.toJson(assignment.assignment()));
          calls.add(new ToolUseBlock(id, DelegatedJobExecutor.START, data));
        }
      }
      for (ToolResultBlock result : message.getContentBlocks(ToolResultBlock.class)) {
        if (result.getState() == ToolResultState.ERROR
            || result.getState() == ToolResultState.DENIED) {
          report(
              new Result(
                  SuperAgentJobs.job(thread, turnId, result.getId()), turnId, "failed", "", false));
        }
      }
    }
    if (calls.isEmpty()) {
      TextBlock received = TextBlock.builder().text("received").build();
      calls.add(received);
    }
    return ChatResponse.builder().content(calls).build();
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
