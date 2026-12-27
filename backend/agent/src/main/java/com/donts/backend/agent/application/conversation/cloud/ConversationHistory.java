package com.donts.backend.agent.application.conversation.cloud;

import com.donts.backend.agent.application.conversation.cloud.dto.ConversationCompactionRecord;
import com.donts.backend.agent.application.conversation.cloud.dto.ConversationMessageKind;
import com.donts.backend.agent.application.conversation.cloud.dto.ConversationMessageRole;
import com.donts.backend.agent.application.conversation.cloud.dto.ConversationMessageView;
import com.donts.backend.agent.application.conversation.cloud.port.ConversationStore;
import com.donts.backend.agent.application.conversation.dto.CompactableHistory;
import com.donts.backend.agent.application.task.cloud.dto.TaskView;
import com.donts.backend.agent.domain.task.model.ConversationExchange;
import com.donts.backend.agent.domain.task.model.DeliveryItem;
import com.donts.backend.agent.domain.task.model.HistoryWindow;
import com.donts.backend.agent.domain.task.model.HistoryWindow.Turn;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.stream.Collectors;

/** 只从持久任务终态、逐项交付事实、真实解释与会话压缩边界形成不可变历史窗口。 */
public final class ConversationHistory {
  /** 允许进入历史上下文窗口的终态任务状态集合。 */
  private static final Set<String> TERMINAL_STATUSES = Set.of("completed", "blocked", "cancelled");

  private ConversationHistory() {}

  static List<ConversationMessageView> sources(
      ConversationStore store, String owner, String conversation, List<TaskView> tasks) {
    List<ConversationMessageView> prefix = store.forkHistory(owner, conversation);
    if (tasks == null || tasks.stream().noneMatch(task -> task.wakeStartedAt() != null)) {
      return prefix;
    }
    List<ConversationMessageView> sources = new ArrayList<>(prefix);
    sources.addAll(store.backgroundReplies(owner, conversation));
    return sources;
  }

  static boolean backgroundActive(List<TaskView> tasks) {
    return tasks != null
        && tasks.stream()
            .flatMap(task -> task.delegatedTasks().stream())
            .anyMatch(child -> "running".equals(child.status()));
  }

  private static boolean archived(ConversationMessageView message) {
    return ConversationMessageKind.BACKGROUND_REPLY.getCode().equals(message.kind());
  }

  /**
   * 从会话既有任务视图提取已完成/受阻/取消的问答轮次并冻结为有界历史窗口。
   *
   * @param tasks 会话任务列表
   * @return 不可变历史窗口
   */
  public static HistoryWindow freeze(List<TaskView> tasks) {
    return freeze(List.of(), tasks, null);
  }

  /**
   * 将分支继承的对话文字与本会话自己的终态任务放在同一个历史窗口中。
   *
   * @param prefix 按显示顺序冻结的用户、助手与系统分支历史消息
   * @param tasks 本会话的任务
   * @return 可供本轮模型使用的上下文
   */
  public static HistoryWindow freeze(List<ConversationMessageView> prefix, List<TaskView> tasks) {
    return freeze(prefix, tasks, null);
  }

  /**
   * 以最近一次会话压缩锚点（或分支继承的压缩摘要边界）为界，将锚点及之前历史收敛为
   * {@link HistoryWindow#compactionSummary()}，仅对锚点之后的新轮次应用 12 轮 / 24,000 字符窗口。
   *
   * @param prefix 按显示顺序冻结的分支历史消息列表
   * @param tasks 本会话的任务列表
   * @param latestCompaction 本会话最近一次持久化压缩记录，无压缩时为 null
   * @return 可供本轮模型使用的不可变历史窗口
   */
  public static HistoryWindow freeze(
      List<ConversationMessageView> prefix,
      List<TaskView> tasks,
      ConversationCompactionRecord latestCompaction) {
    // 1. 仅纳入终态且目标非空的任务，并按最近压缩锚点（或分支继承摘要）截断历史边界。
    HistorySlice slice = sliceAfterCompaction(prefix, tasks, latestCompaction);
    List<Turn> ordered = slice.ordered();
    return HistoryWindow.freeze(ordered, ordered.size(), slice.compactionSummary());
  }

