package com.donts.backend.capture.infrastructure.web;

import com.donts.backend.capture.domain.model.CaptureValidation;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import org.apache.commons.lang3.StringUtils;
import org.jsoup.nodes.Element;
import org.jsoup.nodes.Node;
import org.jsoup.nodes.TextNode;
import org.jsoup.select.Elements;

/**
 * 递归将过滤后的主文 DOM 转换为简洁规范的 CommonMark Markdown。
 */
final class HtmlToMarkdownRenderer {
  /**
   * 空白压缩正则常量。
   */
  private static final String WHITESPACE_REGEX = "\\s+";

  /**
   * 超链接标签名。
   */
  private static final String TAG_A = "a";

  /**
   * 无序列表标签名。
   */
  private static final String TAG_UL = "ul";

  /**
   * 有序列表标签名。
   */
  private static final String TAG_OL = "ol";

  /**
   * 图片标签名。
   */
  private static final String TAG_IMG = "img";

  /**
   * 代码标签名。
   */
  private static final String TAG_CODE = "code";

  /**
   * 标题元素标签集合。
   */
  private static final Set<String> HEADING_TAGS = Set.of("h1", "h2", "h3", "h4", "h5", "h6");

  /**
   * 块级结构容器与元素标签集合（不含标题标签，标题由 {@link #HEADING_TAGS} 判断）。
   */
  private static final Set<String> BLOCK_TAGS =
      Set.of(
          "p",
          "div",
          "section",
          "article",
          "header",
          "footer",
          "aside",
          "main",
          "nav",
          "dl",
          "dt",
          "dd",
          "details",
          "summary",
          "address",
          "figcaption",
          "blockquote",
          "pre",
          TAG_UL,
          TAG_OL,
          "table",
          "figure");

  /**
   * 内联遍历时需要保留分隔空白的块级边界元素标签集合。
   */
  private static final Set<String> INLINE_BOUNDARY_EXTRAS = Set.of("li", "tr", "td", "th");

  /**
   * 用于跳过文章顶部重复标题的规范化页面标题。
   */
  private final String normalizedPageTitle;

  /**
   * 累加渲染结果缓冲区。
   */
  private final StringBuilder out = new StringBuilder();

  /**
   * 是否已输出首个实质正文块（用于控制 H1 去重）。
   */
  private boolean firstHeadingConsumed;

  /** 订阅需要保留原文长度并保护外站提供的纯文本。 */
  private final boolean subscription;

  private HtmlToMarkdownRenderer(String pageTitle, boolean subscription) {
    this.subscription = subscription;
    this.normalizedPageTitle = StringUtils.stripToEmpty(pageTitle);
  }

  static String render(Element container, String pageTitle) {
    if (container == null) {
      return null;
    }
    return render(container, pageTitle, false);
  }

  /** 订阅保留整篇内容。选摘录发生在收集前，不能沿用快照的截断行为。 */
  static String render(Element container, String pageTitle, boolean subscription) {
    HtmlToMarkdownRenderer renderer = new HtmlToMarkdownRenderer(pageTitle, subscription);
    renderer.renderChildren(container);
    String rendered = renderer.finish();
    return rendered.isEmpty() ? null : rendered;
  }

  private void renderChildren(Element parent) {
    for (Node child : parent.childNodes()) {
      renderBlockNode(child, 0);
    }
  }

  private void renderBlockNode(Node node, int listDepth) {
    if (node instanceof TextNode textNode) {
      String text = textNode.text().replaceAll(WHITESPACE_REGEX, " ").strip();
      if (!text.isEmpty()) {
        appendParagraph(subscription ? escapeSubscriptionText(text) : text);
      }
      return;
    }
    if (!(node instanceof Element element)) {
      return;
    }
    String tag = element.normalName();
    if (HEADING_TAGS.contains(tag)) {
      renderHeading(element, tag);
      return;
    }
    switch (tag) {
      case "p" -> renderParagraph(element);
      case TAG_A -> renderBlockAnchor(element, listDepth);
      case "blockquote" -> renderBlockquote(element);
      case "pre" -> renderCodeBlock(element);
      case TAG_UL -> renderList(element, false, listDepth);
      case TAG_OL -> renderList(element, true, listDepth);
      case "hr" -> appendBlock("---");
      case "table" -> renderTable(element);
      case TAG_IMG -> renderStandaloneImage(element);
      case "figure" -> renderFigure(element);
      default -> renderContainerChildren(element, listDepth);
    }
  }

