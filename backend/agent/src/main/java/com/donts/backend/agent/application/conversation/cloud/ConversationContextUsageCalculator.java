package com.donts.backend.agent.application.conversation.cloud;

import static com.donts.backend.agent.application.conversation.ConversationContextBudget.estimateTokens;
import static com.donts.backend.agent.application.conversation.ConversationContextBudget.estimateTokensFromChars;

import com.donts.backend.agent.application.conversation.ConversationContextBudget;
import com.donts.backend.agent.application.conversation.cloud.dto.ConversationCompactionRecord;
import com.donts.backend.agent.application.conversation.cloud.dto.ConversationMessageKind;
import com.donts.backend.agent.application.conversation.cloud.dto.ConversationMessageView;
import com.donts.backend.agent.application.conversation.cloud.dto.ConversationSnapshot;
import com.donts.backend.agent.application.conversation.dto.ConversationContextUsage;
import com.donts.backend.agent.application.conversation.dto.ConversationLastCompactionView;
import com.donts.backend.agent.application.conversation.dto.ConversationPromptCacheUsage;
import com.donts.backend.agent.application.conversation.dto.WorkRefSummary;
import com.donts.backend.agent.application.execution.dto.ExecutionItem;
import com.donts.backend.agent.application.execution.dto.ExecutionItemKind;
import com.donts.backend.agent.application.material.dto.MaterialView;
import com.donts.backend.agent.application.model.dto.ModelExecutionOptions;
import com.donts.backend.agent.application.model.dto.ModelProfileView;
import com.donts.backend.agent.application.task.cloud.dto.ExecutionUsageView;
import com.donts.backend.agent.application.task.cloud.dto.TaskView;
import com.donts.backend.agent.application.task.dto.StreamMessagePage;
import com.donts.backend.agent.application.task.dto.StreamMessageView;
import com.donts.backend.agent.domain.task.model.HistoryWindow;
import com.donts.backend.agent.domain.task.model.TaskStatus;
import java.util.ArrayList;
import java.util.List;
import java.util.Set;

/**
 * 纯应用层会话上下文占用与可压缩状态计算器。
 *
 * <p>零框架与 SDK 依赖：基于同一份快照、最近一次持久化压缩记录与生效模型配置，以服务端权威口径统一输出
 * 上下文窗口分母、L2 触发线、分项 token 拆解（支持单轮实测 exact 与多轮/空闲估算 estimated）以及手动压缩可用性。
 */
public final class ConversationContextUsageCalculator {
  /** 每条会话工作引用摘要的结构化字段固定开销（tokens）。 */
  private static final int REFERENCE_OVERHEAD_TOKENS = 24;

  /** 每条活动任务材料元数据的结构化字段固定开销（tokens）。 */
  private static final int MATERIAL_META_OVERHEAD_TOKENS = 20;

  /** 每条工具执行记录在估算模式下的结构化调用与返回封装固定开销（tokens）。 */
  private static final int TOOL_EXECUTION_OVERHEAD_TOKENS = 40;

  /** 视为活动任务（禁止并发压缩且参与在途占用计算）的任务状态集合。 */
  private static final Set<String> ACTIVE_TASK_STATUSES =
      Set.of(
          TaskStatus.QUEUED.getCode(),
          TaskStatus.RUNNING.getCode(),
          TaskStatus.STOPPING.getCode(),
          TaskStatus.WAITING_CONFIRMATION.getCode());

  private ConversationContextUsageCalculator() {}

  /**
   * 按服务端权威口径计算指定会话快照的上下文窗口占用与可压缩状态。
   *
   * @param snapshot 会话一致性快照
   * @param latestCompaction 当前会话最近一次持久化压缩记录，未压缩过时为 null
   * @param activeProfile 当前会话或账号默认生效的模型配置，未配置时为 null
   * @return 不可变的上下文占用遥测视图
   */
  public static ConversationContextUsage calculate(
      ConversationSnapshot snapshot,
      ConversationCompactionRecord latestCompaction,
      ModelProfileView activeProfile) {
    return calculate(snapshot, latestCompaction, activeProfile, List.of());
  }