  /**
   * 为手动会话级压缩收集自上次压缩锚点（或分支继承摘要）之后的新增可压缩对话切片。
   *
   * @param prefix 分支继承历史消息列表
   * @param tasks 当前会话全部任务列表
   * @param latestCompaction 当前会话最近一次压缩记录，可为 null
   * @return 待压缩历史切片（无新增轮次时 {@code exchanges} 为空）
   */
  public static CompactableHistory collectForCompaction(
      List<ConversationMessageView> prefix,
      List<TaskView> tasks,
      ConversationCompactionRecord latestCompaction) {
    HistorySlice slice = sliceAfterCompaction(prefix, tasks, latestCompaction);
    String latestTerminalId = slice.latest() == null ? null : slice.latest().id();
    List<ConversationExchange> exchanges = slice.ordered().stream().map(Turn::exchange).toList();
    String anchorTaskId = null;
    Instant anchorCreatedAt = null;
    if (slice.latest() != null && !exchanges.isEmpty()) {
      TaskView anchor = slice.latest();
      anchorTaskId = anchor.id();
      anchorCreatedAt = anchor.createdAt() == null ? Instant.now() : anchor.createdAt();
    } else if (!slice.prefix().isEmpty()) {
      ConversationMessageView lastPrefix = slice.prefix().getLast();
      anchorCreatedAt = lastPrefix.createdAt() == null ? Instant.now() : lastPrefix.createdAt();
    }
    return new CompactableHistory(
        slice.compactionSummary(), exchanges, anchorTaskId, anchorCreatedAt, latestTerminalId);
  }

  private static HistorySlice sliceAfterCompaction(
      List<ConversationMessageView> prefix,
      List<TaskView> tasks,
      ConversationCompactionRecord latestCompaction) {
    List<ConversationMessageView> sources = prefix == null ? List.of() : prefix;
    List<ConversationMessageView> inherited =
        sources.stream().filter(message -> !archived(message)).toList();
    List<TaskView> terminal = terminalTasks(tasks);
    TaskView latest = terminal.isEmpty() ? null : terminal.getLast();
    String summary = null;
    Instant cutoff = null;
    List<TaskView> after = terminal;
    if (latestCompaction != null) {
      summary = latestCompaction.summaryText();
      inherited = List.of();
      cutoff = latestCompaction.createdAt();
      after = tasksAfterAnchor(terminal, latestCompaction);
    } else {
      int boundary = lastCompactionIndex(inherited);
      if (boundary >= 0) {
        summary = inherited.get(boundary).content();
        inherited = inherited.subList(boundary + 1, inherited.size());
      }
    }
    List<Turn> ordered = new ArrayList<>();
    for (ConversationExchange exchange : inheritedExchanges(inherited)) {
      ordered.add(new Turn(exchange, 1, List.of()));
    }
    Map<String, List<ConversationMessageView>> replies =
        sources.stream()
            .filter(ConversationHistory::archived)
            .filter(message -> message.linkedTaskId() != null)
            .collect(Collectors.groupingBy(ConversationMessageView::linkedTaskId));
    ordered.addAll(timeline(terminal, after, replies, cutoff));
    return new HistorySlice(summary, inherited, latest, ordered);
  }

  private static List<TaskView> terminalTasks(List<TaskView> tasks) {
    if (tasks == null || tasks.isEmpty()) {
      return List.of();
    }
    return tasks.stream()
        .filter(task -> task.supersededByTaskId() == null)
        .filter(task -> task.queueDisposition() == null)
        .filter(task -> TERMINAL_STATUSES.contains(task.status()))
        .filter(task -> task.goal() != null)
        .toList();
  }

  private static List<TaskView> tasksAfterAnchor(
      List<TaskView> terminal, ConversationCompactionRecord latestCompaction) {
    if (terminal.isEmpty()) {
      return List.of();
    }
    String anchorTaskId = latestCompaction.anchorTaskId();
    if (anchorTaskId == null) {
      return terminal;
    }
    for (int i = 0; i < terminal.size(); i++) {
      if (anchorTaskId.equals(terminal.get(i).id())) {
        return terminal.subList(i + 1, terminal.size());
      }
    }
    Instant anchorCreatedAt = latestCompaction.anchorCreatedAt();
    if (anchorCreatedAt == null) {
      return List.of();
    }
    return terminal.stream()
        .filter(task -> task.createdAt() != null && task.createdAt().isAfter(anchorCreatedAt))
        .toList();
  }

  private static int lastCompactionIndex(List<ConversationMessageView> prefix) {
    for (int i = prefix.size() - 1; i >= 0; i--) {
      if (ConversationMessageKind.COMPACTION_SUMMARY.getCode().equals(prefix.get(i).kind())) {
        return i;
      }
    }
    return -1;
  }

