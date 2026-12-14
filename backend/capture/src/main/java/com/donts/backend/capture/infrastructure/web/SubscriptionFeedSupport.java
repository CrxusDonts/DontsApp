package com.donts.backend.capture.infrastructure.web;

import com.donts.backend.capture.application.subscription.port.model.SubscriptionFeed;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionItem;
import com.donts.backend.common.digest.DigestUtils;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.OffsetDateTime;
import java.time.ZoneOffset;
import java.time.format.DateTimeFormatter;
import java.time.format.DateTimeFormatterBuilder;
import java.time.format.DateTimeParseException;
import java.time.format.SignStyle;
import java.time.format.TextStyle;
import java.time.temporal.ChronoField;
import java.time.temporal.TemporalAccessor;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import lombok.AccessLevel;
import lombok.NoArgsConstructor;
import org.apache.commons.lang3.StringUtils;

/** RSS / Atom / JSON Feed 共用的发布时间解析、稳定标识生成、长度校验与 500 条目截断规整。 */
@NoArgsConstructor(access = AccessLevel.PRIVATE)
final class SubscriptionFeedSupport {
  /** 每次刷新最多保留的最新条目数，超出时截断而非拒收整个源。 */
  static final int MAX_ITEMS = 500;

  /** UTC 偏移量字面量。 */
  private static final String UTC_OFFSET = "+0000";

  /** 美东标准时间偏移。 */
  private static final String EST_OFFSET = "-0500";

  /** 美太平洋标准时间偏移。 */
  private static final String PST_OFFSET = "-0800";

  /** 美中部标准时间偏移。 */
  private static final String CST_OFFSET = "-0600";

  /** 常见 RFC 822 时区缩写到数字偏移的显式映射。 */
  private static final Map<String, String> ZONE_OFFSETS =
      Map.ofEntries(
          Map.entry("UTC", UTC_OFFSET),
          Map.entry("UT", UTC_OFFSET),
          Map.entry("GMT", UTC_OFFSET),
          Map.entry("Z", UTC_OFFSET),
          Map.entry("EST", EST_OFFSET),
          Map.entry("EDT", "-0400"),
          Map.entry("CST", CST_OFFSET),
          Map.entry("CDT", EST_OFFSET),
          Map.entry("MST", "-0700"),
          Map.entry("MDT", CST_OFFSET),
          Map.entry("PST", PST_OFFSET),
          Map.entry("PDT", "-0700"),
          Map.entry("JST", "+0900"));

  /** 支持可选星期、1~2 位日与小时、可选秒及常见数字偏移的宽松 RFC 822 格式。 */
  private static final DateTimeFormatter FLEXIBLE_RFC_822 =
      new DateTimeFormatterBuilder()
          .parseCaseInsensitive()
          .optionalStart()
          .appendText(ChronoField.DAY_OF_WEEK, TextStyle.SHORT)
          .appendLiteral(", ")
          .optionalEnd()
          .appendValue(ChronoField.DAY_OF_MONTH, 1, 2, SignStyle.NOT_NEGATIVE)
          .appendLiteral(' ')
          .appendText(ChronoField.MONTH_OF_YEAR, TextStyle.SHORT)
          .appendLiteral(' ')
          .appendValue(ChronoField.YEAR, 4)
          .appendLiteral(' ')
          .appendValue(ChronoField.HOUR_OF_DAY, 1, 2, SignStyle.NOT_NEGATIVE)
          .appendLiteral(':')
          .appendValue(ChronoField.MINUTE_OF_HOUR, 2)
          .optionalStart()
          .appendLiteral(':')
          .appendValue(ChronoField.SECOND_OF_MINUTE, 2)
          .optionalEnd()
          .optionalStart()
          .appendLiteral(' ')
          .appendPattern("[XXXXX][XXXX][X]")
          .optionalEnd()
          .toFormatter(Locale.ENGLISH);

  /** 支持 T 或空格分隔、1~2 位小时及可选偏移的宽松 ISO 格式。 */
  private static final DateTimeFormatter FLEXIBLE_ISO_DATE_TIME =
      new DateTimeFormatterBuilder()
          .append(DateTimeFormatter.ISO_LOCAL_DATE)
          .appendPattern("['T'][' ']")
          .appendValue(ChronoField.HOUR_OF_DAY, 1, 2, SignStyle.NOT_NEGATIVE)
          .appendLiteral(':')
          .appendValue(ChronoField.MINUTE_OF_HOUR, 2)
          .optionalStart()
          .appendLiteral(':')
          .appendValue(ChronoField.SECOND_OF_MINUTE, 2)
          .optionalStart()
          .appendFraction(ChronoField.NANO_OF_SECOND, 0, 9, true)
          .optionalEnd()
          .optionalEnd()
          .optionalStart()
          .optionalStart()
          .appendLiteral(' ')
          .optionalEnd()
          .appendPattern("[XXXXX][XXXX][X]")
          .optionalEnd()
          .toFormatter(Locale.ROOT);