  /**
   * 按服务端权威口径计算指定会话快照的上下文窗口占用与可压缩状态，支持纳入活动任务近期工具轨迹估算。
   *
   * @param snapshot 会话一致性快照
   * @param latestCompaction 当前会话最近一次持久化压缩记录，未压缩过时为 null
   * @param activeProfile 当前会话或账号默认生效的模型配置，未配置时为 null
   * @param activeTaskItems 活动任务近期执行轨迹列表（用于估算模式纳入工具调用开销），可为空
   * @return 不可变的上下文占用遥测视图
   */
  public static ConversationContextUsage calculate(
      ConversationSnapshot snapshot,
      ConversationCompactionRecord latestCompaction,
      ModelProfileView activeProfile,
      List<ExecutionItem> activeTaskItems) {
    return calculate(snapshot, latestCompaction, activeProfile, activeTaskItems, null);
  }

  /**
   * 按服务端权威口径计算指定会话快照的上下文窗口占用、可压缩状态与真实 Prompt 缓存命中统计。
   *
   * @param snapshot 会话一致性快照
   * @param latestCompaction 当前会话最近一次持久化压缩记录，未压缩过时为 null
   * @param activeProfile 当前会话或账号默认生效的模型配置，未配置时为 null
   * @param activeTaskItems 活动任务近期执行轨迹列表（用于估算模式纳入工具调用开销），可为空
   * @param promptCache 会话已结算模型请求的真实 Prompt 缓存命中统计，无有效请求时为 null
   * @return 不可变的上下文占用遥测视图
   */
  public static ConversationContextUsage calculate(
      ConversationSnapshot snapshot,
      ConversationCompactionRecord latestCompaction,
      ModelProfileView activeProfile,
      List<ExecutionItem> activeTaskItems,
      ConversationPromptCacheUsage promptCache) {
    List<ConversationMessageView> messages = snapshot == null ? List.of() : snapshot.messages();
    List<TaskView> tasks = snapshot == null ? List.of() : snapshot.tasks();
    List<WorkRefSummary> references = snapshot == null ? List.of() : snapshot.references();

    String modelName = normalizeModelName(activeProfile);
    ModelExecutionOptions options =
        activeProfile == null || activeProfile.options() == null
            ? ModelExecutionOptions.defaults()
            : activeProfile.options();
    List<ConversationMessageView> sources = historySources(messages);
    HistoryWindow history = ConversationHistory.freeze(sources, tasks, latestCompaction);
    TaskView activeTask = findPrimaryActiveTask(tasks);
    Long exact = activeTask == null ? null : resolveExactInputTokens(activeTask);
    int current =
        activeTask == null || exact != null
            ? 0
            : estimateActiveTaskTokens(activeTask, activeTaskItems);
    return ConversationContextBudget.builder()
        .modelName(modelName)
        .options(options)
        .workingSet(estimateWorkingSetTokens(references, activeTask))
        .hasActiveTask(activeTask != null || ConversationHistory.backgroundActive(tasks))
        .estimatedCurrent(current)
        .exactInputRaw(exact)
        .lastCompaction(buildLastCompaction(latestCompaction))
        .promptCache(promptCache)
        .build()
        .usage(history);
  }

  /**
   * 识别快照中需要拉取近期工具执行项参与估算的活动任务标识；已具备实测 exact 输入或无活动任务时返回 null。
   *
   * @param snapshot 会话一致性快照
   * @return 需补拉工具执行项的活动任务标识，无需补拉时返回 null
   */
  public static String activeTaskNeedingEstimatedItems(ConversationSnapshot snapshot) {
    if (snapshot == null) {
      return null;
    }
    TaskView activeTask = findPrimaryActiveTask(snapshot.tasks());
    if (activeTask == null || resolveExactInputTokens(activeTask) != null) {
      return null;
    }
    return activeTask.id();
  }

  private static Long resolveExactInputTokens(TaskView activeTask) {
    ExecutionUsageView usage = activeTask.executionUsage();
    if (usage == null) {
      return null;
    }
    if (usage.latestInputTokens() != null && usage.latestInputTokens() > 0L) {
      return usage.latestInputTokens();
    }
    if (usage.modelAttempts() == 1L && usage.inputTokens() != null && usage.inputTokens() > 0L) {
      return usage.inputTokens();
    }
    return null;
  }

  private static String normalizeModelName(ModelProfileView profile) {
    if (profile == null || profile.modelName() == null || profile.modelName().isBlank()) {
      return null;
    }
    return profile.modelName().strip();
  }