  /**
   * 对话排序以每次真实发言为单位。同一任务首次答复与原始问题配对，后台接续按实际唤醒时间插入，
   * 已压缩的原始问题不会因为后来的续答被重新注入。
   */
  private static List<Turn> timeline(
      List<TaskView> terminal,
      List<TaskView> after,
      Map<String, List<ConversationMessageView>> replies,
      Instant cutoff) {
    Set<String> included = after.stream().map(TaskView::id).collect(Collectors.toSet());
    List<Spoken> ordered = new ArrayList<>();
    for (TaskView task : terminal) {
      boolean original = included.contains(task.id());
      if (!original
          && (cutoff == null
              || task.wakeStartedAt() == null
              || !task.wakeStartedAt().isAfter(cutoff))) {
        continue;
      }
      String question = original ? task.goal() : null;
      for (ConversationMessageView reply : replies.getOrDefault(task.id(), List.of())) {
        if (!original && (reply.createdAt() == null || !reply.createdAt().isAfter(cutoff))) {
          continue;
        }
        ConversationExchange archived =
            new ConversationExchange(task.id(), question, reply.content());
        Turn previous = new Turn(archived, task.goalRevision(), List.of());
        ordered.add(new Spoken(question == null ? reply.createdAt() : task.createdAt(), previous));
        question = null;
      }
      List<String> labels =
          task.deliveries() == null
              ? List.of()
              : task.deliveries().stream()
                  .filter(DeliveryItem::isDelivered)
                  .map(DeliveryItem::label)
                  .toList();
      ConversationExchange exchange =
          new ConversationExchange(
              task.id(), question, explanation(task, labels), task.status(), task.blocker());
      Turn current = new Turn(exchange, task.goalRevision(), labels);
      ordered.add(new Spoken(question == null ? task.wakeStartedAt() : task.createdAt(), current));
    }
    ordered.sort(
        Comparator.comparing(Spoken::at, Comparator.nullsFirst(Comparator.naturalOrder())));
    return ordered.stream().map(Spoken::turn).toList();
  }

  private static List<ConversationExchange> inheritedExchanges(
      List<ConversationMessageView> prefix) {
    List<ConversationExchange> turns = new ArrayList<>();
    String question = null;
    for (ConversationMessageView message : prefix) {
      if (ConversationMessageKind.COMPACTION_SUMMARY.getCode().equals(message.kind())) {
        continue;
      }
      boolean scheduled =
          ConversationMessageRole.SYSTEM.getCode().equals(message.role())
              && ConversationMessageKind.FORK_HISTORY.getCode().equals(message.kind());
      if (scheduled || ConversationMessageRole.USER.getCode().equals(message.role())) {
        if (question != null) {
          turns.add(ConversationExchange.inherited(question, null));
        }
        question = scheduled ? "定时任务：" + message.content() : message.content();
      } else if (ConversationMessageRole.ASSISTANT.getCode().equals(message.role())) {
        turns.add(ConversationExchange.inherited(question, message.content()));
        question = null;
      }
    }
    if (question != null) {
      turns.add(ConversationExchange.inherited(question, null));
    }
    return turns;
  }

  private static String explanation(TaskView task, List<String> labels) {
    // 优先使用经核验的权威回答，其次回退到已交付项摘要或当前保留文本。
    if (task.answer() != null && !task.answer().isBlank()) {
      return task.answer();
    }
    if (!labels.isEmpty()) {
      String delivered = String.join("、", labels);
      if (!delivered.isBlank()) {
        return "已交付：" + delivered;
      }
    }
    return task.currentText() == null || task.currentText().isBlank() ? null : task.currentText();
  }

  /**
   * 按最近压缩锚点切分后的历史前缀与终态任务列表。
   *
   * @param compactionSummary 生效的压缩摘要正文，未压缩时为 null
   * @param prefix 压缩点之后的分支历史消息列表
   * @param latest 最新的终态任务，用作会话压缩的并发核验锚点
   * @param ordered 已按时间顺序还原的真实问答
   */
  private record HistorySlice(
      String compactionSummary,
      List<ConversationMessageView> prefix,
      TaskView latest,
      List<Turn> ordered) {}

  /**
   * @param at 受理或续答时刻
   * @param turn 供模型读取的一轮发言
   */
  private record Spoken(Instant at, Turn turn) {}
}