  private void renderBlockAnchor(Element anchor, int listDepth) {
    if (!subscription && hasBlockDescendant(anchor)) {
      renderContainerChildren(anchor, listDepth);
      return;
    }
    appendParagraph(subscription ? formatLink(anchor) : renderInline(anchor));
  }

  private void renderContainerChildren(Element element, int listDepth) {
    if (hasBlockDescendant(element)) {
      for (Node child : element.childNodes()) {
        renderBlockNode(child, listDepth);
      }
      return;
    }
    String inline = renderInline(element).strip();
    if (!inline.isEmpty()) {
      appendParagraph(inline);
    }
  }

  private void renderHeading(Element element, String tag) {
    String text = HtmlMetadataExtractor.normalizeSpaces(renderInline(element));
    if (text == null) {
      return;
    }
    if ("h1".equals(tag) && !firstHeadingConsumed && text.equalsIgnoreCase(normalizedPageTitle)) {
      firstHeadingConsumed = true;
      return;
    }
    firstHeadingConsumed = true;
    int level = Math.clamp(tag.charAt(1) - '0', 1, 6);
    appendBlock("#".repeat(level) + " " + text);
  }

  private void renderParagraph(Element element) {
    String text = renderInline(element).strip();
    if (!text.isEmpty()) {
      appendParagraph(text);
    }
  }

  private void renderBlockquote(Element element) {
    String inner = renderInline(element).strip();
    if (inner.isEmpty()) {
      return;
    }
    String[] lines = inner.split("\\R");
    StringBuilder quoted = new StringBuilder();
    for (int i = 0; i < lines.length; i++) {
      if (i > 0) {
        quoted.append('\n');
      }
      quoted.append("> ").append(lines[i].strip());
    }
    appendBlock(quoted.toString());
  }

  private void renderCodeBlock(Element element) {
    Element codeChild = element.selectFirst(TAG_CODE);
    Element target = codeChild != null ? codeChild : element;
    String raw = target.wholeText().replace("\r\n", "\n").stripTrailing();
    if (raw.isBlank()) {
      return;
    }
    String language = extractCodeLanguage(target);
    String fence = raw.contains("```") ? "~~~~" : "```";
    appendBlock(fence + language + "\n" + raw + "\n" + fence);
  }

  private void renderList(Element listElement, boolean ordered, int depth) {
    Elements items = listElement.children();
    int index = 1;
    StringBuilder block = new StringBuilder();
    for (Element item : items) {
      if (!"li".equals(item.normalName())) {
        continue;
      }
      String indent = "  ".repeat(depth);
      String prefix = ordered ? (index++ + ". ") : "- ";
      String text = renderListItemText(item).strip();
      if (!text.isEmpty()) {
        if (!block.isEmpty()) {
          block.append('\n');
        }
        block.append(indent).append(prefix).append(text);
      }
      appendNestedLists(item, depth + 1, block);
    }
    if (!block.isEmpty()) {
      if (depth == 0) {
        appendBlock(block.toString());
      } else {
        if (!out.isEmpty()) {
          out.append('\n');
        }
        out.append(block.toString().stripTrailing());
      }
    }
  }

  private void appendNestedLists(Element item, int nextDepth, StringBuilder target) {
    for (Element child : item.children()) {
      String tag = child.normalName();
      if (TAG_UL.equals(tag) || TAG_OL.equals(tag)) {
        String nested = captureNestedList(child, TAG_OL.equals(tag), nextDepth);
        if (!nested.isEmpty()) {
          target.append('\n').append(nested);
        }
      }
    }
  }

  private String captureNestedList(Element listElement, boolean ordered, int depth) {
    HtmlToMarkdownRenderer nestedRenderer = new HtmlToMarkdownRenderer(null, subscription);
    nestedRenderer.renderList(listElement, ordered, depth);
    return nestedRenderer.out.toString().stripTrailing();
  }

  private String renderListItemText(Element item) {
    StringBuilder sb = new StringBuilder();
    Node previous = null;
    for (Node child : item.childNodes()) {
      if (child instanceof Element el
          && (TAG_UL.equals(el.normalName()) || TAG_OL.equals(el.normalName()))) {
        continue;
      }
      String rendered = renderInlineNode(child);
      appendInlineSegment(sb, previous, child, rendered);
      if (!rendered.isEmpty()) {
        previous = child;
      }
    }
    return collapseInlineSpaces(sb.toString());
  }

