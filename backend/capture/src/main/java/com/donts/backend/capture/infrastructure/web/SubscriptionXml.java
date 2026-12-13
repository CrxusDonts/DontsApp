package com.donts.backend.capture.infrastructure.web;

import com.donts.backend.capture.application.snapshot.port.WebPageFetcher.FetchedPage;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionFeed;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionItem;
import com.donts.backend.capture.infrastructure.web.SubscriptionMarkup.Body;
import com.donts.backend.common.digest.DigestUtils;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.io.StringWriter;
import java.net.URI;
import java.time.Instant;
import java.time.OffsetDateTime;
import java.time.format.DateTimeFormatter;
import java.time.format.DateTimeParseException;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Objects;
import javax.xml.XMLConstants;
import javax.xml.parsers.DocumentBuilderFactory;
import javax.xml.parsers.ParserConfigurationException;
import javax.xml.transform.OutputKeys;
import javax.xml.transform.TransformerException;
import javax.xml.transform.TransformerFactory;
import javax.xml.transform.dom.DOMSource;
import javax.xml.transform.stream.StreamResult;
import lombok.AccessLevel;
import lombok.NoArgsConstructor;
import org.apache.commons.lang3.StringUtils;
import org.jsoup.Jsoup;
import org.w3c.dom.Document;
import org.w3c.dom.Element;
import org.w3c.dom.Node;
import org.xml.sax.SAXException;
import org.xml.sax.helpers.DefaultHandler;

/** 在有界字节上解析 RSS 2.0 与 Atom 1.0，拒绝 DTD，不跟随外部资源。 */
@NoArgsConstructor(access = AccessLevel.PRIVATE)
final class SubscriptionXml {
  /** RSS 和 Atom 作者元素名。 */
  private static final String AUTHOR = "author";

  /** 防止一次更新生成过大的写入事务。 */
  private static final int MAX_ITEMS = 500;

  /** Atom 的元素必须属于此命名空间，避免把其他 XML 误判为空源。 */
  private static final String ATOM = "http://www.w3.org/2005/Atom";

  /** RSS 的完整正文扩展，与 description 摘要区分。 */
  private static final String CONTENT = "http://purl.org/rss/1.0/modules/content/";

  /** 部分源以 Dublin Core 提供作者与时刻。 */
  private static final String DC = "http://purl.org/dc/elements/1.1/";

  /** HTML 或原文链接的元素名。 */
  private static final String LINK = "link";

  /** 来源和条目的标题元素名。 */
  private static final String TITLE = "title";

  /** Atom 的内容类型属性。 */
  private static final String TYPE = "type";

  static SubscriptionFeed parse(FetchedPage page) {
    String feedUrl = SubscriptionFeed.normalizeUrl(page.url().toString());
    Element root = parseRoot(page.bytes(), feedUrl);
    boolean atom = matches(root, ATOM, "feed");
    Element channel = atom ? root : child(root, null, "channel");
    if (!atom
        && (!matches(root, null, "rss")
            || !"2.0".equals(root.getAttribute("version"))
            || channel == null)) {
      throw invalid();
    }
    String title = title(channel, atom);
    if (title == null) {
      throw invalid();
    }
    String siteUrl = link(channel, atom);
    List<SubscriptionItem> items = new ArrayList<>();
    int count = 0;
    int chars = 0;
    // 只遍历直接子节点，扩展元素内的 item / entry 不参与入库。
    for (Node node = channel.getFirstChild(); node != null; node = node.getNextSibling()) {
      if (!(node instanceof Element entry)
          || !matches(entry, atom ? ATOM : null, atom ? "entry" : "item")) {
        continue;
      }
      if (++count > MAX_ITEMS) {
        throw new BusinessException(ErrorCode.SUBSCRIPTION_LIMIT);
      }
      SubscriptionItem item = item(entry, atom);
      if (item != null) {
        chars += item.markdown().length();
        if (chars > 2 * SafeWebFetcher.MAX_HTML_BYTES) {
          throw new BusinessException(ErrorCode.SUBSCRIPTION_LIMIT);
        }
        items.add(item);
      }
    }
    if (count > 0 && items.isEmpty()) {
      throw invalid();
    }
    // 同一个 GUID 出现多个版本时保留发布时间较新的一个。无日期条目沿用源中的相对顺序。
    items.sort(
        Comparator.comparing(
            SubscriptionItem::publishedAt, Comparator.nullsLast(Comparator.reverseOrder())));
    var unique = new LinkedHashMap<String, SubscriptionItem>();
    for (SubscriptionItem item : items) {
      unique.putIfAbsent(item.key(), item);
    }
    return new SubscriptionFeed(title, feedUrl, siteUrl, List.copyOf(unique.values()));
  }

