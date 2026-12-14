package com.donts.backend.capture.application.subscription.port;

import com.donts.backend.capture.application.subscription.port.model.SubscriptionFeed;
import java.util.List;

/** 从公开站点读取订阅内容。所有外部请求在数据库事务之外按账号出站策略执行。 */
public interface SubscriptionReader {
  /** 解析直接订阅地址或站点声明的候选源，不写入订阅。 */
  List<SubscriptionFeed> discover(String ownerId, String url);

  /** 重新校验并读取选定的 RSS 或 Atom 源。 */
  SubscriptionFeed fetch(String ownerId, String feedUrl);

  /** 带条件请求头的读取；返回 304 时 {@code notModified=true} 且 {@code feed=null}。 */
  default ConditionalFetch fetch(String ownerId, String feedUrl, String etag, String lastModified) {
    SubscriptionFeed feed = fetch(ownerId, feedUrl);
    return feed == null ? null : new ConditionalFetch(false, feed, null, null);
  }

  /** 仅在用户请求时提取原文，返回不含远程图片的安全 Markdown。 */
  String extract(String ownerId, String url);

  /** 条件抓取结果：304 未变更或 200 新解析结果及响应缓存验证头。 */
  record ConditionalFetch(
      boolean notModified, SubscriptionFeed feed, String etag, String lastModified) {}
}
