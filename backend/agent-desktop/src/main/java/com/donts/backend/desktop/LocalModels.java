package com.donts.backend.desktop;

import com.donts.backend.agent.application.model.dto.ModelConfiguration;
import com.donts.backend.agent.application.model.dto.ModelExecutionOptions;
import com.donts.backend.agent.application.model.dto.ModelProfileView;
import com.donts.backend.agent.application.model.dto.ModelRequestBinding;
import com.donts.backend.agent.application.model.dto.ModelTokenUsage;
import com.donts.backend.agent.application.model.dto.ModelView;
import com.donts.backend.agent.application.model.port.ModelAccess;
import com.donts.backend.agent.application.model.port.TaskModelRequestPort;
import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.application.task.dto.ExecutionBudgetRemaining;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.application.task.port.TaskBudgetStore;
import com.donts.backend.agent.infrastructure.engine.delegation.ParentRequestReservedException;
import com.donts.backend.common.digest.DigestUtils;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.json.JsonUtils;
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

/** 本轮模型配置、预算和同源推理凭据。只将请求次数、确认结算次数和真实用量合计写回会话。 */
final class LocalModels implements TaskModelRequestPort, TaskBudgetStore, ModelAccess {
  /** 首版每轮最多 24 个模型请求，含压缩和瞬态重试。 */
  private static final int MAX_REQUESTS = 24;

  /** 一轮中原生工具的调用总数上限。 */
  private static final int MAX_TOOLS = 80;

  /** 单次模型上限和超时。 */
  static final ModelExecutionOptions OPTIONS = new ModelExecutionOptions(null, 8192, 180);

  /** 本次运行和持久化围栏。 */
  private final LocalRun run;

  /** 校验工具名与审批分类。 */
  private final CapabilitySnapshot snapshot;

  /** 只包含固定地址和模型名，不含调用凭据。 */
  private final ModelConfiguration config;

  /** 客户端从系统安全存储取得，只在本轮内存中使用。 */
  private final String apiKey;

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

  /** 本轮响应和推理签名的指纹，不能跨模型和进程复用。 */
  private final Set<String> context = new HashSet<>();

  LocalModels(LocalRun run, CapabilitySnapshot snapshot, Conversation.Input input, String apiKey) {
    this.run = run;
    this.prior = run.turn();
    this.snapshot = snapshot;
    this.apiKey = apiKey;
    boolean gemini = "gemini".equals(input.provider());
    this.config =
        ModelConfiguration.builder()
            .id(input.operationId())
            .ownerId(run.lease().ownerId())
            .revision(1)
            .enabled(true)
            .apiStyle(gemini ? "gemini" : "responses")
            .baseUrl(
                gemini ? "https://generativelanguage.googleapis.com" : "https://api.openai.com/v1")
            .modelName(input.model())
            .build();
  }

  @Override
  public Optional<ModelConfiguration> pinned(String owner, String version) {
    if (!config.ownerId().equals(owner) || !config.id().equals(version) || !run.keepWorking()) {
      return Optional.empty();
    }
    return Optional.of(config);
  }

  @Override
  public String key(ModelConfiguration value) {
    run.requireWorking(run.lease());
    if (config != value) {
      throw new DesktopFailure(DesktopFailure.AUTH);
    }
    return apiKey;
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
            .id(config.id())
            .modelName(config.modelName())
            .enabled(true)
            .options(OPTIONS)
            .build();
    return Optional.of(profile);
  }

  @Override
  public Optional<ModelExecutionOptions> currentEffectiveOptions(RunLease lease) {
    run.requireWorking(lease);
    return Optional.of(OPTIONS);
  }

  @Override
  public synchronized ModelRequestBinding beginRequest(
      RunLease lease, String requestId, boolean hasImages) {
    if (active != null || hasImages) {
      throw new DesktopFailure(DesktopFailure.INVALID);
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
      reserveDelegatedModel(lease, requestId, OPTIONS.maxOutputTokens());
    } else {
      reserveModel(lease, requestId, OPTIONS.maxOutputTokens());
    }
    ModelView model =
        new ModelView(config.id(), config.modelName(), config.id(), true, config.apiStyle());
    return ModelRequestBinding.builder()
        .ownerId(lease.ownerId())
        .taskId(lease.taskId())
        .runId(lease.runId())
        .selectionRevision(1)
        .requestId(requestId)
        .contextSource(config.id())
        .dispatchAllowed(true)
        .model(model)
        .options(OPTIONS)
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
  public synchronized boolean canReserveOutputTokens(RunLease lease, int maxOutput) {
    ExecutionBudgetRemaining budget = remaining(lease);
    return maxOutput > 0
        && maxOutput <= OPTIONS.maxOutputTokens()
        && budget.modelRequests() > 0
        && budget.activeMillis() >= ModelExecutionOptions.MIN_ACTIVE_MILLIS;
  }

  @Override
  public synchronized void reserveModel(RunLease lease, String operationId, int maxOutput) {
    if (!canReserveOutputTokens(lease, maxOutput)) {
      if (prior.requests() + reservations.size() >= MAX_REQUESTS) {
        throw new BusinessException(ErrorCode.AGENT_BUDGET_EXHAUSTED);
      }
      throw new DesktopFailure(DesktopFailure.TIMEOUT);
    }
    if (!reservations.add(operationId)) {
      throw new DesktopFailure(DesktopFailure.INVALID);
    }
    meter();
  }

  @Override
  public synchronized void reserveDelegatedModel(
      RunLease lease, String operationId, int maxOutput) {
    // 检查与预留共用同一把锁，多个并发子任务和压缩均不得消耗最后一次父回答。
    if (remaining(lease).modelRequests() <= 1) {
      throw new ParentRequestReservedException();
    }
    reserveModel(lease, operationId, maxOutput);
  }

  synchronized void onChildReceipt(String requestId, Consumer<ModelTokenUsage> listener) {
    if (!reservations.contains(requestId)
        || childReceipts.putIfAbsent(requestId, listener) != null) {
      throw new DesktopFailure(DesktopFailure.INVALID);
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
      RunLease lease,
      String name,
      String callId,
      String hash,
      boolean ask,
      boolean trustedRecovery) {
    run.requireWorking(lease);
    if (!snapshot.toolNames().contains(name)
        || ask != snapshot.askToolNames().contains(name)
        || trustedRecovery
        || callId == null
        || callId.isBlank()
        || tools.contains(callId)) {
      throw new DesktopFailure(DesktopFailure.INVALID);
    }
    if (prior.toolCount() + tools.size() >= MAX_TOOLS) {
      throw new BusinessException(ErrorCode.AGENT_BUDGET_EXHAUSTED);
    }
    tools.add(callId);
    meter();
  }

  private String fingerprint(String kind, Object value) {
    return DigestUtils.sha256Hex(JsonUtils.toCanonicalJson(List.of(kind, value)));
  }

  @Override
  public synchronized boolean allowsPrivateContext(
      RunLease lease, ModelRequestBinding binding, String kind, Object value) {
    return run.keepWorking()
        && lease.equals(run.lease())
        && config.id().equals(binding.contextSource())
        && value != null
        && context.contains(fingerprint(kind, value));
  }

  @Override
  public synchronized void rememberPrivateContext(
      RunLease lease, ModelRequestBinding binding, String kind, Object value) {
    if (run.keepWorking()
        && lease.equals(run.lease())
        && config.id().equals(binding.contextSource())
        && value != null) {
      context.add(fingerprint(kind, value));
    }
  }
}
