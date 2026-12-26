package com.donts.backend.agent.domain.task.model;

import java.util.List;

/**
 * 选择完整问答，不裁断指令或正文，并公开省略数量与可选的会话级压缩摘要。
 *
 * @param exchanges 保留的完整历史问答，按发生顺序排列
 * @param omitted 未纳入窗口的完整历史问答数量
 * @param recap 未进入原文窗口的旧轮次摘要，按发生顺序排列
 * @param compactionSummary 最近一次会话级压缩生成的结构化交接摘要，未压缩时为 null
 */
public record HistoryWindow(
    List<ConversationExchange> exchanges,
    int omitted,
    List<ConversationDigest> recap,
    String compactionSummary) {
  public HistoryWindow(List<ConversationExchange> exchanges, int omitted) {
    this(exchanges, omitted, List.of(), null);
  }

  public HistoryWindow(
      List<ConversationExchange> exchanges, int omitted, List<ConversationDigest> recap) {
    this(exchanges, omitted, recap, null);
  }

  public HistoryWindow {
    exchanges = List.copyOf(exchanges);
    recap = recap == null ? List.of() : List.copyOf(recap);
    compactionSummary =
        compactionSummary == null || compactionSummary.isBlank() ? null : compactionSummary.strip();
  }

  /** 最近完整问答与摘要的共同上限，宿主按此读取历史尾部，独立于用户界面分页。 */
  public static final int CANDIDATE_LIMIT = 22;

  /** 原文窗口只收连续的完整问答，不裁断用户目标或助手回答。 */
  private static final int MAX_TURNS = 12;

  /** 原文长度按 Java 字符串 UTF-16 单位累计。 */
  private static final int MAX_CHARACTERS = 24_000;

  /**
   * 两个执行端按实际发生顺序提供的历史，续答也独立占一轮，不能按任务号去重。
   *
   * @param exchange 仅含可供模型读取的问答和状态
   * @param goalRevision 来源任务的目标版本
   * @param deliveredLabels 经宿主核验的交付项名称
   */
  public record Turn(
      ConversationExchange exchange, long goalRevision, List<String> deliveredLabels) {
    public Turn {
      deliveredLabels = List.copyOf(deliveredLabels);
    }

    private ConversationDigest digest() {
      TaskRef ref = new TaskRef(exchange.taskId(), Math.max(1, goalRevision));
      return new ConversationDigest(
          ref,
          excerpt(exchange.question(), 120),
          exchange.status(),
          excerpt(exchange.reason(), 64),
          deliveredLabels.stream().limit(3).map(label -> excerpt(label, 48)).toList());
    }
  }

  public static HistoryWindow freeze(List<ConversationExchange> history) {
    return freeze(
        history.stream().map(item -> new Turn(item, 1, List.of())).toList(), history.size(), null);
  }

  /**
   * 从摘要锚点后的历史中选择连续原文，用更早的有限轮次补充状态。候选必须按时间升序排列。
   *
   * @param candidates 全部增量或其最近 CANDIDATE_LIMIT 项
   * @param total 摘要锚点后、当前目标受理前的增量轮数
   * @param summary 已持久化的上一次会话摘要
   * @return 共享的不可变模型历史窗口
   */
  public static HistoryWindow freeze(List<Turn> candidates, int total, String summary) {
    int end = candidates.size();
    if (total < end || end < Math.min(total, CANDIDATE_LIMIT)) {
      throw new IllegalArgumentException("Incomplete history candidates");
    }
    int first = end;
    long remaining = MAX_CHARACTERS;
    while (first > 0 && end - first < MAX_TURNS) {
      ConversationExchange entry = candidates.get(first - 1).exchange();
      remaining -= entry.characters();
      if (remaining < 0) {
        break;
      }
      first--;
    }
    List<ConversationExchange> selected =
        candidates.subList(first, end).stream().map(Turn::exchange).toList();
    List<ConversationDigest> recap =
        candidates.subList(Math.max(0, first - (CANDIDATE_LIMIT - MAX_TURNS)), first).stream()
            .filter(item -> item.exchange().taskId() != null)
            .map(Turn::digest)
            .toList();
    return new HistoryWindow(selected, total - selected.size(), recap, summary);
  }

  private static String excerpt(String text, int maximum) {
    if (text == null || text.codePointCount(0, text.length()) <= maximum) {
      return text;
    }
    return text.substring(0, text.offsetByCodePoints(0, maximum - 1)) + "…";
  }
}
