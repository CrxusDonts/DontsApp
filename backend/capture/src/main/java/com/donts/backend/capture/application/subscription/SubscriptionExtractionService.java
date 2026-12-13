package com.donts.backend.capture.application.subscription;

import com.donts.backend.capture.application.subscription.dto.SubscriptionViews.Detail;
import com.donts.backend.capture.application.subscription.port.SubscriptionReader;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;

/** 在数据库事务外提取原页，成功后复核条目链接并写入缓存。 */
@Service
@RequiredArgsConstructor
public class SubscriptionExtractionService {
  /** 事务内条目读取与提取结果提交。 */
  private final SubscriptionEntries entries;

  /** 复用受控网页读取。 */
  private final SubscriptionReader reader;

  public Detail extract(String ownerId, String entryId) {
    Detail detail = entries.get(ownerId, entryId);
    if (detail.extractedMarkdown() != null) {
      return detail;
    }
    String url = detail.entry().url();
    if (url == null) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    String markdown = reader.extract(ownerId, url);
    return entries.applyExtraction(ownerId, entryId, url, markdown);
  }
}
