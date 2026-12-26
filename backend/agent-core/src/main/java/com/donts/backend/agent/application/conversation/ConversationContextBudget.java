package com.donts.backend.agent.application.conversation;

import com.donts.backend.agent.application.conversation.dto.ConversationContextBreakdown;
import com.donts.backend.agent.application.conversation.dto.ConversationContextUsage;
import com.donts.backend.agent.application.conversation.dto.ConversationLastCompactionView;
import com.donts.backend.agent.application.conversation.dto.ConversationPromptCacheUsage;
import com.donts.backend.agent.application.model.ModelContextWindowPolicy;
import com.donts.backend.agent.application.model.ModelContextWindowPolicy.ResolvedWindow;
import com.donts.backend.agent.application.model.dto.ModelExecutionOptions;
import com.donts.backend.agent.domain.task.model.ConversationDigest;
import com.donts.backend.agent.domain.task.model.ConversationExchange;
import com.donts.backend.agent.domain.task.model.HistoryWindow;
import java.time.Instant;
import lombok.Builder;

/**
 * 两个执行端都以真正送给模型的历史窗口计算占用。最近一次实测输入优先，累积费用不当成在途上下文。
 *
 * @param modelName 本次生效的模型名称
 * @param options 生效模型的窗口与输出参数
 * @param workingSet 当前工作引用及材料的估计占用
 * @param hasActiveTask 是否仍有执行、排队或等待确认的工作
 * @param estimatedCurrent 任务内容与工具轨迹的估算 token 数
 * @param exactInputRaw 当前请求供应商确认的单次输入 token 数，无实测时为空
 * @param lastCompaction 最近已落库的会话摘要统计
 * @param promptCache 当前会话累计实际缓存用量
 */
