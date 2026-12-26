package com.donts.backend.capture.infrastructure.search;

import com.donts.backend.capture.api.CaptureSearchApi;
import com.donts.backend.capture.domain.model.Capture;
import com.donts.backend.capture.domain.model.CaptureKind;
import com.donts.backend.capture.domain.model.CaptureValidation;
import com.donts.backend.common.dto.SearchAfter;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.search.SearchQueryText;
import com.donts.backend.common.sql.SqlPatterns;
import java.net.URI;
import java.net.URISyntaxException;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.Objects;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import lombok.RequiredArgsConstructor;
import org.apache.commons.lang3.StringUtils;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;

/**
 * 收集箱公开检索服务实现，在独立归属和边界校验后投影为跨模块安全命中结构。
 */
@Component
@RequiredArgsConstructor
public class CaptureSearchAdapter implements CaptureSearchApi {
  /**
   * 返回标题的最大码点数。
   */
  private static final int MAX_TITLE_CODE_POINTS = 300;

  /**
   * 返回摘要的最大码点数。
   */
  private static final int MAX_SNIPPET_CODE_POINTS = 180;

  /**
   * 允许的候选返回最大条数。
   */
  private static final int MAX_LIMIT = 101;

  /**
   * 底层收集全文/标签/追记/快照/AI理解检索 Mapper。
   */
  private final CaptureSearchMapper mapper;

  @Override
  @Transactional(readOnly = true)
  public List<SearchHit> search(
      String ownerId, String q, Instant updatedAfter, SearchAfter after, int limit) {
    if (StringUtils.isBlank(ownerId) || limit < 1 || limit > MAX_LIMIT) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    String normalizedQuery = SearchQueryText.normalize(q);
    String pattern = SqlPatterns.containsLike(normalizedQuery);
    List<CaptureSearchRow> rows =
        mapper.search(
            ownerId,
            pattern,
            updatedAfter,
            after == null ? null : after.score(),
            after == null ? null : after.updatedAt(),
            after == null ? null : after.id(),
            after == null ? null : after.type(),
            limit);
    if (rows.isEmpty()) {
      return List.of();
    }
    String lowerQuery = normalizedQuery.toLowerCase(Locale.ROOT);
    Pattern match =
        Pattern.compile(
            lowerQuery.replaceAll("\\s+", " "),
            Pattern.LITERAL | Pattern.CASE_INSENSITIVE | Pattern.UNICODE_CASE);
    List<SearchHit> hits = new ArrayList<>(rows.size());
    for (CaptureSearchRow row : rows) {
      SearchHit.SearchHitBuilder builder = SearchHit.builder();
      builder.captureId(row.getCaptureId());
      builder.revision(row.getRevision());
      builder.kind(row.getKind());
      builder.title(resolveDisplayTitle(row));
      builder.snippet(resolveSnippet(row, lowerQuery, match));
      builder.sourceUrl(stripQueryAndFragment(row.getSourceUrl()));
      builder.matchedBy(row.getMatchedBy());
      builder.score(row.getScore());
      builder.updatedAt(row.getUpdatedAt());
      SearchHit hit = builder.build();
      hits.add(hit);
    }
    return List.copyOf(hits);
  }

  private static String resolveDisplayTitle(CaptureSearchRow row) {
    if (StringUtils.isNotBlank(row.getTitle())) {
      return CaptureValidation.truncateCodePoints(row.getTitle().strip(), MAX_TITLE_CODE_POINTS);
    }
    if (StringUtils.isNotBlank(row.getSnapshotTitle())) {
      return CaptureValidation.truncateCodePoints(
          row.getSnapshotTitle().strip(), MAX_TITLE_CODE_POINTS);
    }
    if (StringUtils.isNotBlank(row.getRawText())) {
      String firstLine =
          row.getRawText()
              .lines()
              .map(String::strip)
              .filter(s -> !s.isEmpty())
              .findFirst()
              .orElse("");
      if (!firstLine.isEmpty()) {
        String safe =
            Objects.equals(row.getKind(), CaptureKind.LINK.getCode())
                ? safeUrlOrText(firstLine)
                : firstLine;
        return CaptureValidation.truncateCodePoints(safe, MAX_TITLE_CODE_POINTS);
      }
    }
    String strippedUrl = stripQueryAndFragment(row.getSourceUrl());
    if (strippedUrl != null) {
      return CaptureValidation.truncateCodePoints(strippedUrl, MAX_TITLE_CODE_POINTS);
    }
    return Capture.UNTITLED_DISPLAY_TITLE;
  }

