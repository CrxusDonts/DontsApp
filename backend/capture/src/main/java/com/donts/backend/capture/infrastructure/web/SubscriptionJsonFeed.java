package com.donts.backend.capture.infrastructure.web;

import com.donts.backend.capture.application.snapshot.port.WebPageFetcher.FetchedPage;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionFeed;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionItem;
import com.donts.backend.capture.infrastructure.web.SubscriptionMarkup.Body;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.json.JsonUtils;
import java.io.ByteArrayInputStream;
import java.net.URI;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import lombok.AccessLevel;
import lombok.NoArgsConstructor;
import org.apache.commons.lang3.StringUtils;

/** 解析 JSON Feed 1.0 / 1.1（{@code application/feed+json}），沿用订阅清洗与条目上限。 */
@NoArgsConstructor(access = AccessLevel.PRIVATE)
final class SubscriptionJsonFeed {
  private static final String VERSION_PREFIX = "https://jsonfeed.org/version/";

  static SubscriptionFeed parse(FetchedPage page) {
    String feedUrl = SubscriptionFeed.normalizeUrl(page.url().toString());
    Object parsed;
    try {
      parsed = JsonUtils.fromJson(new ByteArrayInputStream(page.bytes()), Object.class);
    } catch (RuntimeException _) {
      throw invalid();
    }
    if (!(parsed instanceof Map<?, ?> root)) {
      throw invalid();
    }
    String version = text(root.get("version"));
    if (version == null || !version.startsWith(VERSION_PREFIX)) {
      throw invalid();
    }
    String title = text(root.get("title"));
    if (title == null) {
      throw invalid();
    }
    SubscriptionFeedSupport.validateTitleLength(title);

    String siteUrl = resolveUrl(feedUrl, text(root.get("home_page_url")));
    if (!(root.get("items") instanceof List<?> rawItems)) {
      throw invalid();
    }
    String feedAuthor = author(root);
    List<SubscriptionItem> items = new ArrayList<>();
    for (Object rawEntry : rawItems) {
      if (!(rawEntry instanceof Map<?, ?> entry)) {
        throw invalid();
      }
      SubscriptionItem item = item(entry, feedUrl, feedAuthor);
      if (item != null) {
        items.add(item);
      }
    }
    if (!rawItems.isEmpty() && items.isEmpty()) {
      throw invalid();
    }
    return SubscriptionFeedSupport.finalizeFeed(title, feedUrl, siteUrl, items);
  }

  private static SubscriptionItem item(Map<?, ?> entry, String feedUrl, String feedAuthor) {
    String id = scalarText(entry.get("id"));
    String url =
        StringUtils.firstNonBlank(
            resolveUrl(feedUrl, text(entry.get("url"))),
            resolveUrl(feedUrl, text(entry.get("external_url"))));
    String title = text(entry.get("title"));
    SubscriptionFeedSupport.validateTitleLength(title);
    String author = StringUtils.firstNonBlank(author(entry), feedAuthor);
    SubscriptionFeedSupport.validateAuthorLength(author);
    Instant published =
        SubscriptionFeedSupport.parsePublished(
            StringUtils.firstNonBlank(
                text(entry.get("date_published")), text(entry.get("date_modified"))));

    String base = StringUtils.defaultString(url, feedUrl);
    String html = text(entry.get("content_html"));
    Body body = html != null ? SubscriptionMarkup.body(html, base, false) : new Body("", "");
    boolean full = !body.markdown().isBlank();
    if (!full) {
      String textContent = text(entry.get("content_text"));
      if (textContent != null) {
        body = SubscriptionMarkup.body(textContent, base, true);
        full = !body.markdown().isBlank();
      }
    }
    if (!full) {
      String summary = text(entry.get("summary"));
      if (summary != null) {
        body = SubscriptionMarkup.body(summary, base, true);
      }
    }
    if (title == null && url == null && body.markdown().isBlank()) {
      return null;
    }
    String label = StringUtils.firstNonBlank(title, body.preview(), url, "无标题");
    String stableId = SubscriptionFeedSupport.key(id, url, label, author, published);
    return SubscriptionItem.builder()
        .key(stableId)
        .title(label)
        .author(author)
        .url(url)
        .publishedAt(published)
        .contentKind(full ? "body" : body.markdown().isBlank() ? "link" : "summary")
        .markdown(body.markdown())
        .preview(body.preview())
        .build();
  }

  private static String author(Map<?, ?> node) {
    if (node.get("authors") instanceof List<?> authors) {
      for (Object item : authors) {
        if (item instanceof Map<?, ?> author) {
          String name = text(author.get("name"));
          if (name != null) {
            return name;
          }
        }
      }
    }
    if (node.get("author") instanceof Map<?, ?> author) {
      return text(author.get("name"));
    }
    return null;
  }

  private static String resolveUrl(String baseUrl, String raw) {
    if (StringUtils.isBlank(raw)) {
      return null;
    }
    try {
      String resolved = URI.create(baseUrl).resolve(raw.strip()).toString();
      return SubscriptionMarkup.publicUrl(resolved);
    } catch (IllegalArgumentException _) {
      return null;
    }
  }

  private static String text(Object value) {
    return value instanceof String s ? StringUtils.stripToNull(s) : null;
  }

  private static String scalarText(Object value) {
    if (value == null || value instanceof Map<?, ?> || value instanceof List<?>) {
      return null;
    }
    return StringUtils.stripToNull(value.toString());
  }

  private static BusinessException invalid() {
    return new BusinessException(ErrorCode.SUBSCRIPTION_INVALID_FEED);
  }
}
