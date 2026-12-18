package com.donts.backend.capture.infrastructure.web;

import com.donts.backend.capture.application.snapshot.port.WebPageFetcher.FetchedPage;
import com.donts.backend.capture.application.subscription.port.SubscriptionReader;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionFeed;
import com.donts.backend.capture.domain.snapshot.model.SnapshotFailure;
import com.donts.backend.capture.infrastructure.web.WebTransport.Content;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import lombok.RequiredArgsConstructor;
import org.apache.commons.lang3.StringUtils;
import org.jsoup.nodes.Document;
import org.jsoup.nodes.Element;
import org.springframework.stereotype.Component;

/** 发现和刷新共享同一受控传输。只有显式提取才访问条目中的原文链接。 */
@Component
@RequiredArgsConstructor
public class SubscriptionWebReader implements SubscriptionReader {
  /** 限制首页通过大量 link 标签或常见探测路径触发的请求数量。 */
  private static final int MAX_CANDIDATES = 5;

  /** 网页未显式声明订阅源时，按常见约定探测的相对路径。 */
  private static final List<String> FALLBACK_FEED_PATHS =
      List.of("/feed", "/rss.xml", "/atom.xml", "/feed.xml", "/index.xml");

  /** HTML alternate 中接受的订阅类型。 */
  private static final Set<String> LINK_TYPES =
      Set.of(
          "application/rss+xml",
          "application/atom+xml",
          "application/feed+json",
          "application/xml",
          "text/xml");

  /** 复用账号出站策略、固定解析、逐跳校验和超时。 */
  private final SafeWebFetcher fetcher;

  @Override
  public List<SubscriptionFeed> discover(String ownerId, String url) {
    Instant deadline = Instant.now().plus(fetcher.totalTimeout());
    FetchedPage page = request(ownerId, url, Content.DISCOVERY, deadline);
    String mime = mime(page.contentType());
    if (!"text/html".equals(mime) && !"application/xhtml+xml".equals(mime)) {
      return List.of(parseFeed(page));
    }
    // 先收集并去重候选地址，再逐个校验。一个失效的候选不应遮蔽其余可用源。
    Set<String> candidates = new LinkedHashSet<>();
    Document html = parseHtml(page);
    for (Element link : html.select("link[rel][type][href]")) {
      String[] relations = StringUtils.split(link.attr("rel"));
      if (!StringUtils.equalsAnyIgnoreCase("alternate", relations)
          || !LINK_TYPES.contains(mime(link.attr("type")))) {
        continue;
      }
      String candidate = SubscriptionMarkup.publicUrl(link.absUrl("href"));
      if (candidate != null) {
        candidates.add(candidate);
      }
      if (candidates.size() >= MAX_CANDIDATES) {
        break;
      }
    }
    boolean hasDeclaredLinks = !candidates.isEmpty();
    if (!hasDeclaredLinks && page.url() != null) {
      for (String fallbackPath : FALLBACK_FEED_PATHS) {
        String candidate =
            SubscriptionMarkup.publicUrl(page.url().resolve(fallbackPath).toString());
        if (candidate != null) {
          candidates.add(candidate);
        }
        if (candidates.size() >= MAX_CANDIDATES) {
          break;
        }
      }
    }
    var feeds = new LinkedHashMap<String, SubscriptionFeed>();
    BusinessException lastFailure = null;
    for (String candidate : candidates) {
      if (Thread.currentThread().isInterrupted() || !Instant.now().isBefore(deadline)) {
        break;
      }
      try {
        SubscriptionFeed feed = parseFeed(request(ownerId, candidate, Content.FEED, deadline));
        feeds.putIfAbsent(feed.feedUrl(), feed);
      } catch (BusinessException failure) {
        lastFailure = failure;
      }
    }
    if (feeds.isEmpty()) {
      if (!hasDeclaredLinks) {
        throw new BusinessException(ErrorCode.SUBSCRIPTION_NOT_FOUND);
      }
      throw lastFailure == null
          ? new BusinessException(ErrorCode.SUBSCRIPTION_NOT_FOUND)
          : lastFailure;
    }
    return List.copyOf(feeds.values());
  }

  @Override
  public SubscriptionFeed fetch(String ownerId, String feedUrl) {
    return fetch(ownerId, feedUrl, null, null).feed();
  }

  @Override
  public ConditionalFetch fetch(String ownerId, String feedUrl, String etag, String lastModified) {
    Instant deadline = Instant.now().plus(fetcher.totalTimeout());
    SafeWebFetcher.FetchOutcome outcome =
        requestConditional(ownerId, feedUrl, Content.FEED, deadline, etag, lastModified);
    if (outcome.notModified()) {
      return new ConditionalFetch(true, null, outcome.etag(), outcome.lastModified());
    }
    return new ConditionalFetch(
        false, parseFeed(outcome.page()), outcome.etag(), outcome.lastModified());
  }

  @Override
  public String extract(String ownerId, String url) {
    Instant deadline = Instant.now().plus(fetcher.totalTimeout());
    FetchedPage page = request(ownerId, url, Content.ARTICLE, deadline);
    Document document = parseHtml(page);
    Element main = ReadabilityContentSelector.selectMainContainer(document);
    String body = SubscriptionMarkup.clean(main, document.title());
    if (body.isBlank()) {
      throw new BusinessException(ErrorCode.SUBSCRIPTION_EXTRACT_FAILED);
    }
    return body;
  }

  private FetchedPage request(String ownerId, String url, Content content, Instant deadline) {
    return requestConditional(ownerId, url, content, deadline, null, null).page();
  }

  private SafeWebFetcher.FetchOutcome requestConditional(
      String ownerId,
      String url,
      Content content,
      Instant deadline,
      String etag,
      String lastModified) {
    try {
      return fetcher.fetchSubscription(
          ownerId, SubscriptionFeed.normalizeUrl(url), content, deadline, etag, lastModified);
    } catch (SnapshotFailure failure) {
      ErrorCode code =
          switch (failure.getReason()) {
            case BLOCKED_TARGET -> ErrorCode.SUBSCRIPTION_URL_BLOCKED;
            case TOO_LARGE -> ErrorCode.SUBSCRIPTION_LIMIT;
            case PARSE_ERROR, NON_HTML ->
                content == Content.ARTICLE
                    ? ErrorCode.SUBSCRIPTION_EXTRACT_FAILED
                    : ErrorCode.SUBSCRIPTION_INVALID_FEED;
            default -> ErrorCode.SUBSCRIPTION_FETCH_FAILED;
          };
      throw new BusinessException(code);
    }
  }

  private static SubscriptionFeed parseFeed(FetchedPage page) {
    String mime = mime(page.contentType());
    if ("application/feed+json".equals(mime)
        || "application/json".equals(mime)
        || ("text/plain".equals(mime) && looksLikeJson(page.bytes()))) {
      return SubscriptionJsonFeed.parse(page);
    }
    return SubscriptionXml.parse(page);
  }

  private static boolean looksLikeJson(byte[] bytes) {
    for (byte value : bytes) {
      if (value == ' ' || value == '\t' || value == '\r' || value == '\n') {
        continue;
      }
      return value == '{';
    }
    return false;
  }

  private static Document parseHtml(FetchedPage page) {
    try {
      return JsoupReadableExtractor.parseDocument(page.bytes(), page.contentType(), page.url());
    } catch (SnapshotFailure _) {
      throw new BusinessException(ErrorCode.SUBSCRIPTION_EXTRACT_FAILED);
    }
  }

  private static String mime(String value) {
    return StringUtils.substringBefore(value, ";").strip().toLowerCase(Locale.ROOT);
  }
}