  private static Element parseRoot(byte[] bytes, String feedUrl) {
    try {
      DocumentBuilderFactory factory = DocumentBuilderFactory.newDefaultNSInstance();
      factory.setFeature(XMLConstants.FEATURE_SECURE_PROCESSING, true);
      factory.setFeature("http://apache.org/xml/features/disallow-doctype-decl", true);
      factory.setFeature("http://xml.org/sax/features/external-general-entities", false);
      factory.setFeature("http://xml.org/sax/features/external-parameter-entities", false);
      factory.setAttribute(XMLConstants.ACCESS_EXTERNAL_DTD, "");
      factory.setAttribute(XMLConstants.ACCESS_EXTERNAL_SCHEMA, "");
      factory.setAttribute("jdk.xml.maxElementDepth", "64");
      factory.setAttribute("jdk.xml.elementAttributeLimit", "128");
      factory.setXIncludeAware(false);
      factory.setExpandEntityReferences(false);
      var builder = factory.newDocumentBuilder();
      builder.setEntityResolver(
          (publicId, systemId) -> {
            throw new SAXException("External entities disabled");
          });
      // 避免底层解析器向日志打印外站报文或带查询参数的 URL。
      builder.setErrorHandler(new DefaultHandler());
      Document document = builder.parse(new ByteArrayInputStream(bytes));
      document.setDocumentURI(feedUrl);
      return document.getDocumentElement();
    } catch (ParserConfigurationException failure) {
      throw new IllegalStateException("Secure XML parser unavailable", failure);
    } catch (IOException | SAXException _) {
      throw invalid();
    }
  }

  private static SubscriptionItem item(Element entry, boolean atom) {
    String title = title(entry, atom);
    String author = author(entry, atom);
    String url = link(entry, atom);
    Element guid = atom ? child(entry, ATOM, "id") : child(entry, null, "guid");
    String id = text(guid);
    if (!atom
        && url == null
        && id != null
        && !"false".equalsIgnoreCase(guid.getAttribute("isPermaLink"))) {
      url = SubscriptionMarkup.publicUrl(id);
    }
    Instant published = published(entry, atom);
    Element content = atom ? child(entry, ATOM, "content") : child(entry, CONTENT, "encoded");
    Body body = body(content, url, atom);
    boolean full = !body.markdown().isBlank();
    if (!full) {
      Element summary = atom ? child(entry, ATOM, "summary") : child(entry, null, "description");
      body = body(summary, url, atom);
    }
    if (title == null && url == null && body.markdown().isBlank()) {
      return null;
    }
    String label = StringUtils.firstNonBlank(title, body.preview(), url, "无标题");
    String stableId = key(id, url, label, author, published);
    return SubscriptionItem.builder()
        .key(stableId)
        .title(label)
        .author(author)
        .url(url)
        .publishedAt(published)
        .contentKind(full ? "body" : body.markdown().isBlank() ? LINK : "summary")
        .markdown(body.markdown())
        .preview(body.preview())
        .build();
  }

  private static String key(String id, String url, String title, String author, Instant published) {
    if (id != null) {
      return DigestUtils.sha256Hex("id:" + id);
    }
    if (url != null) {
      return DigestUtils.sha256Hex("url:" + url);
    }
    return DigestUtils.sha256Hex(
        "meta:"
            + StringUtils.defaultString(title)
            + "\0"
            + StringUtils.defaultString(author)
            + "\0"
            + (published == null ? "" : published.toString()));
  }

  private static String title(Element parent, boolean atom) {
    Element title = child(parent, atom ? ATOM : null, TITLE);
    String value = text(title);
    if (value != null && atom && "html".equals(title.getAttribute(TYPE))) {
      value = StringUtils.stripToNull(Jsoup.parse(value).text());
    }
    if (value != null && value.codePointCount(0, value.length()) > 10000) {
      throw new BusinessException(ErrorCode.SUBSCRIPTION_LIMIT);
    }
    return value;
  }

  private static String author(Element entry, boolean atom) {
    String value;
    if (atom) {
      Element author = child(entry, ATOM, AUTHOR);
      if (author == null) {
        author = child((Element) entry.getParentNode(), ATOM, AUTHOR);
      }
      value = text(child(author, ATOM, "name"));
    } else {
      value =
          StringUtils.firstNonBlank(
              text(child(entry, DC, "creator")), text(child(entry, null, AUTHOR)));
      // RSS 2.0 常用邮箱加括号标明作者，阅读界面只需展示署名。
      if (value != null && value.endsWith(")")) {
        int split = value.indexOf(" (");
        if (split > 0 && value.substring(0, split).matches("[^\\s@]+@[^\\s@]+")) {
          value =
              StringUtils.firstNonBlank(
                  value.substring(split + 2, value.length() - 1).strip(), value);
        }
      }
    }
    if (value != null && value.length() > 4096) {
      throw new BusinessException(ErrorCode.SUBSCRIPTION_LIMIT);
    }
    return value;
  }

