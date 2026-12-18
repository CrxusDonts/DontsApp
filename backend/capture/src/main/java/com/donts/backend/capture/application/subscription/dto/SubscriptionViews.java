package com.donts.backend.capture.application.subscription.dto;

import com.fasterxml.jackson.annotation.JsonIgnore;
import com.fasterxml.jackson.annotation.JsonInclude;
import java.time.Instant;
import java.util.List;
import lombok.AccessLevel;
import lombok.Builder;
import lombok.NoArgsConstructor;

/** 订阅读取、管理与动作回执共享的公开响应。 */
@NoArgsConstructor(access = AccessLevel.PRIVATE)
public final class SubscriptionViews {
  public record Overview(List<Group> groups, List<Source> sources) {}

  public record Group(String id, String name) {}

  @Builder
  public record Source(
      String id,
      String title,
      String feedUrl,
      @JsonInclude(JsonInclude.Include.ALWAYS) String siteUrl,
      @JsonInclude(JsonInclude.Include.ALWAYS) String groupId,
      boolean active,
      int unreadCount,
      @JsonInclude(JsonInclude.Include.ALWAYS) Instant lastSuccessAt,
      @JsonInclude(JsonInclude.Include.ALWAYS) String lastError,
      boolean refreshing) {}

  public record Discovery(List<Candidate> candidates) {}

  public record Candidate(
      String title,
      String feedUrl,
      @JsonInclude(JsonInclude.Include.ALWAYS) String siteUrl,
      List<String> recentTitles) {}

  @Builder
  public record Entry(
      String id,
      String sourceId,
      String sourceTitle,
      String title,
      @JsonInclude(JsonInclude.Include.ALWAYS) String author,
      @JsonInclude(JsonInclude.Include.ALWAYS) String url,
      @JsonInclude(JsonInclude.Include.ALWAYS) Instant publishedAt,
      Instant discoveredAt,
      String preview,
      String contentKind,
      boolean read,
      boolean starred,
      @JsonInclude(JsonInclude.Include.ALWAYS) String captureId,
      boolean captureTrashed,
      @JsonIgnore Instant sortAt,
      @JsonIgnore int feedPriority) {}

  public record Page(
      List<Entry> items, @JsonInclude(JsonInclude.Include.ALWAYS) String nextCursor) {}

  public record Detail(
      Entry entry,
      String version,
      String contentKind,
      String markdown,
      @JsonInclude(JsonInclude.Include.ALWAYS) String extractedMarkdown) {}

  public record Saved(String captureId, boolean trashed) {}

  public record Batch(String id, int count) {}

  public record Count(int count) {}

  public record OpmlExport(String opmlXml, int sourceCount) {}

  public record OpmlImportFailure(String title, String feedUrl, String reason) {}

  public record OpmlImportResult(
      int total, int added, int reactivated, int skipped, List<OpmlImportFailure> failed) {}
}
