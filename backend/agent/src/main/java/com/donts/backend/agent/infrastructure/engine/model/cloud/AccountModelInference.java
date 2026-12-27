package com.donts.backend.agent.infrastructure.engine.model.cloud;

import com.donts.backend.agent.application.execution.dto.IncompleteModelOutputException;
import com.donts.backend.agent.application.model.cloud.ModelInference;
import com.donts.backend.agent.application.model.cloud.ModelProfiles;
import com.donts.backend.agent.application.model.dto.*;
import com.donts.backend.agent.infrastructure.engine.ModelDeadlines;
import com.donts.backend.agent.infrastructure.engine.model.*;
import com.donts.backend.agent.infrastructure.engine.model.provider.AgentModelFactory;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.validation.UuidValidator;
import com.donts.backend.identity.api.ExecutionIdentity.SessionReference;
import io.agentscope.core.message.Msg;
import io.agentscope.core.model.ChatResponse;
import io.agentscope.core.model.ExecutionConfig;
import io.agentscope.core.model.GenerateOptions;
import io.agentscope.core.model.Model;
import io.agentscope.core.model.ToolSchema;
import java.time.Duration;
import java.util.List;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.TimeoutException;
import java.util.concurrent.atomic.AtomicReference;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Component;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;
import reactor.core.scheduler.Scheduler;

/** 与云端任务共用模型目录、并发许可和供应商调用。此处没有对话仓储或工具执行入口。 */
@Component
@RequiredArgsConstructor
@Slf4j
public final class AccountModelInference implements ModelInference {
  /** 账号配置、会话撤销与归档校验。 */
  private final ModelProfiles profiles;

  /** 在服务端解密并配置上游。 */
  private final AgentModelFactory models;

  /** 与其他交互请求共享准入。 */
  private final AgentModelGate gate;

  /** 隔离数据库访问和阻塞式 SDK。 */
  private final Scheduler agentBlockingScheduler;

  @Override
  public Flux<ModelStreamEvent> generate(SessionReference session, ModelInvocation request) {
    UuidValidator.requireCanonical(request.profileId());
    UuidValidator.requireCanonical(request.version());
    if (request.messages() == null
        || request.messages().isEmpty()
        || request.tools() == null
        || request.limits() == null
        || request.limits().maxOutputTokens() < 1
        || request.limits().timeoutMillis() < ModelExecutionOptions.MIN_ACTIVE_MILLIS) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    return Flux.usingWhen(
            gate.acquire().timeout(SelectedTaskModel.MODEL_GATE_WAIT_TIMEOUT),
            ignored ->
                Flux.defer(() -> dispatch(session, request)).subscribeOn(agentBlockingScheduler),
            permit -> Mono.fromRunnable(permit::close))
        .onErrorResume(error -> Mono.just(failure(error, null)));
  }

  private Flux<ModelStreamEvent> dispatch(SessionReference session, ModelInvocation request) {
    List<Msg> messages = ModelExchange.messages(request);
    List<ToolSchema> tools = ModelExchange.tools(request);
    ModelRequestBinding binding = profiles.bindInvocation(session, request);
    ModelExecutionOptions policy = binding.options();
    long millis =
        Math.min(policy.requestTimeoutSeconds() * 1000L, request.limits().timeoutMillis());
    Duration deadline = Duration.ofMillis(millis);
    ExecutionConfig execution = ExecutionConfig.builder().maxAttempts(1).timeout(deadline).build();
    GenerateOptions options =
        GenerateOptions.builder()
            .maxTokens(policy.maxOutputTokens())
            .reasoningEffort(policy.reasoningEffort())
            .parallelToolCalls(request.limits().parallelToolCalls())
            .executionConfig(execution)
            .build();
    AtomicReference<ModelTokenUsage> usage = new AtomicReference<>();
    ModelProtocol protocol = models.providerProtocol().orElseThrow();
    ModelRequestObservation observation = protocol.observe(binding, usage::set);
    Model model = models.createBound(binding, observation);
    Flux<ChatResponse> provider = protocol.stream(model, messages, tools, options, observation);
    // 本机结算任务预算，服务端汇总账号用量。两者采用同一份可信终态回执。
    return ModelDeadlines.enforce(provider, deadline, policy.idleDeadline(millis))
        .doOnCancel(observation::cancel)
        .doOnError(observation::fail)
        .doOnComplete(observation::complete)
        .map(ModelExchange::chunk)
        .concatWith(Mono.defer(() -> terminal(binding, ModelStreamEvent.complete(usage.get()))))
        .onErrorResume(error -> terminal(binding, failure(error, usage.get())));
  }

  private Mono<ModelStreamEvent> terminal(ModelRequestBinding binding, ModelStreamEvent event) {
    if (event.usage() == null) {
      return Mono.just(event);
    }
    // 只将数据库写入切到阻塞线程。统计失败时保留未知用量，避免客户端误判调用失败后再次付费。
    return Mono.fromRunnable(() -> profiles.settleInvocation(binding, event.usage()))
        .subscribeOn(agentBlockingScheduler)
        .onErrorResume(
            error -> {
              log.warn(
                  "本机模型用量结算失败，requestId={}，类别={}",
                  binding.requestId(),
                  error.getClass().getSimpleName());
              return Mono.empty();
            })
        .thenReturn(event);
  }

  private static ModelStreamEvent failure(Throwable error, ModelTokenUsage usage) {
    if (error instanceof BusinessException business) {
      return ModelStreamEvent.error(
          switch (business.getCode()) {
            case UNAUTHENTICATED -> "model_auth";
            case REVISION_CONFLICT, NOT_FOUND, AGENT_MODEL_UNAVAILABLE -> "model_changed";
            case RATE_LIMITED -> "busy";
            default -> "model_unavailable";
          });
    }
    if (error instanceof TimeoutException || error instanceof RejectedExecutionException) {
      return ModelStreamEvent.error("busy");
    }
    if (ContextOverflowDetector.isContextOverflow(error)) {
      return ModelStreamEvent.error("context_overflow");
    }
    Integer status = TaskModelStreamGuard.inspectFailure(error).httpStatus();
    if (Integer.valueOf(401).equals(status) || Integer.valueOf(403).equals(status)) {
      return ModelStreamEvent.error("model_auth");
    }
    if (TaskModelStreamGuard.isTransientZeroOutputError(error)) {
      return ModelStreamEvent.error("transient");
    }
    IncompleteModelOutputException incomplete =
        IncompleteModelOutputException.findIn(TaskModelStreamGuard.classifyTransportError(error));
    if (incomplete != null) {
      ModelStreamEvent.Failure failure =
          new ModelStreamEvent.Failure(
              "incomplete", incomplete.getReason(), incomplete.isToolOutput());
      return new ModelStreamEvent("error", null, usage, failure);
    }
    return ModelStreamEvent.error("model_unavailable");
  }
}
