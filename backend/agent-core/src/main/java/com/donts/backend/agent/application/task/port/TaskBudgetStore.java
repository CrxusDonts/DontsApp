package com.donts.backend.agent.application.task.port;

import com.donts.backend.agent.application.conversation.dto.ConversationPromptCacheUsage;
import com.donts.backend.agent.application.model.dto.ModelExecutionOptions;
import com.donts.backend.agent.application.task.ParentRequestReservedException;
import com.donts.backend.agent.application.task.dto.ExecutionBudgetRemaining;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import java.time.Duration;

/**
 * 任务执行预算（活跃时间、模型请求、输出 token、工具调用）的单一职责持久化端口。
 */
public interface TaskBudgetStore {
  /** 后台分工与自动压缩共用派生额度。是否预留主回答只由请求用途决定，与是否存在分工 ID 无关。 */
  enum ModelCall {
    /** 用户发起的主回合及后台结果唤醒后的同任务接续。 */
    MAIN(0),
    /** 后台读模型与任务内自动压缩。 */
    DERIVED(1);

    /** 此次申请之后，必须留给原任务主模型的完整请求数。 */
    private final int reserved;

    ModelCall(int reserved) {
      this.reserved = reserved;
    }

    /** 供宿主在同一预算周期内执行原子扣减。 */
    public int requestLimit(int limit) {
      return limit > reserved ? limit - reserved : 0;
    }

    /** 不足一次 SDK 请求的活跃时间时，连主模型也不能再发起调用。 */
    public boolean canStart(ExecutionBudgetRemaining remaining) {
      return remaining != null
          && remaining.activeMillis() >= ModelExecutionOptions.MIN_ACTIVE_MILLIS
          && requestLimit(remaining.modelRequests()) > 0;
    }

    /** 请求绑定记录的是扣减前读数。重试还需减去本次请求和退避时间，随后仍须原子预留。 */
    public boolean canRetry(ExecutionBudgetRemaining before, Duration delay) {
      return canStart(before)
          && requestLimit(before.modelRequests()) > 1
          && before.activeMillis() - ModelExecutionOptions.MIN_ACTIVE_MILLIS >= delay.toMillis();
    }

    /** 扣减前区分真实耗尽与仅剩主回答额度。后者允许自动压缩跳过，让主模型继续。 */
    public void require(ExecutionBudgetRemaining remaining, int maxOutput, long outputLeft) {
      if (maxOutput < 1) {
        throw new BusinessException(ErrorCode.INVALID_INPUT);
      }
      if (!MAIN.canStart(remaining) || maxOutput > outputLeft) {
        throw new BusinessException(ErrorCode.AGENT_BUDGET_EXHAUSTED);
      }
      if (!canStart(remaining) || (long) maxOutput * (reserved + 1) > outputLeft) {
        throw new ParentRequestReservedException();
      }
    }
  }

  /**
   * 在租约围栏内查询当前预算周期的剩余活跃时间与剩余模型请求次数。
   *
   * @param lease 当前运行租约
   * @return 剩余预算视图
   */
  ExecutionBudgetRemaining remaining(RunLease lease);

  /**
   * 以纯只读查询核验租约活跃性并返回剩余预算（严禁悲观行锁），供后台守护通道高频轮询。
   *
   * @param lease 当前运行租约
   * @return 剩余预算视图
   */
  default ExecutionBudgetRemaining remainingReadOnly(RunLease lease) {
    return remaining(lease);
  }

  /**
   * 按幂等操作标识预留一次模型请求及最大输出 token 预算，并闭合先前的流式消息。
   *
   * @param lease 当前运行租约
   * @param operationId 模型请求幂等标识
   * @param maxOutput 本次请求预留的最大输出 token 数
   */
  void reserveModel(RunLease lease, String operationId, int maxOutput);

  /** 分工和自动压缩使用原任务预算，预留一次完整主回答，不切换父模型流消息或当前动作。 */
  void reserveDelegatedModel(RunLease lease, String operationId, int maxOutput);

  /**
   * 使用模型实际返回的完整用量结算原预留记录；未知或非法用量不得调用覆盖。
   *
   * @param lease 当前运行租约
   * @param operationId 模型请求幂等标识
   * @param inputTokens 实际输入 token 数
   * @param outputTokens 实际输出 token 数
   * @param cachedTokens 命中缓存的输入 token 数
   */
  void settleModel(
      RunLease lease, String operationId, int inputTokens, int outputTokens, int cachedTokens);

  /**
   * 结算子任务或任务内压缩等派生模型调用的真实用量，不刷新父会话的主上下文占用计量表。
   *
   * @param lease 当前运行租约
   * @param operationId 模型请求幂等标识
   * @param inputTokens 实际输入 token 数
   * @param outputTokens 实际输出 token 数
   * @param cachedTokens 命中缓存的输入 token 数
   */
  default void settleDelegatedModel(
      RunLease lease, String operationId, int inputTokens, int outputTokens, int cachedTokens) {
    settleModel(lease, operationId, inputTokens, outputTokens, cachedTokens);
  }

  /**
   * 为一次工具调用校验参数摘要并按规则预留工具预算；恢复已批准的同调用不重复扣费。
   *
   * @param lease 当前运行租约
   * @param toolName 精确工具名称
   * @param callId 工具调用标识
   * @param inputHash 规范化参数的 SHA-256 摘要
   * @param ask 是否属于需要用户批准或回复的工具
   * @param trustedRecovery 是否处于受信任断点恢复回放路径
   */
  void reserveTool(
      RunLease lease,
      String toolName,
      String callId,
      String inputHash,
      boolean ask,
      boolean trustedRecovery);

  /**
   * 聚合指定会话全部已结算且有效输入 token 为正的模型请求 Prompt 缓存命中统计；无有效已结算请求时返回 null。
   *
   * @param ownerId 可信账号标识
   * @param conversationId 会话标识
   * @return 缓存命中统计视图，尚无有效请求时为 null
   */
  default ConversationPromptCacheUsage promptCacheUsage(String ownerId, String conversationId) {
    return null;
  }
}