  static SubscriptionFeed finalizeFeed(
      String title, String feedUrl, String siteUrl, List<SubscriptionItem> parsed) {
    List<SubscriptionItem> items = new ArrayList<>(parsed);
    // 同一个 GUID 出现多个版本时保留发布时间较新的一个。无日期条目沿用源中的相对顺序。
    items.sort(
        Comparator.comparing(
            SubscriptionItem::publishedAt, Comparator.nullsLast(Comparator.reverseOrder())));
    var unique = new LinkedHashMap<String, SubscriptionItem>();
    for (SubscriptionItem item : items) {
      unique.putIfAbsent(item.key(), item);
    }
    List<SubscriptionItem> retained = new ArrayList<>(Math.min(unique.size(), MAX_ITEMS));
    int chars = 0;
    for (SubscriptionItem item : unique.values()) {
      if (retained.size() >= MAX_ITEMS) {
        break;
      }
      chars += item.markdown().length();
      if (chars > 2 * SafeWebFetcher.MAX_HTML_BYTES) {
        throw new BusinessException(ErrorCode.SUBSCRIPTION_LIMIT);
      }
      retained.add(item);
    }
    return new SubscriptionFeed(title, feedUrl, siteUrl, List.copyOf(retained));
  }

  static String key(String id, String url, String title, String author, Instant published) {
    if (id != null) {
      return DigestUtils.sha256Hex("id:" + id);
    }
    if (url != null) {
      return DigestUtils.sha256Hex("url:" + url);
    }
    return DigestUtils.sha256Hex(
        "meta:"
            + StringUtils.defaultString(title)
            + "\0"
            + StringUtils.defaultString(author)
            + "\0"
            + (published == null ? "" : published.toString()));
  }

  static void validateTitleLength(String value) {
    if (value != null && value.codePointCount(0, value.length()) > 10000) {
      throw new BusinessException(ErrorCode.SUBSCRIPTION_LIMIT);
    }
  }

  static void validateAuthorLength(String value) {
    if (value != null && value.length() > 4096) {
      throw new BusinessException(ErrorCode.SUBSCRIPTION_LIMIT);
    }
  }

  static Instant parsePublished(String raw) {
    if (StringUtils.isBlank(raw)) {
      return null;
    }
    String value = normalizeDateToken(raw);
    for (DateTimeFormatter format :
        List.of(DateTimeFormatter.RFC_1123_DATE_TIME, DateTimeFormatter.ISO_OFFSET_DATE_TIME)) {
      try {
        OffsetDateTime date = OffsetDateTime.parse(value, format);
        return validYear(date.getYear()) ? date.toInstant() : null;
      } catch (DateTimeParseException _) {
        // 尝试更宽松的格式。
      }
    }
    for (DateTimeFormatter format : List.of(FLEXIBLE_RFC_822, FLEXIBLE_ISO_DATE_TIME)) {
      try {
        TemporalAccessor parsed = format.parse(value);
        if (parsed.isSupported(ChronoField.OFFSET_SECONDS)) {
          OffsetDateTime date = OffsetDateTime.from(parsed);
          return validYear(date.getYear()) ? date.toInstant() : null;
        }
        LocalDateTime date = LocalDateTime.from(parsed);
        return validYear(date.getYear()) ? date.toInstant(ZoneOffset.UTC) : null;
      } catch (DateTimeParseException _) {
        // 尝试下一格式。
      }
    }
    try {
      LocalDate date = LocalDate.parse(value, DateTimeFormatter.ISO_LOCAL_DATE);
      return validYear(date.getYear()) ? date.atStartOfDay(ZoneOffset.UTC).toInstant() : null;
    } catch (DateTimeParseException _) {
      return null;
    }
  }

  private static String normalizeDateToken(String raw) {
    String normalized = StringUtils.normalizeSpace(raw.strip());
    if (normalized.endsWith(")") && normalized.contains(" (")) {
      int paren = normalized.lastIndexOf(" (");
      if (paren > 0) {
        normalized = normalized.substring(0, paren).strip();
      }
    }
    int lastSpace = normalized.lastIndexOf(' ');
    if (lastSpace > 0) {
      String suffix = normalized.substring(lastSpace + 1).toUpperCase(Locale.ROOT);
      String mapped = ZONE_OFFSETS.get(suffix);
      if (mapped != null) {
        return normalized.substring(0, lastSpace + 1) + mapped;
      }
    }
    return normalized;
  }

  private static boolean validYear(int year) {
    return year > 0 && year < 10000;
  }
}
