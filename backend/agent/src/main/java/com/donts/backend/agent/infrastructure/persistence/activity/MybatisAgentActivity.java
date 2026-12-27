package com.donts.backend.agent.infrastructure.persistence.activity;

import com.donts.backend.agent.api.AgentActivityApi;
import com.donts.backend.agent.infrastructure.persistence.activity.AgentActivityMapper.ConversationActivityRow;
import com.donts.backend.agent.infrastructure.persistence.activity.AgentActivityMapper.DailyCountRow;
import com.donts.backend.agent.infrastructure.persistence.activity.AgentActivityMapper.ModelUsageRow;
import java.time.Instant;
import java.util.List;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;

/** 基于 MyBatis 持久化实现 Agent 工作区活动与模型用量查询契约。 */
@Component
@RequiredArgsConstructor
public class MybatisAgentActivity implements AgentActivityApi {
  /** Agent 对话活跃度与模型用量 SQL 映射器。 */
  private final AgentActivityMapper mapper;

  @Override
  public Summary activitySummary(String ownerId, Instant start, Instant end, String timeZone) {
    List<DailyCountRow> rows = mapper.counts(ownerId, start, end, timeZone);
    DailyCountRow total = rows.getLast();
    List<DailyCount> days =
        rows.subList(0, rows.size() - 1).stream()
            .map(row -> new DailyCount(row.date(), row.activeConversations()))
            .toList();
    ModelUsageRow modelRow = mapper.models(ownerId, start, end);
    ModelUsage models =
        new ModelUsage(
            modelRow.modelRequests(),
            modelRow.knownTokens(),
            modelRow.unknownRequests(),
            modelRow.topModel(),
            modelRow.firstRequestAt());
    return new Summary(total.activeConversations(), days, models);
  }

  @Override
  public ActivityPage activeConversationsWindow(
      String ownerId, Instant start, Instant end, int limit) {
    List<ConversationActivityRow> rows = mapper.items(ownerId, start, end, limit);
    ConversationActivityRow first = rows.getFirst();
    if (first.id() == null) {
      return new ActivityPage(first.total(), List.of());
    }
    List<ActivityItem> items =
        rows.stream().map(row -> new ActivityItem(row.id(), row.title(), row.recent())).toList();
    return new ActivityPage(first.total(), items);
  }
}
