package com.donts.backend.application.activity;

import com.donts.backend.agent.api.AgentActivityApi;
import com.donts.backend.application.activity.dto.WorkspaceActivityDay;
import com.donts.backend.application.activity.dto.WorkspaceActivityItem;
import com.donts.backend.application.activity.dto.WorkspaceActivitySummary;
import com.donts.backend.capture.api.CaptureActivityApi;
import com.donts.backend.capture.api.CaptureTitlesApi;
import com.donts.backend.common.dto.PageResult;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.knowledge.api.KnowledgeActivityApi;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.TreeMap;
import java.util.concurrent.ConcurrentHashMap;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Transactional;

/** 在同一只读可重复读快照中编排各业务模块公开契约，组装工作区对象活动和模型用量。 */
@Service
@RequiredArgsConstructor
@Transactional(readOnly = true, isolation = Isolation.REPEATABLE_READ)
public class WorkspaceActivityService {
  private static final int PAGE_SIZE = 50;
  private static final String KIND_CAPTURE = "capture";
  private static final Set<String> ZONES = ZoneId.getAvailableZoneIds();
  private static final Comparator<TimestampedItem> ITEM_ORDER =
      Comparator.comparing(TimestampedItem::recent)
          .reversed()
          .thenComparing(TimestampedItem::kind)
          .thenComparing(TimestampedItem::id);

  private final TimeZoneCatalogMapper timeZones;
  private final KnowledgeActivityApi knowledgeActivity;
  private final CaptureActivityApi captureActivity;
  private final AgentActivityApi agentActivity;
  private final CaptureTitlesApi captureTitles;
  // 仅有 JDK 白名单中的名字可以加入，PostgreSQL 支持的时区在进程生命周期内稳定。
  private final Set<String> databaseZones = ConcurrentHashMap.newKeySet();

  public WorkspaceActivitySummary summary(String owner, String range, String timeZone) {
    ZoneId zone = zone(timeZone);
    LocalDate today = LocalDate.now(zone);
    LocalDate first =
        switch (range) {
          case "7d" -> today.minusDays(6);
          case "30d" -> today.minusDays(29);
          case "all" -> null;
          default -> throw new BusinessException(ErrorCode.INVALID_INPUT);
        };
    Instant start = first == null ? null : first.atStartOfDay(zone).toInstant();
    Instant end = today.plusDays(1).atStartOfDay(zone).toInstant();

    KnowledgeActivityApi.Summary docSummary =
        knowledgeActivity.editedPagesSummary(owner, start, end, timeZone);
    CaptureActivityApi.Summary capSummary =
        captureActivity.newCapturesSummary(owner, start, end, timeZone);
    AgentActivityApi.Summary agentSummary =
        agentActivity.activitySummary(owner, start, end, timeZone);

    List<WorkspaceActivityDay> days = mergeDays(docSummary, capSummary, agentSummary);
    AgentActivityApi.ModelUsage model = agentSummary.models();
    if (first == null) {
      first = days.isEmpty() ? today : days.getFirst().date();
      // 本机请求计入账号用量，但没有可以在工作区打开的云端会话。
      if (model.firstRequestAt() != null) {
        LocalDate firstRequest = model.firstRequestAt().atZone(zone).toLocalDate();
        if (firstRequest.isBefore(first)) {
          first = firstRequest;
        }
      }
    }
    long activeDays =
        days.stream().filter(day -> day.editedPages() > 0 || day.newCaptures() > 0).count();
    return WorkspaceActivitySummary.builder()
        .from(first)
        .to(today)
        .editedPages(docSummary.totalEditedPages())
        .newCaptures(capSummary.totalNewCaptures())
        .activeDays(Math.toIntExact(activeDays))
        .activeConversations(agentSummary.totalActiveConversations())
        .modelRequests(model.modelRequests())
        .knownTokens(model.knownTokens())
        .unknownRequests(model.unknownRequests())
        .topModel(model.topModel())
        .days(days)
        .build();
  }

