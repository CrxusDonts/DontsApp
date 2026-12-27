package com.donts.backend.agent.infrastructure.engine.model;

import com.donts.backend.agent.application.model.dto.ModelRequestBinding;
import com.donts.backend.agent.application.model.dto.ModelTokenUsage;
import com.donts.backend.agent.infrastructure.engine.observability.LangfuseUsageDetails;
import io.agentscope.core.model.ChatResponse;
import io.agentscope.core.model.ChatUsage;
import java.util.function.Consumer;
import lombok.AccessLevel;
import lombok.Getter;
import lombok.RequiredArgsConstructor;

/** 一次派发持有一份用量回执。远程推理仅信任账号服务的终态，供应商适配器在服务端核对原始响应。 */
@RequiredArgsConstructor
public class ModelRequestObservation {
  /** 绑定预算预留和实际调用的请求。 */
  @Getter(AccessLevel.PROTECTED)
  private final ModelRequestBinding binding;

  /** 按原请求结算可信用量。 */
  private final Consumer<ModelTokenUsage> settleUsage;

  /** 正常终止、取消与失败共享一次结算机会。 */
  private boolean finished;

  /** 追踪展示的用量。流式片段中的数字不能单独构成结算凭据。 */
  private LangfuseUsageDetails.TokenBreakdown breakdown;

  /** 只有供应商发送端知道原始模型名，其余宿主由 Runtime 读取模型声明。 */
  public String rawRequestedModel() {
    return null;
  }

  public String rawResponseModel() {
    return null;
  }

  public String transport() {
    return binding.model() == null ? null : binding.model().apiStyle();
  }

  public synchronized LangfuseUsageDetails.TokenBreakdown tokenBreakdown() {
    return breakdown;
  }

  public synchronized void acceptResponse(ChatResponse response) {
    if (!finished && response != null && response.getUsage() != null) {
      ChatUsage usage = response.getUsage();
      breakdown =
          new LangfuseUsageDetails.TokenBreakdown(
              usage.getInputTokens(),
              usage.getOutputTokens(),
              usage.getCachedTokens(),
              usage.getReasoningTokens());
    }
  }

  /** 账号服务已完成上游终态校验。本机对每次派发最多接受一份用量回执。 */
  public final synchronized void acceptReceipt(ModelTokenUsage usage) {
    if (usage != null && usage.isTrustworthy() && claimTerminal()) {
      breakdown =
          new LangfuseUsageDetails.TokenBreakdown(
              usage.inputTokens(), usage.outputTokens(), usage.cachedTokens(), null);
      settle(usage);
    }
  }

  protected final synchronized boolean claimTerminal() {
    if (finished) {
      return false;
    }
    finished = true;
    return true;
  }

  protected final void settle(ModelTokenUsage usage) {
    settleUsage.accept(usage);
  }

  public void complete() {
    claimTerminal();
  }

  public void fail(Throwable failure) {
    claimTerminal();
  }

  public void cancel() {
    claimTerminal();
  }
}
