package com.donts.backend.capture.application.subscription.port;

import com.donts.backend.capture.application.subscription.port.model.SubscriptionFeed;
import java.util.List;

/** 从公开站点读取订阅内容。所有外部请求在数据库事务之外按账号出站策略执行。 */
public interface SubscriptionReader {
  /** 解析直接订阅地址或站点声明的候选源，不写入订阅。 */
  List<SubscriptionFeed> discover(String ownerId, String url);

  /** 重新校验并读取选定的 RSS 或 Atom 源。 */
  SubscriptionFeed fetch(String ownerId, String feedUrl);

  /** 仅在用户请求时提取原文，返回不含远程图片的安全 Markdown。 */
  String extract(String ownerId, String url);
}
