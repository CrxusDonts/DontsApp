package com.donts.backend.capture.application.subscription.model;

import com.donts.backend.capture.domain.model.CaptureCreationInput;
import com.donts.backend.capture.domain.model.CaptureValidation;
import com.donts.backend.capture.domain.model.ClientSnapshotDraft;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import java.util.UUID;
import lombok.Builder;

/** 通过版本校验的服务端文章及用户选定的内容来源和摘录。 */
@Builder
public record SubscriptionMaterial(
    String title,
    String sourceTitle,
    String author,
    String url,
    String contentKind,
    String markdown,
    String extractedMarkdown,
    String contentSource,
    String excerpt) {
  /** 从服务器保留的版本生成独立卡片。客户端不能指定标题、来源或任意快照。 */
  public CaptureCreationInput toCaptureInput() {
    boolean extracted = "extracted".equals(contentSource);
    String selected = selectText(extracted);
    // 有正文时冻结这一版。只有摘要或选了摘录时继续走带来源的摘录及网页补全流程。
    boolean snapshot = url != null && excerpt == null && (extracted || "body".equals(contentKind));
    String rawText = snapshot ? "" : selected;
    if (url == null && rawText.isBlank()) {
      rawText = title;
    }
    if (url == null && CaptureValidation.safeSourceUrl(rawText.strip())) {
      // 纯 URL 在普通收集入口会触发自动识别。无原文链接的订阅始终保留为文字。
      rawText = "摘录：" + rawText;
    }
    if ((snapshot && selected.length() > CaptureValidation.MAX_READABLE_MARKDOWN_CHARS)
        || rawText.codePointCount(0, rawText.length())
            > CaptureValidation.MAX_RAW_TEXT_CODE_POINTS) {
      throw new BusinessException(ErrorCode.SUBSCRIPTION_EXCERPT_REQUIRED);
    }
    String shortTitle =
        CaptureValidation.truncateCodePoints(title, CaptureValidation.MAX_TITLE_CODE_POINTS);
    ClientSnapshotDraft draft = snapshot ? snapshotDraft(shortTitle, selected, extracted) : null;
    return CaptureCreationInput.builder()
        .clientOperationId(UUID.randomUUID().toString())
        .title(shortTitle)
        .entry(title.equals(shortTitle) ? null : title)
        .rawText(rawText)
        .sourceUrl(url)
        .clientSnapshot(draft)
        .build();
  }

  private String selectText(boolean extracted) {
    if (!extracted && !"feed".equals(contentSource)) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    String selected = extracted ? extractedMarkdown : markdown;
    if (selected == null || (extracted && (url == null || selected.isBlank()))) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    if (excerpt != null) {
      if (excerpt.isBlank() || !selected.contains(excerpt)) {
        throw new BusinessException(ErrorCode.INVALID_INPUT);
      }
      selected = excerpt;
    }
    return selected;
  }

  private ClientSnapshotDraft snapshotDraft(String shortTitle, String selected, boolean extracted) {
    String label = extracted ? "网页提取 · " : "订阅正文 · ";
    return ClientSnapshotDraft.builder()
        .title(shortTitle)
        .author(CaptureValidation.truncateCodePoints(author, 200))
        .siteName(CaptureValidation.truncateCodePoints(label + sourceTitle, 200))
        .readableMarkdown(selected)
        .build();
  }
}
