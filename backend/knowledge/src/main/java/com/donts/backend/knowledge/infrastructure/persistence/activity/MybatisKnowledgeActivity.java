package com.donts.backend.knowledge.infrastructure.persistence.activity;

import com.donts.backend.knowledge.api.KnowledgeActivityApi;
import com.donts.backend.knowledge.infrastructure.persistence.activity.KnowledgeActivityMapper.DailyCountRow;
import com.donts.backend.knowledge.infrastructure.persistence.activity.KnowledgeActivityMapper.DocumentActivityRow;
import java.time.Instant;
import java.util.List;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;

/** 基于 MyBatis 持久化实现知识库工作区活动查询契约。 */
@Component
@RequiredArgsConstructor
public class MybatisKnowledgeActivity implements KnowledgeActivityApi {
  /** 知识库文档版本活动 SQL 映射器。 */
  private final KnowledgeActivityMapper mapper;

  @Override
  public Summary editedPagesSummary(String ownerId, Instant start, Instant end, String timeZone) {
    List<DailyCountRow> rows = mapper.counts(ownerId, start, end, timeZone);
    DailyCountRow total = rows.getLast();
    List<DailyCount> days =
        rows.subList(0, rows.size() - 1).stream()
            .map(row -> new DailyCount(row.date(), row.editedPages()))
            .toList();
    return new Summary(total.editedPages(), days);
  }

  @Override
  public ActivityPage editedPagesWindow(String ownerId, Instant start, Instant end, int limit) {
    List<DocumentActivityRow> rows = mapper.items(ownerId, start, end, limit);
    DocumentActivityRow first = rows.getFirst();
    if (first.id() == null) {
      return new ActivityPage(first.total(), List.of());
    }
    List<ActivityItem> items =
        rows.stream().map(row -> new ActivityItem(row.id(), row.title(), row.recent())).toList();
    return new ActivityPage(first.total(), items);
  }
}