  private void renderTable(Element table) {
    List<List<String>> rows = new ArrayList<>();
    for (Element tr : table.select("tr")) {
      List<String> cells = new ArrayList<>();
      for (Element cell : tr.select("th,td")) {
        String text = collapseInlineSpaces(renderInline(cell)).replace("|", "\\|");
        cells.add(text);
      }
      if (!cells.isEmpty()) {
        rows.add(cells);
      }
    }
    if (rows.isEmpty()) {
      return;
    }
    int cols = rows.getFirst().size();
    if (cols == 0) {
      return;
    }
    StringBuilder md = new StringBuilder();
    appendTableRow(md, rows.getFirst(), cols);
    md.append('\n');
    md.append("|").append(" --- |".repeat(cols));
    for (int i = 1; i < rows.size(); i++) {
      md.append('\n');
      appendTableRow(md, rows.get(i), cols);
    }
    appendBlock(md.toString());
  }

  private static void appendTableRow(StringBuilder md, List<String> cells, int cols) {
    md.append('|');
    for (int i = 0; i < cols; i++) {
      String value = i < cells.size() ? cells.get(i) : "";
      md.append(' ').append(value).append(" |");
    }
  }

  private void renderFigure(Element figure) {
    StringBuilder inlineBuffer = new StringBuilder();
    for (Node child : figure.childNodes()) {
      if (child instanceof Element el && "figcaption".equals(el.normalName())) {
        flushFigureInline(inlineBuffer);
        String text = collapseInlineSpaces(renderInline(el));
        if (!text.isEmpty()) {
          appendParagraph("*" + text + "*");
        }
        continue;
      }
      if (child instanceof Element el
          && (TAG_IMG.equals(el.normalName()) || isBlockTag(el.normalName()))) {
        flushFigureInline(inlineBuffer);
        renderBlockNode(el, 0);
        continue;
      }
      inlineBuffer.append(renderInlineNode(child));
    }
    flushFigureInline(inlineBuffer);
  }

  private void flushFigureInline(StringBuilder inlineBuffer) {
    if (inlineBuffer.isEmpty()) {
      return;
    }
    String text = collapseInlineSpaces(inlineBuffer.toString());
    inlineBuffer.setLength(0);
    if (!text.isEmpty()) {
      appendParagraph(text);
    }
  }

  private void renderStandaloneImage(Element img) {
    String md = formatImage(img);
    if (!md.isEmpty()) {
      appendBlock(md);
    }
  }

  private String renderInline(Element element) {
    StringBuilder sb = new StringBuilder();
    appendInlineChildren(element, sb);
    return collapseInlineSpaces(sb.toString());
  }

  private void appendInlineChildren(Element element, StringBuilder sb) {
    Node previous = null;
    for (Node child : element.childNodes()) {
      String rendered = renderInlineNode(child);
      appendInlineSegment(sb, previous, child, rendered);
      if (!rendered.isEmpty()) {
        previous = child;
      }
    }
  }

  private static void appendInlineSegment(
      StringBuilder sb, Node previous, Node current, String rendered) {
    if (rendered.isEmpty()) {
      return;
    }
    if (needsInlineSiblingSpace(sb, previous, current, rendered)) {
      sb.append(' ');
    }
    sb.append(rendered);
  }

  private static boolean needsInlineSiblingSpace(
      StringBuilder sb, Node previous, Node current, String rendered) {
    if (sb.isEmpty()
        || !(previous instanceof Element prevEl)
        || !(current instanceof Element currEl)) {
      return false;
    }
    char last = sb.charAt(sb.length() - 1);
    char first = rendered.charAt(0);
    if (Character.isWhitespace(last) || Character.isWhitespace(first)) {
      return false;
    }
    String prevTag = prevEl.normalName();
    String currTag = currEl.normalName();
    boolean spanPair = "span".equals(prevTag) || "span".equals(currTag);
    if (!spanPair) {
      return false;
    }
    return ".,;:!?)]}、。，；：！？）】》」』'\"".indexOf(first) < 0 && "([{\"'（【《「『".indexOf(last) < 0;
  }

  private String renderInlineNode(Node node) {
    if (node instanceof TextNode textNode) {
      return subscription
          ? escapeSubscriptionText(textNode.text())
          : escapeInlineBrackets(textNode.text());
    }
    if (!(node instanceof Element element)) {
      return "";
    }
    String tag = element.normalName();
    if (isInlineBlockBoundary(tag)) {
      String inner = renderDefaultInline(element).strip();
      return inner.isEmpty() ? "" : " " + inner + " ";
    }
    return switch (tag) {
      case "br" -> "  \n";
      case "hr" -> " ";
      case "strong", "b" -> wrapInline(element, "**");
      case "em", "i" -> wrapInline(element, "*");
      case "del", "s" -> wrapInline(element, "~~");
      case TAG_CODE -> "`" + element.text().replace("`", "'").strip() + "`";
      case TAG_A -> formatLink(element);
      case TAG_IMG -> formatImage(element);
      default -> renderDefaultInline(element);
    };
  }

