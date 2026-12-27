package com.donts.backend.agent.application.task.dto;

import com.donts.backend.agent.domain.task.delegation.DelegatedAssignment;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.UUID;
import org.apache.commons.lang3.StringUtils;

/**
 * 一次主任务续跑所需的分工证据，来自已确认同一目标、同一预算期的 Job。
 *
 * @param wakeId 当前批次的稳定受理号
 * @param outcomes 按原始分工顺序排列的结果，包含失败和单独取消的分工
 */
public record BackgroundCompletion(String wakeId, List<Outcome> outcomes) {
  public BackgroundCompletion {
    outcomes = List.copyOf(outcomes);
    if (StringUtils.isBlank(wakeId)
        || outcomes.isEmpty()
        || outcomes.size() > DelegatedAssignment.MAX_PER_GOAL
        || outcomes.stream().map(Outcome::childId).distinct().count() != outcomes.size()
        || !ready(outcomes)
        || !wakeId.equals(requestId(outcomes))) {
      throw new IllegalArgumentException("Invalid completion batch");
    }
  }

  /** 按准入顺序投影的分工。桌面只持有完成标记，正式接续时才读取 Job 正文。 */
  public interface Item {
    String childId();

    String status();

    boolean hasEvidence();
  }

  /** 同一批次在最后一项结束前不触发消费，全失败或取消时不另开主回合。 */
  public static boolean ready(List<? extends Item> items) {
    return items.stream().noneMatch(item -> "running".equals(item.status()))
        && items.stream().anyMatch(item -> "succeeded".equals(item.status()) && item.hasEvidence());
  }

  /** 每项仅参加一次接续。两端以当前组的末项派生稳定受理号，不依赖并发完成顺序。 */
  public static String requestId(List<? extends Item> items) {
    String token = "background:" + items.getLast().childId();
    return UUID.nameUUIDFromBytes(token.getBytes(StandardCharsets.UTF_8)).toString();
  }

  /**
   * @param childId 业务分工标识
   * @param goal 分工目标
   * @param status 最终状态
   * @param summary 脱敏的分工结论
   * @param truncated 结论是否已被截断
   */
  public record Outcome(
      String childId, String goal, String status, String summary, boolean truncated)
      implements Item {
    @Override
    public boolean hasEvidence() {
      return StringUtils.isNotBlank(summary);
    }
  }

  @Override
  public String toString() {
    return "BackgroundCompletion[redacted]";
  }
}