@Builder
public record ConversationContextBudget(
    String modelName,
    ModelExecutionOptions options,
    int workingSet,
    boolean hasActiveTask,
    int estimatedCurrent,
    Long exactInputRaw,
    ConversationLastCompactionView lastCompaction,
    ConversationPromptCacheUsage promptCache) {
  /** 系统提示词与标准内置工具定义的常驻基准 token 占用。 */
  public static final int SYSTEM_AND_TOOLS_TOKENS = 2_800;

  /** 计量模式编码：来自单次模型尝试的真实服务端上报输入 token。 */
  public static final String MODE_EXACT = "exact";

  /** 计量模式编码：按 UTF-8 / CJK 混合文本规则估算。 */
  public static final String MODE_ESTIMATED = "estimated";

  /** 不可压缩原因：存在活动任务（运行、排队、停止中或待确认）。 */
  public static final String REASON_ACTIVE_TASK = "当前有任务运行、排队或等待确认，完成后可压缩上下文";

  /** 不可压缩原因：上次压缩后尚无新的终态对话轮次。 */
  public static final String REASON_NO_NEW_TURNS = "距上次压缩后暂无新的已完成对话";

  /** 不可压缩原因：当前会话尚无任何可压缩的终态对话历史。 */
  public static final String REASON_NO_HISTORY = "当前暂无可压缩的对话历史";

  /** ASCII / 拉丁字符的近似字符/token 换算比例。 */
  private static final double ASCII_CHARS_PER_TOKEN = 4.0;

  /** 非 ASCII / CJK 码点的近似码点/token 换算比例。 */
  private static final double NON_ASCII_CHARS_PER_TOKEN = 1.5;

  /** 仅已知字符数（无原始文本）时的中英混合字符/token 换算比例。 */
  private static final double MIXED_CHARS_PER_TOKEN = 2.5;

  /**
   * @param historyWindow 历史原文、摘要及摘要锚点后省略的轮数
   * @return 上下文窗口用量与手动压缩可用性
   */
  public ConversationContextUsage usage(HistoryWindow historyWindow) {
    ResolvedWindow windowSpec = ModelContextWindowPolicy.resolveForMeter(modelName, options);
    int compactableTurns = historyWindow.omitted() + historyWindow.exchanges().size();
    int systemAndTools = SYSTEM_AND_TOOLS_TOKENS;
    int compactionSummary = estimateTokens(historyWindow.compactionSummary());
    int history = estimateHistoryTokens(historyWindow);
    int baseTokens =
        Math.clamp(
            (long) systemAndTools + compactionSummary + history + workingSet, 0, Integer.MAX_VALUE);

    String estimationMode = MODE_ESTIMATED;
    int currentTask = 0;
    int usedTokens;
    ConversationContextBreakdown breakdown;
    if (exactInputRaw != null) {
      int exactInput = Math.clamp(exactInputRaw, 0, Integer.MAX_VALUE);
      estimationMode = MODE_EXACT;
      usedTokens = exactInput;
      if (exactInput >= baseTokens) {
        currentTask = exactInput - baseTokens;
        breakdown =
            ConversationContextBreakdown.builder()
                .systemAndTools(systemAndTools)
                .compactionSummary(compactionSummary)
                .history(history)
                .workingSet(workingSet)
                .currentTask(currentTask)
                .build();
      } else {
        breakdown =
            reconcileExactBreakdown(
                exactInput, systemAndTools, compactionSummary, history, workingSet);
      }
    } else {
      currentTask = estimatedCurrent;
      usedTokens = Math.clamp((long) baseTokens + currentTask, 0, Integer.MAX_VALUE);
      breakdown =
          ConversationContextBreakdown.builder()
              .systemAndTools(systemAndTools)
              .compactionSummary(compactionSummary)
              .history(history)
              .workingSet(workingSet)
              .currentTask(currentTask)
              .build();
    }

    boolean canCompact;
    String compactDisabledReason;
    if (hasActiveTask) {
      canCompact = false;
      compactDisabledReason = REASON_ACTIVE_TASK;
    } else if (compactableTurns == 0) {
      canCompact = false;
      compactDisabledReason = lastCompaction != null ? REASON_NO_NEW_TURNS : REASON_NO_HISTORY;
    } else {
      canCompact = true;
      compactDisabledReason = null;
    }

    return ConversationContextUsage.builder()
        .usedTokens(usedTokens)
        .meterMaxTokens(windowSpec.meterMaxTokens())
        .hardWindowTokens(windowSpec.hardWindowTokens())
        .triggerTokens(windowSpec.triggerTokens())
        .reservedOutputTokens(windowSpec.reservedOutputTokens())
        .windowSource(windowSpec.windowSource())
        .estimationMode(estimationMode)
        .modelName(modelName)
        .historyTurns(historyWindow.exchanges().size())
        .historyOmitted(historyWindow.omitted())
        .compactableTurns(compactableTurns)
        .canCompact(canCompact)
        .compactDisabledReason(compactDisabledReason)
        .breakdown(breakdown)
        .lastCompaction(lastCompaction)
        .promptCache(promptCache)
        .build();
  }

  /**
   * 当真实提供方实测 inputTokens 小于各基础估算项之和时，按比例缩放各基础桶使分项和严格等于 exactInput，
   * 保证 exact 模式下永不出现 usedTokens 大于实测输入或分项和失真的情况。
   */
  private static ConversationContextBreakdown reconcileExactBreakdown(
      int exactInput, int systemAndTools, int compactionSummary, int history, int workingSet) {
    int[] raw = new int[] {systemAndTools, compactionSummary, history, workingSet};
    long baseSum = (long) systemAndTools + compactionSummary + history + workingSet;
    if (baseSum <= 0L || exactInput <= 0) {
      return ConversationContextBreakdown.builder()
          .systemAndTools(0)
          .compactionSummary(0)
          .history(0)
          .workingSet(0)
          .currentTask(0)
          .build();
    }
    int[] scaled = new int[raw.length];
    int assigned = 0;
    int largestIndex = 0;
    for (int i = 0; i < raw.length; i++) {
      scaled[i] = (int) ((raw[i] * (long) exactInput) / baseSum);
      assigned += scaled[i];
      if (raw[i] > raw[largestIndex]) {
        largestIndex = i;
      }
    }
    int remainder = exactInput - assigned;
    scaled[largestIndex] = Math.max(0, scaled[largestIndex] + remainder);
    return ConversationContextBreakdown.builder()
        .systemAndTools(scaled[0])
        .compactionSummary(scaled[1])
        .history(scaled[2])
        .workingSet(scaled[3])
        .currentTask(0)
        .build();
  }

  /**
   * 区分 ASCII 与非 ASCII / CJK 码点的纯文本 token 估算器。
   *
   * @param text 待估算文本，可为空或纯空白
   * @return 估算的 token 数量（空文本返回 0）
   */
  public static int estimateTokens(String text) {
    if (text == null || text.isBlank()) {
      return 0;
    }
    int ascii = 0;
    int nonAscii = 0;
    for (int i = 0; i < text.length(); ) {
      int codePoint = text.codePointAt(i);
      i += Character.charCount(codePoint);
      if (codePoint <= 0x7F) {
        ascii++;
      } else {
        nonAscii++;
      }
    }
    double estimate = (ascii / ASCII_CHARS_PER_TOKEN) + (nonAscii / NON_ASCII_CHARS_PER_TOKEN);
    return Math.max(1, (int) Math.ceil(estimate));
  }

  /**
   * 仅已知字符数时的中英混合文本 token 估算器。
   *
   * @param chars UTF-16 字符数
   * @return 估算的 token 数量（非正数返回 0）
   */
  public static int estimateTokensFromChars(int chars) {
    if (chars <= 0) {
      return 0;
    }
    return Math.max(1, (int) Math.ceil(chars / MIXED_CHARS_PER_TOKEN));
  }

  private static int estimateHistoryTokens(HistoryWindow window) {
    long total = 0L;
    for (ConversationExchange exchange : window.exchanges()) {
      total += estimateTokens(exchange.question());
      total += estimateTokens(exchange.answer());
      total += estimateTokens(exchange.reason());
    }
    for (ConversationDigest digest : window.recap()) {
      total += estimateTokens(digest.goalExcerpt());
      total += estimateTokens(digest.status());
      total += estimateTokens(digest.reason());
      for (String label : digest.deliveredLabels()) {
        total += estimateTokens(label);
      }
    }
    return Math.clamp(total, 0, Integer.MAX_VALUE);
  }

  /**
   * @param createdAt 摘要确认时间
   * @param turns 本次压缩的对话轮数
   * @param sourceChars 参与压缩的原文字符数
   * @param summaryChars 摘要字符数
   * @return 最近一次压缩的估计节省量
   */
  public static ConversationLastCompactionView compaction(
      Instant createdAt, int turns, int sourceChars, int summaryChars) {
    int saved =
        Math.max(0, estimateTokensFromChars(sourceChars) - estimateTokensFromChars(summaryChars));
    return new ConversationLastCompactionView(createdAt, turns, sourceChars, summaryChars, saved);
  }
}
