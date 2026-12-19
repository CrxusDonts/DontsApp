package com.donts.backend.capture.infrastructure.persistence.activity;

import com.donts.backend.capture.api.CaptureActivityApi;
import com.donts.backend.capture.infrastructure.persistence.activity.CaptureActivityMapper.CaptureActivityRow;
import com.donts.backend.capture.infrastructure.persistence.activity.CaptureActivityMapper.DailyCountRow;
import java.time.Instant;
import java.util.List;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;

/** 基于 MyBatis 持久化实现收集箱工作区活动查询契约。 */
@Component
@RequiredArgsConstructor
public class MybatisCaptureActivity implements CaptureActivityApi {
  /** 收集箱活动 SQL 映射器。 */
  private final CaptureActivityMapper mapper;

  @Override
  public Summary newCapturesSummary(String ownerId, Instant start, Instant end, String timeZone) {
    List<DailyCountRow> rows = mapper.counts(ownerId, start, end, timeZone);
    DailyCountRow total = rows.getLast();
    List<DailyCount> days =
        rows.subList(0, rows.size() - 1).stream()
            .map(row -> new DailyCount(row.date(), row.newCaptures()))
            .toList();
    return new Summary(total.newCaptures(), days);
  }

  @Override
  public ActivityPage newCapturesWindow(String ownerId, Instant start, Instant end, int limit) {
    List<CaptureActivityRow> rows = mapper.items(ownerId, start, end, limit);
    CaptureActivityRow first = rows.getFirst();
    if (first.id() == null) {
      return new ActivityPage(first.total(), List.of());
    }
    List<ActivityItem> items =
        rows.stream().map(row -> new ActivityItem(row.id(), row.title(), row.recent())).toList();
    return new ActivityPage(first.total(), items);
  }
}
