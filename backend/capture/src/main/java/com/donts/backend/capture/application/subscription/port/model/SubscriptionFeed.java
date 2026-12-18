package com.donts.backend.capture.application.subscription.port.model;

import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.net.OutboundTargetPolicy;
import java.net.URI;
import java.util.List;
import java.util.Locale;

/** 已验证的订阅源，文章按时间倒序排列，同一标识只保留一篇。 */
public record SubscriptionFeed(
    String title, String feedUrl, String siteUrl, List<SubscriptionItem> items) {
  public SubscriptionFeed {
    items = List.copyOf(items);
  }

  /** 补全缺失协议的公开网址并归一化协议、主机、默认端口及空路径。 */
  public static String normalizeUserUrl(String raw) {
    if (raw == null) {
      throw new BusinessException(ErrorCode.SUBSCRIPTION_URL_BLOCKED);
    }
    String trimmed = raw.strip();
    if (!trimmed.isEmpty()
        && !trimmed.contains("://")
        && !trimmed.startsWith("//")
        && !trimmed.matches("^[a-zA-Z][a-zA-Z0-9+.-]*:.*")) {
      trimmed = "https://" + trimmed;
    }
    return normalizeUrl(trimmed);
  }

  /** 归一化协议、主机、默认端口及空路径，保留查询参数、转义和路径大小写。 */
  public static String normalizeUrl(String raw) {
    try {
      URI uri = OutboundTargetPolicy.parsePublicWebUri(raw == null ? null : raw.strip());
      String host = OutboundTargetPolicy.normalizedHost(uri).toLowerCase(Locale.ROOT);
      String authority = host.contains(":") ? "[" + host + "]" : host;
      String path = uri.getRawPath().isEmpty() ? "/" : uri.getRawPath();
      String query = uri.getRawQuery() == null ? "" : "?" + uri.getRawQuery();
      String url = uri.getScheme().toLowerCase(Locale.ROOT) + "://" + authority + path + query;
      return OutboundTargetPolicy.parsePublicWebUri(url).toString();
    } catch (IllegalArgumentException _) {
      throw new BusinessException(ErrorCode.SUBSCRIPTION_URL_BLOCKED);
    }
  }
}