  public PageResult<WorkspaceActivityItem> day(
      String owner, LocalDate date, String timeZone, int page) {
    if (page < 1 || date.getYear() < 1 || date.getYear() > 9999) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    ZoneId zone = zone(timeZone);
    Instant start = date.atStartOfDay(zone).toInstant();
    Instant end = date.plusDays(1).atStartOfDay(zone).toInstant();
    long offset = (page - 1L) * PAGE_SIZE;
    int fetchLimit =
        offset >= Integer.MAX_VALUE - PAGE_SIZE ? Integer.MAX_VALUE : (int) (offset + PAGE_SIZE);

    KnowledgeActivityApi.ActivityPage docPage =
        knowledgeActivity.editedPagesWindow(owner, start, end, fetchLimit);
    CaptureActivityApi.ActivityPage capPage =
        captureActivity.newCapturesWindow(owner, start, end, fetchLimit);
    AgentActivityApi.ActivityPage agentPage =
        agentActivity.activeConversationsWindow(owner, start, end, fetchLimit);

    long total = docPage.total() + capPage.total() + agentPage.total();
    List<TimestampedItem> combined =
        new ArrayList<>(docPage.items().size() + capPage.items().size() + agentPage.items().size());
    for (KnowledgeActivityApi.ActivityItem item : docPage.items()) {
      combined.add(new TimestampedItem("document", item.id(), item.title(), item.recent()));
    }
    for (CaptureActivityApi.ActivityItem item : capPage.items()) {
      combined.add(new TimestampedItem(KIND_CAPTURE, item.id(), item.title(), item.recent()));
    }
    for (AgentActivityApi.ActivityItem item : agentPage.items()) {
      combined.add(new TimestampedItem("conversation", item.id(), item.title(), item.recent()));
    }
    if (offset >= combined.size()) {
      return new PageResult<>(List.of(), total, page, PAGE_SIZE);
    }
    combined.sort(ITEM_ORDER);
    int fromIndex = (int) offset;
    int toIndex = Math.min(fromIndex + PAGE_SIZE, combined.size());
    List<TimestampedItem> slice = combined.subList(fromIndex, toIndex);

    // 只为本页缺少标题的收集批量补齐展示名称。
    List<String> unnamedCaptures =
        slice.stream()
            .filter(
                item ->
                    KIND_CAPTURE.equals(item.kind())
                        && (item.title() == null || item.title().isBlank()))
            .map(TimestampedItem::id)
            .toList();
    Map<String, String> titles = captureTitles.displayTitles(owner, unnamedCaptures);
    List<WorkspaceActivityItem> labeled =
        slice.stream()
            .map(
                item -> {
                  String title =
                      KIND_CAPTURE.equals(item.kind())
                          ? titles.getOrDefault(item.id(), item.title())
                          : item.title();
                  return new WorkspaceActivityItem(item.kind(), item.id(), title);
                })
            .toList();
    return new PageResult<>(labeled, total, page, PAGE_SIZE);
  }

  private static List<WorkspaceActivityDay> mergeDays(
      KnowledgeActivityApi.Summary docs,
      CaptureActivityApi.Summary captures,
      AgentActivityApi.Summary agent) {
    Map<LocalDate, long[]> byDate = new TreeMap<>();
    for (KnowledgeActivityApi.DailyCount d : docs.days()) {
      byDate.computeIfAbsent(d.date(), ignored -> new long[3])[0] = d.editedPages();
    }
    for (CaptureActivityApi.DailyCount c : captures.days()) {
      byDate.computeIfAbsent(c.date(), ignored -> new long[3])[1] = c.newCaptures();
    }
    for (AgentActivityApi.DailyCount a : agent.days()) {
      byDate.computeIfAbsent(a.date(), ignored -> new long[3])[2] = a.activeConversations();
    }
    return byDate.entrySet().stream()
        .map(
            entry -> {
              long[] counts = entry.getValue();
              return new WorkspaceActivityDay(entry.getKey(), counts[0], counts[1], counts[2]);
            })
        .toList();
  }

  private ZoneId zone(String timeZone) {
    if (!ZONES.contains(timeZone)) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    if (!databaseZones.contains(timeZone)) {
      if (!timeZones.supportsZone(timeZone)) {
        throw new BusinessException(ErrorCode.INVALID_INPUT);
      }
      databaseZones.add(timeZone);
    }
    return ZoneId.of(timeZone);
  }

  private record TimestampedItem(String kind, String id, String title, Instant recent) {}
}