  private static List<ConversationMessageView> historySources(
      List<ConversationMessageView> messages) {
    if (messages == null || messages.isEmpty()) {
      return List.of();
    }
    String forkKind = ConversationMessageKind.FORK_HISTORY.getCode();
    String compactionKind = ConversationMessageKind.COMPACTION_SUMMARY.getCode();
    List<ConversationMessageView> sources = new ArrayList<>();
    for (ConversationMessageView message : messages) {
      if (message == null) {
        continue;
      }
      String kind = message.kind();
      if (forkKind.equals(kind)
          || ConversationMessageKind.BACKGROUND_REPLY.getCode().equals(kind)
          || (compactionKind.equals(kind) && message.compactionMeta() == null)) {
        sources.add(message);
      }
    }
    return List.copyOf(sources);
  }

  private static TaskView findPrimaryActiveTask(List<TaskView> tasks) {
    if (tasks == null || tasks.isEmpty()) {
      return null;
    }
    String queuedStatus = TaskStatus.QUEUED.getCode();
    TaskView fallbackQueued = null;
    for (int i = tasks.size() - 1; i >= 0; i--) {
      TaskView task = tasks.get(i);
      if (!isActiveTask(task)) {
        continue;
      }
      if (!queuedStatus.equals(task.status())) {
        return task;
      }
      if (fallbackQueued == null) {
        fallbackQueued = task;
      }
    }
    return fallbackQueued;
  }

  private static boolean isActiveTask(TaskView task) {
    return task != null
        && task.supersededByTaskId() == null
        && task.queueDisposition() == null
        && ACTIVE_TASK_STATUSES.contains(task.status());
  }

  private static int estimateWorkingSetTokens(
      List<WorkRefSummary> references, TaskView activeTask) {
    long total = 0L;
    if (references != null) {
      for (WorkRefSummary ref : references) {
        if (ref == null) {
          continue;
        }
        total += REFERENCE_OVERHEAD_TOKENS;
        total += estimateTokens(ref.title());
        total += estimateTokens(ref.versionLabel());
        total += estimateTokens(ref.status());
      }
    }
    if (activeTask != null && activeTask.materials() != null) {
      for (MaterialView material : activeTask.materials()) {
        if (material == null) {
          continue;
        }
        total += MATERIAL_META_OVERHEAD_TOKENS;
        total += estimateTokens(material.title());
        total += estimateTokens(material.externalSource());
      }
    }
    return Math.clamp(total, 0, Integer.MAX_VALUE);
  }

  private static int estimateActiveTaskTokens(TaskView task, List<ExecutionItem> activeTaskItems) {
    long total = 0L;
    total += estimateTokens(task.goal());
    total += estimateTokens(task.currentText());
    total += estimateTokens(task.answer());
    total += estimateTokens(task.plan());
    if (task.materials() != null) {
      for (MaterialView material : task.materials()) {
        if (material != null && material.readCharacters() > 0) {
          total += estimateTokensFromChars(material.readCharacters());
        }
      }
    }
    StreamMessagePage historyPage = task.messageHistory();
    if (historyPage != null && historyPage.items() != null) {
      for (StreamMessageView item : historyPage.items()) {
        if (item != null) {
          total += estimateTokens(item.text());
        }
      }
    }
    if (activeTaskItems != null && !activeTaskItems.isEmpty()) {
      String toolKind = ExecutionItemKind.TOOL.getCode();
      for (ExecutionItem item : activeTaskItems) {
        if (item == null || !toolKind.equals(item.kind())) {
          continue;
        }
        total += TOOL_EXECUTION_OVERHEAD_TOKENS;
        total += estimateTokens(item.name());
        total += estimateTokens(item.preview());
        total += estimateTokens(item.outputPreview());
      }
    }
    return Math.clamp(total, 0, Integer.MAX_VALUE);
  }

  private static ConversationLastCompactionView buildLastCompaction(
      ConversationCompactionRecord latestCompaction) {
    if (latestCompaction == null) {
      return null;
    }
    return ConversationContextBudget.compaction(
        latestCompaction.createdAt(),
        latestCompaction.compactedTurns(),
        latestCompaction.sourceChars(),
        latestCompaction.summaryChars());
  }
}
