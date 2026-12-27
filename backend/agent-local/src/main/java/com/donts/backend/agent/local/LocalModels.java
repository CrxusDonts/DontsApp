package com.donts.backend.agent.local;

import com.donts.backend.agent.application.model.dto.ModelExecutionOptions;
import com.donts.backend.agent.application.model.dto.ModelProfileView;
import com.donts.backend.agent.application.model.dto.ModelRequestBinding;
import com.donts.backend.agent.application.model.dto.ModelTokenUsage;
import com.donts.backend.agent.application.model.dto.ModelView;
import com.donts.backend.agent.application.model.port.TaskModelRequestPort;
import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.application.task.dto.ExecutionBudgetRemaining;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.application.task.port.TaskBudgetStore;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import java.time.Duration;
import java.time.Instant;
import java.util.Collection;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.function.Consumer;

/** 本机只持有任务冻结的公开模型选择、预算及同源上下文回执。 */
final class LocalModels implements TaskModelRequestPort, TaskBudgetStore {
  /** 首版每轮最多 24 个模型请求，含压缩和瞬态重试。 */
  private static final int MAX_REQUESTS = 24;

  /** 一轮中原生工具的调用总数上限。 */
  private static final int MAX_TOOLS = 80;

  /** 本次运行和持久化围栏。 */
  private final LocalRun run;

  /** 校验工具名与审批分类。 */
  private final CapabilitySnapshot snapshot;

  /** 父回合、只读分工和恢复操作沿用同一模型版本及执行选项。 */
  private final LocalModel config;

  /** 重启后沿用已消耗的原始额度，包括用量未知的请求。 */
  private final Conversation.Turn prior;

  /** 本轮已预留的请求。 */
  private final Set<String> reservations = new HashSet<>();

  /** 主请求串行在途标记，允许压缩派生调用。 */
  private String active;

  /** 已结算的用量按 requestId 去重。 */
  private final Map<String, ModelTokenUsage> receipts = new HashMap<>();

  /** 仅在父账本确认一笔实际用量时通知所属分工。 */
  private final Map<String, Consumer<ModelTokenUsage>> childReceipts = new HashMap<>();

  /** 记录同一工具调用，禁止改参重放。 */
  private final Set<String> tools = new HashSet<>();

  /** 私有上下文的来源凭证只在原操作有效。 */
  private final SqliteModelContext context;

  LocalModels(LocalRun run, CapabilitySnapshot snapshot) {
    this.run = run;
    this.prior = run.turn();
    this.snapshot = snapshot;
    this.context = new SqliteModelContext(run);
    this.config = prior.input().model();
  }

  @Override
  public boolean supportsVision(RunLease lease) {
    return false;
  }

  @Override
  public Optional<ModelProfileView> currentProfile(RunLease lease) {
    run.requireWorking(lease);
    ModelProfileView profile =
        ModelProfileView.builder()
            .id(config.profileId())
            .configurationVersionId(config.version())
            .modelName(config.modelName())
            .enabled(true)
            .options(config.options())
            .effectiveSupportedEfforts(config.effectiveSupportedEfforts())
            .build();
    return Optional.of(profile);
  }

  @Override
  public Optional<ModelExecutionOptions> currentEffectiveOptions(RunLease lease) {
    run.requireWorking(lease);
    return Optional.of(config.options());
  }

  @Override
  public synchronized ModelRequestBinding beginRequest(
      RunLease lease, String requestId, boolean hasImages) {
    if (active != null || hasImages) {
      throw new LocalFailure(LocalFailure.INVALID);
    }
    ModelRequestBinding binding = bind(lease, requestId, false);
    active = requestId;
    return binding;
  }

  @Override
  public synchronized ModelRequestBinding beginDelegatedRequest(RunLease lease, String requestId) {
    return bind(lease, requestId, true);
  }

  private ModelRequestBinding bind(RunLease lease, String requestId, boolean delegated) {
    ExecutionBudgetRemaining budget = remaining(lease);
    if (delegated) {
      reserveDelegatedModel(lease, requestId, config.options().maxOutputTokens());
    } else {
      reserveModel(lease, requestId, config.options().maxOutputTokens());
    }
    ModelView model =
        new ModelView(
            config.profileId(), config.modelName(), config.version(), true, config.apiStyle());
    return ModelRequestBinding.builder()
        .ownerId(lease.ownerId())
        .taskId(lease.taskId())
        .runId(lease.runId())
        .selectionRevision(1)
        .requestId(requestId)
        .contextSource(config.version())
        .dispatchAllowed(true)
        .model(model)
        .options(config.options())
        .remaining(budget)
        .build();
  }