  private String wrapInline(Element element, String delimiter) {
    String inner = renderInline(element).strip();
    return inner.isEmpty() ? "" : delimiter + inner + delimiter;
  }

  private String formatLink(Element anchor) {
    String label = renderInline(anchor).strip();
    String href = resolveHttpUrl(anchor.absUrl("href"));
    if (href == null || label.isEmpty()) {
      return label;
    }
    return "[" + label + "](" + href + ")";
  }

  private String formatImage(Element img) {
    if (isTrackingPixel(img)) {
      return "";
    }
    String src = resolveHttpUrl(img.absUrl("src"));
    if (src == null) {
      return "";
    }
    String alt = escapeInlineBrackets(img.attr("alt").replaceAll(WHITESPACE_REGEX, " ").strip());
    return "![" + alt + "](" + src + ")";
  }

  static String escapeSubscriptionText(String value) {
    return escapeInlineBrackets(value).replace("<", "&lt;");
  }

  private static String escapeInlineBrackets(String text) {
    return text.replace("\\", "\\\\").replace("[", "\\[").replace("]", "\\]");
  }

  private String renderDefaultInline(Element element) {
    StringBuilder sb = new StringBuilder();
    appendInlineChildren(element, sb);
    return sb.toString();
  }

  private static boolean isTrackingPixel(Element img) {
    String width = img.attr("width").trim();
    String height = img.attr("height").trim();
    return "1".equals(width) || "1".equals(height) || "0".equals(width) || "0".equals(height);
  }

  private static String resolveHttpUrl(String raw) {
    String clean = StringUtils.stripToNull(raw);
    if (clean == null) {
      return null;
    }
    String lower = clean.toLowerCase(Locale.ROOT);
    if (!lower.startsWith("http://") && !lower.startsWith("https://")) {
      return null;
    }
    return clean;
  }

  private static String extractCodeLanguage(Element element) {
    for (String className : element.classNames()) {
      if (className.startsWith("language-") && className.length() > 9) {
        return className.substring(9).replaceAll("[^a-zA-Z0-9_+-]", "");
      }
      if (className.startsWith("lang-") && className.length() > 5) {
        return className.substring(5).replaceAll("[^a-zA-Z0-9_+-]", "");
      }
    }
    return "";
  }

  private static boolean hasBlockDescendant(Element element) {
    for (Element child : element.children()) {
      String tag = child.normalName();
      if (isBlockTag(tag)) {
        return true;
      }
      if (!TAG_A.equals(tag) && !TAG_CODE.equals(tag) && hasBlockDescendant(child)) {
        return true;
      }
    }
    return false;
  }

  private static boolean isBlockTag(String tag) {
    return HEADING_TAGS.contains(tag) || BLOCK_TAGS.contains(tag);
  }

  private static boolean isInlineBlockBoundary(String tag) {
    return isBlockTag(tag) || INLINE_BOUNDARY_EXTRAS.contains(tag);
  }

  private static String collapseInlineSpaces(String raw) {
    String[] lines = raw.split("\n", -1);
    StringBuilder sb = new StringBuilder();
    for (int i = 0; i < lines.length; i++) {
      if (i > 0) {
        sb.append('\n');
      }
      sb.append(lines[i].replaceAll("[ \\t\\f\\r]+", " ").strip());
    }
    return sb.toString().strip();
  }

  private void appendParagraph(String block) {
    appendBlock(block);
  }

  private void appendBlock(String block) {
    if (StringUtils.isBlank(block)) {
      return;
    }
    if (!out.isEmpty()) {
      out.append("\n\n");
    }
    out.append(block.strip());
  }

  private String finish() {
    String normalized = out.toString().replaceAll("\\n{3,}", "\n\n").strip();
    if (!subscription && normalized.length() > CaptureValidation.MAX_READABLE_MARKDOWN_CHARS) {
      return StringUtils.truncate(normalized, CaptureValidation.MAX_READABLE_MARKDOWN_CHARS)
          .stripTrailing();
    }
    return normalized;
  }
}
