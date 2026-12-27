package com.donts.backend.agent.infrastructure.engine.superagent;

import com.donts.backend.agent.domain.task.delegation.DelegatedAssignment;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Job;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Worker;
import io.agentscope.core.agent.Agent;
import io.agentscope.core.agent.RuntimeContext;
import io.agentscope.core.event.AgentEvent;
import io.agentscope.core.journal.InvocationRecorder;
import io.agentscope.core.message.Msg;
import io.agentscope.core.middleware.ActingInput;
import io.agentscope.core.middleware.AgentInput;
import io.agentscope.core.middleware.MiddlewareBase;
import io.agentscope.core.middleware.ModelCallInput;
import java.time.Duration;
import java.time.Instant;
import java.util.Set;
import java.util.concurrent.CancellationException;
import java.util.function.Function;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;
import reactor.core.scheduler.Schedulers;

/**
 * @param host 从持久化业务身份核实分工权限
 * @param job 该次领取绑定的分工
 * @param turnId 当前追加指令所属回合
 * @param worker 当前限时资源，在本次实际执行退出后释放
 */
record WorkerInvocation(SuperAgentHost host, Job job, String turnId, Worker worker)
    implements MiddlewareBase {
  /** 已超过宿主冻结的绝对截止时刻。 */
  private static final String EXPIRED = "Reader deadline reached";

  @Override
  public Set<ExtensionPoint> activePoints() {
    return Set.of(
        ExtensionPoint.ON_AGENT,
        ExtensionPoint.ON_MODEL_CALL,
        ExtensionPoint.ON_ACTING,
        ExtensionPoint.ON_AGENT_FINISH);
  }

  @Override
  public Flux<AgentEvent> onAgent(
      Agent agent,
      RuntimeContext context,
      AgentInput input,
      Function<AgentInput, Flux<AgentEvent>> next) {
    Duration remaining = Duration.between(Instant.now(), worker.deadline());
    if (!remaining.isPositive()) {
      return Flux.error(new IllegalStateException(EXPIRED));
    }
    Mono<Void> expired = Mono.delay(remaining).then(Mono.error(new IllegalStateException(EXPIRED)));
    return next.apply(input).takeUntilOther(expired).contextWrite(worker.trace());
  }

  @Override
  public Flux<AgentEvent> onModelCall(
      Agent agent,
      RuntimeContext context,
      ModelCallInput input,
      Function<ModelCallInput, Flux<AgentEvent>> next) {
    return Flux.defer(
            () -> {
              checkActive();
              int iteration =
                  InvocationRecorder.from(context).executionPosition().reasoningIteration() + 1;
              if (iteration > DelegatedAssignment.MAX_ITERATIONS) {
                return Flux.error(new IllegalStateException("Reader iteration limit reached"));
              }
              host.progress(job, turnId, iteration);
              return next.apply(input);
            })
        .subscribeOn(Schedulers.boundedElastic());
  }

  @Override
  public Flux<AgentEvent> onActing(
      Agent agent,
      RuntimeContext context,
      ActingInput input,
      Function<ActingInput, Flux<AgentEvent>> next) {
    return Flux.defer(
            () -> {
              checkActive();
              return next.apply(input);
            })
        .subscribeOn(Schedulers.boundedElastic());
  }

  @Override
  public Mono<Void> onAgentFinish(Agent agent, RuntimeContext context, Msg result) {
    Object status = result.getMetadata().get("openai.response.status");
    if (status != null && !"completed".equals(status)) {
      return Mono.error(new IllegalStateException("Incomplete reader response"));
    }
    return Mono.empty();
  }

  private void checkActive() {
    if (!host.active(job)) {
      throw new CancellationException("Reader no longer active");
    }
    if (!Instant.now().isBefore(worker.deadline())) {
      throw new IllegalStateException(EXPIRED);
    }
  }
}
