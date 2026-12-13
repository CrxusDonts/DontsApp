package com.donts.backend.capture.infrastructure.web;

import com.donts.backend.capture.application.subscription.port.model.SubscriptionFeed;
import com.donts.backend.capture.domain.model.CaptureValidation;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import lombok.AccessLevel;
import lombok.NoArgsConstructor;
import org.apache.commons.lang3.StringUtils;
import org.jsoup.Jsoup;
import org.jsoup.nodes.Element;
import org.jsoup.nodes.TextNode;
import org.jsoup.parser.Parser;

/** 订阅内容不会在客户端自动加载图片、音视频或网页。 */
@NoArgsConstructor(access = AccessLevel.PRIVATE)
final class SubscriptionMarkup {
  /** 链接地址属性。 */
  private static final String HREF = "href";

  /** 来源和原文各自的纯文本预览，列表不必载入 Markdown。 */
  record Body(String markdown, String preview) {}

  static Body body(String input, String base, boolean plain) {
    if (StringUtils.isBlank(input)) {
      return new Body("", "");
    }
    if (plain) {
      String preview = StringUtils.normalizeSpace(input);
      return new Body(
          HtmlToMarkdownRenderer.escapeSubscriptionText(input.strip()),
          CaptureValidation.truncateCodePoints(preview, 240));
    }
    Element body = Jsoup.parse(input, base, Parser.htmlParser().setMaxDepth(64)).body();
    String markdown = clean(body, null);
    return new Body(markdown, CaptureValidation.truncateCodePoints(body.text(), 240));
  }

  static String clean(Element root, String pageTitle) {
    if (root == null) {
      return "";
    }
    root.select(
            "script, style, iframe, object, embed, form, input, button, template, svg, canvas, audio, video, noscript")
        .remove();
    for (Element image : root.select("img")) {
      image.replaceWith(new TextNode(image.attr("alt")));
    }
    // 只向渲染器提供已解析的安全绝对地址。限制重复扩展长基址后产生的内容量。
    int linkChars = 0;
    for (Element anchor : root.select("a[href]")) {
      String url = publicUrl(anchor.absUrl(HREF));
      if (url == null) {
        anchor.removeAttr(HREF);
        continue;
      }
      linkChars += url.length();
      if (linkChars > SafeWebFetcher.MAX_HTML_BYTES) {
        throw new BusinessException(ErrorCode.SUBSCRIPTION_LIMIT);
      }
      anchor.attr(HREF, url.replace("(", "%28").replace(")", "%29"));
    }
    String markdown = HtmlToMarkdownRenderer.render(root, pageTitle, true);
    return StringUtils.defaultString(markdown);
  }

  static String publicUrl(String address) {
    if (StringUtils.isBlank(address)) {
      return null;
    }
    try {
      return SubscriptionFeed.normalizeUrl(address);
    } catch (BusinessException _) {
      return null;
    }
  }
}