  @Override
  public synchronized void endRequest(RunLease lease, String requestId) {
    if (run.lease().equals(lease) && requestId.equals(active)) {
      active = null;
    }
  }

  @Override
  public synchronized ExecutionBudgetRemaining remaining(RunLease lease) {
    run.requireWorking(lease);
    long millis = Duration.between(Instant.now(), run.deadline()).toMillis();
    return new ExecutionBudgetRemaining(
        millis, MAX_REQUESTS - prior.requests() - reservations.size());
  }

  @Override
  public synchronized void reserveModel(RunLease lease, String operationId, int maxOutput) {
    reserve(lease, operationId, maxOutput, ModelCall.MAIN);
  }

  @Override
  public synchronized void reserveDelegatedModel(
      RunLease lease, String operationId, int maxOutput) {
    reserve(lease, operationId, maxOutput, ModelCall.DERIVED);
  }

  private void reserve(RunLease lease, String operationId, int maxOutput, ModelCall call) {
    ExecutionBudgetRemaining budget = remaining(lease);
    int perCall = config.options().maxOutputTokens();
    if (maxOutput > perCall) {
      throw new LocalFailure(LocalFailure.INVALID);
    }
    // 本机按请求次数设限，每次请求都配有固定输出上限。重启时未结算的请求也已计入。
    call.require(budget, maxOutput, (long) budget.modelRequests() * perCall);
    if (!reservations.add(operationId)) {
      throw new LocalFailure(LocalFailure.INVALID);
    }
    meter();
  }

  synchronized void onChildReceipt(String requestId, Consumer<ModelTokenUsage> listener) {
    if (!reservations.contains(requestId)
        || childReceipts.putIfAbsent(requestId, listener) != null) {
      throw new LocalFailure(LocalFailure.INVALID);
    }
  }

  @Override
  public synchronized void settle(RunLease lease, String requestId, ModelTokenUsage usage) {
    if (!lease.equals(run.lease())
        || !reservations.contains(requestId)
        || usage == null
        || !usage.isTrustworthy()) {
      return;
    }
    if (receipts.putIfAbsent(requestId, usage) == null) {
      meter();
      Consumer<ModelTokenUsage> listener = childReceipts.remove(requestId);
      if (listener != null) {
        listener.accept(usage);
      }
    }
  }

  private void meter() {
    ModelTokenUsage used = total(receipts.values());
    run.meter(
        prior.requests() + reservations.size(),
        prior.settled() + receipts.size(),
        add(prior.usage(), used),
        prior.toolCount() + tools.size());
  }

  static ModelTokenUsage add(ModelTokenUsage before, ModelTokenUsage current) {
    return before == null ? current : current == null ? before : total(List.of(before, current));
  }

  static ModelTokenUsage total(Collection<ModelTokenUsage> receipts) {
    int input = 0;
    int output = 0;
    int cached = 0;
    for (ModelTokenUsage usage : receipts) {
      input += usage.inputTokens();
      output += usage.outputTokens();
      cached += usage.cachedTokens();
    }
    return receipts.isEmpty() ? null : new ModelTokenUsage(input, output, cached);
  }

  @Override
  public void settleDelegated(RunLease lease, String requestId, ModelTokenUsage usage) {
    settle(lease, requestId, usage);
  }

  @Override
  public void settleModel(RunLease lease, String id, int input, int output, int cached) {
    settle(lease, id, new ModelTokenUsage(input, output, cached));
  }

  @Override
  public synchronized void reserveTool(
      RunLease lease, String name, String callId, String hash, boolean ask) {
    run.requireWorking(lease);
    if (!snapshot.toolNames().contains(name)
        || ask != snapshot.askToolNames().contains(name)
        || callId == null
        || callId.isBlank()
        || tools.contains(callId)) {
      throw new LocalFailure(LocalFailure.INVALID);
    }
    if (prior.toolCount() + tools.size() >= MAX_TOOLS) {
      throw new BusinessException(ErrorCode.AGENT_BUDGET_EXHAUSTED);
    }
    tools.add(callId);
    meter();
  }

  @Override
  public synchronized boolean allowsPrivateContext(
      RunLease lease, ModelRequestBinding binding, String kind, Object value) {
    return run.keepWorking()
        && lease.equals(run.lease())
        && config.version().equals(binding.contextSource())
        && value != null
        && context.matches(kind, value);
  }

  @Override
  public synchronized void rememberPrivateContext(
      RunLease lease, ModelRequestBinding binding, String kind, Object value) {
    if (run.keepWorking()
        && lease.equals(run.lease())
        && config.version().equals(binding.contextSource())
        && value != null) {
      context.remember(kind, value);
    }
  }
}