  private static String link(Element parent, boolean atom) {
    for (Node node = parent.getFirstChild(); node != null; node = node.getNextSibling()) {
      if (!(node instanceof Element element) || !matches(element, atom ? ATOM : null, LINK)) {
        continue;
      }
      String rel = element.getAttribute("rel");
      if (atom && !rel.isBlank() && !"alternate".equals(rel)) {
        continue;
      }
      String href = atom ? element.getAttribute("href") : text(element);
      if (StringUtils.isBlank(href) || element.getBaseURI() == null) {
        continue;
      }
      try {
        String resolved = URI.create(element.getBaseURI()).resolve(href.strip()).toString();
        String safe = SubscriptionMarkup.publicUrl(resolved);
        if (safe != null) {
          return safe;
        }
      } catch (IllegalArgumentException _) {
        // 忽略单个非法链接。即使没有链接，正文也可以阅读和收集。
      }
    }
    return null;
  }

  private static Instant published(Element entry, boolean atom) {
    String value =
        atom
            ? StringUtils.firstNonBlank(
                text(child(entry, ATOM, "published")), text(child(entry, ATOM, "updated")))
            : StringUtils.firstNonBlank(
                text(child(entry, null, "pubDate")), text(child(entry, DC, "date")));
    if (value == null) {
      return null;
    }
    for (DateTimeFormatter format :
        List.of(DateTimeFormatter.RFC_1123_DATE_TIME, DateTimeFormatter.ISO_OFFSET_DATE_TIME)) {
      try {
        OffsetDateTime date = OffsetDateTime.parse(value, format);
        return date.getYear() > 0 && date.getYear() < 10000 ? date.toInstant() : null;
      } catch (DateTimeParseException _) {
        // 部分 RSS 源混用 ISO 和 RFC 日期，无法解析时由首次发现时间排序。
      }
    }
    return null;
  }

  private static Body body(Element source, String url, boolean atom) {
    if (source == null || (atom && source.hasAttribute("src"))) {
      return new Body("", "");
    }
    String type = source.getAttribute(TYPE);
    boolean xhtml = atom && "xhtml".equals(type);
    boolean plain = atom && (type.isBlank() || "text".equals(type) || "text/plain".equals(type));
    if (atom && !plain && !xhtml && !"html".equals(type) && !"text/html".equals(type)) {
      return new Body("", "");
    }
    String base = source.getBaseURI();
    if (url != null && !atom) {
      base = url;
    }
    String input = xhtml ? serializeMarkup(source) : source.getTextContent();
    return SubscriptionMarkup.body(input, StringUtils.defaultString(base), plain);
  }

  private static String serializeMarkup(Element source) {
    try {
      TransformerFactory factory = TransformerFactory.newDefaultInstance();
      factory.setFeature(XMLConstants.FEATURE_SECURE_PROCESSING, true);
      factory.setAttribute(XMLConstants.ACCESS_EXTERNAL_DTD, "");
      factory.setAttribute(XMLConstants.ACCESS_EXTERNAL_STYLESHEET, "");
      var transformer = factory.newTransformer();
      transformer.setOutputProperty(OutputKeys.OMIT_XML_DECLARATION, "yes");
      StringWriter output = new StringWriter();
      transformer.transform(new DOMSource(source), new StreamResult(output));
      return output.toString();
    } catch (TransformerException _) {
      throw invalid();
    }
  }

  private static Element child(Element parent, String namespace, String name) {
    if (parent != null) {
      for (Node node = parent.getFirstChild(); node != null; node = node.getNextSibling()) {
        if (node instanceof Element element && matches(element, namespace, name)) {
          return element;
        }
      }
    }
    return null;
  }

  private static boolean matches(Element element, String namespace, String name) {
    return name.equals(element.getLocalName())
        && Objects.equals(namespace, element.getNamespaceURI());
  }

  private static String text(Element element) {
    return element == null ? null : StringUtils.stripToNull(element.getTextContent());
  }

  private static BusinessException invalid() {
    return new BusinessException(ErrorCode.SUBSCRIPTION_INVALID_FEED);
  }
}
