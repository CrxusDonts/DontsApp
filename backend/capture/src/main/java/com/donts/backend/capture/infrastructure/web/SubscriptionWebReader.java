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
  /** 限制首页通过大量 link 标签触发的请求数量。 */
  private static final int MAX_CANDIDATES = 5;

  /** HTML alternate 中接受的订阅类型。 */
  private static final Set<String> LINK_TYPES =
      Set.of("application/rss+xml", "application/atom+xml", "application/xml", "text/xml");

  /** 复用账号出站策略、固定解析、逐跳校验和超时。 */
  private final SafeWebFetcher fetcher;

  @Override
  public List<SubscriptionFeed> discover(String ownerId, String url) {
    Instant deadline = Instant.now().plus(fetcher.totalTimeout());
    FetchedPage page = request(ownerId, url, Content.DISCOVERY, deadline);
    String mime = mime(page.contentType());
    if (!"text/html".equals(mime) && !"application/xhtml+xml".equals(mime)) {
      return List.of(SubscriptionXml.parse(page));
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
    var feeds = new LinkedHashMap<String, SubscriptionFeed>();
    BusinessException lastFailure = null;
    for (String candidate : candidates) {
      if (Thread.currentThread().isInterrupted() || !Instant.now().isBefore(deadline)) {
        break;
      }
      try {
        SubscriptionFeed feed =
            SubscriptionXml.parse(request(ownerId, candidate, Content.FEED, deadline));
        feeds.putIfAbsent(feed.feedUrl(), feed);
      } catch (BusinessException failure) {
        lastFailure = failure;
      }
    }
    if (feeds.isEmpty()) {
      throw lastFailure == null
          ? new BusinessException(ErrorCode.SUBSCRIPTION_NOT_FOUND)
          : lastFailure;
    }
    return List.copyOf(feeds.values());
  }

  @Override
  public SubscriptionFeed fetch(String ownerId, String feedUrl) {
    Instant deadline = Instant.now().plus(fetcher.totalTimeout());
    return SubscriptionXml.parse(request(ownerId, feedUrl, Content.FEED, deadline));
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
    try {
      return fetcher.fetchSubscription(
          ownerId, SubscriptionFeed.normalizeUrl(url), content, deadline);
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