  private static String resolveSnippet(CaptureSearchRow row, String lowerQuery, Pattern match) {
    String candidate =
        switch (row.getScore()) {
          case 3 -> firstMatching(lowerQuery, row.getTitle(), row.getSnapshotTitle());
          case 2 ->
              firstMatching(
                  lowerQuery,
                  row.getMatchedEntry(),
                  row.getMatchedTag(),
                  row.getEnrichmentSummary(),
                  row.getImageCaption());
          default ->
              firstMatching(
                  lowerQuery,
                  sanitizeRawCandidate(row),
                  row.getSnapshotDescription(),
                  row.getSnapshotMarkdown(),
                  row.getSourceHostname());
        };
    String normalized = candidate == null ? "" : candidate.replaceAll("\\s+", " ").strip();
    String label = sourceLabel(row, candidate);
    Matcher matcher = match.matcher(normalized);
    if (matcher.find()) {
      int before = normalized.codePointCount(0, matcher.start());
      int length = normalized.codePointCount(matcher.start(), matcher.end());
      int available = MAX_SNIPPET_CODE_POINTS - label.length() - length;
      if (available < 0) {
        label = "";
        available = MAX_SNIPPET_CODE_POINTS - length;
      }
      int context = Math.min(12, Math.max(0, available - 1));
      if (before > context) {
        int start = normalized.offsetByCodePoints(matcher.start(), -context);
        normalized = (available > 0 ? "…" : "") + normalized.substring(start);
      }
    }
    return CaptureValidation.truncateCodePoints(label + normalized, MAX_SNIPPET_CODE_POINTS);
  }

  private static String sourceLabel(CaptureSearchRow row, String candidate) {
    if (row.getScore() != 2 || candidate == null) {
      return "";
    }
    if (candidate.equals(row.getMatchedEntry())) {
      return "追记 · ";
    }
    if (candidate.equals(row.getMatchedTag())) {
      return "标签 · ";
    }
    return candidate.equals(row.getImageCaption()) ? "图片说明 · " : "摘要 · ";
  }

  private static String sanitizeRawCandidate(CaptureSearchRow row) {
    String raw = row.getRawText();
    if (StringUtils.isBlank(raw)) {
      return null;
    }
    if (CaptureKind.LINK.getCode().equals(row.getKind())) {
      return safeUrlOrText(raw);
    }
    return raw;
  }

  private static String safeUrlOrText(String candidate) {
    String stripped = candidate.strip();
    String lower = stripped.toLowerCase(Locale.ROOT);
    if (lower.startsWith("http://") || lower.startsWith("https://")) {
      String safe = stripQueryAndFragment(stripped);
      return safe == null ? CaptureValidation.extractHostname(stripped) : safe;
    }
    return stripped;
  }

  private static String firstMatching(String lowerQuery, String... candidates) {
    String firstNonBlank = null;
    for (String candidate : candidates) {
      if (StringUtils.isBlank(candidate)) {
        continue;
      }
      if (firstNonBlank == null) {
        firstNonBlank = candidate;
      }
      if (candidate.toLowerCase(Locale.ROOT).contains(lowerQuery)) {
        return candidate;
      }
    }
    return firstNonBlank;
  }

  private static String stripQueryAndFragment(String rawUrl) {
    if (StringUtils.isBlank(rawUrl)) {
      return null;
    }
    try {
      URI parsed = new URI(rawUrl.strip());
      URI clean = new URI(parsed.getScheme(), parsed.getAuthority(), parsed.getPath(), null, null);
      return clean.toString();
    } catch (URISyntaxException _) {
      return null;
    }
  }
}
