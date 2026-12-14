package com.donts.backend.capture.infrastructure.web;

import com.donts.backend.capture.application.snapshot.port.WebPageFetcher.FetchedPage;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionFeed;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionItem;
import com.donts.backend.capture.infrastructure.web.SubscriptionMarkup.Body;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.io.StringWriter;
import java.net.URI;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.Objects;
import java.util.Set;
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

/** 在有界字节上解析 RSS 0.91/0.92/1.0/2.0 与 Atom 0.3/1.0，拒绝 DTD，不跟随外部资源。 */
@NoArgsConstructor(access = AccessLevel.PRIVATE)
final class SubscriptionXml {
  /** RSS 和 Atom 作者元素名。 */
  private static final String AUTHOR = "author";

  /** RSS 频道元素名。 */
  private static final String CHANNEL = "channel";

  /** Atom 1.0 命名空间。 */
  private static final String ATOM_1_0 = "http://www.w3.org/2005/Atom";

  /** Atom 0.3 命名空间。 */
  private static final String ATOM_0_3 = "http://purl.org/atom/ns#";

  /** RSS 1.0 RDF 根命名空间。 */
  private static final String RDF = "http://www.w3.org/1999/02/22-rdf-syntax-ns#";

  /** RSS 1.0 默认命名空间。 */
  private static final String RSS_1_0 = "http://purl.org/rss/1.0/";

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

  /** XHTML 内容 MIME。 */
  private static final String XHTML_MIME = "application/xhtml+xml";

  /** 兼容的 RSS 0.9x/2.0 版本号集合。 */
  private static final Set<String> RSS_VERSIONS = Set.of("0.91", "0.92", "2.0");

  /** 兼容的 Atom 无命名空间版本号集合。 */
  private static final Set<String> ATOM_VERSIONS = Set.of("0.3", "1.0");

  private enum FeedFlavor {
    ATOM,
    RSS_2_0,
    RSS_1_0;

    boolean isAtom() {
      return this == ATOM;
    }
  }

  private record FeedRoot(
      FeedFlavor flavor, Element channel, Element entryContainer, String elementNamespace) {}

  static SubscriptionFeed parse(FetchedPage page) {
    String feedUrl = SubscriptionFeed.normalizeUrl(page.url().toString());
    Element root = parseRoot(page.bytes(), feedUrl);
    FeedRoot detected = detectFeed(root);
    boolean atom = detected.flavor().isAtom();
    String ns = detected.elementNamespace();

    String title = title(detected.channel(), ns, atom);
    if (title == null) {
      throw invalid();
    }
    String siteUrl = link(detected.channel(), ns, atom);

    String entryTag = atom ? "entry" : "item";
    List<SubscriptionItem> items = collectItems(detected.entryContainer(), ns, atom, entryTag);
    if (items.isEmpty()
        && detected.flavor() == FeedFlavor.RSS_1_0
        && detected.entryContainer() != detected.channel()) {
      items = collectItems(detected.channel(), ns, false, entryTag);
    }
    if (hasDirectEntryElement(detected.entryContainer(), ns, entryTag) && items.isEmpty()) {
      throw invalid();
    }
    return SubscriptionFeedSupport.finalizeFeed(title, feedUrl, siteUrl, items);
  }

  private static FeedRoot detectFeed(Element root) {
    String rootNs = root.getNamespaceURI();
    String local = root.getLocalName();
    if ("feed".equals(local) && isAtomNamespace(root, rootNs)) {
      return new FeedRoot(FeedFlavor.ATOM, root, root, rootNs);
    }
    if (matches(root, RDF, "RDF")) {
      Element channel = child(root, RSS_1_0, CHANNEL);
      if (channel == null) {
        channel = child(root, null, CHANNEL);
      }
      if (channel == null) {
        throw invalid();
      }
      return new FeedRoot(FeedFlavor.RSS_1_0, channel, root, channel.getNamespaceURI());
    }
    if ("rss".equals(local) && !"http://www.w3.org/1999/xhtml".equals(rootNs)) {
      String version = StringUtils.stripToEmpty(root.getAttribute("version"));
      if (!version.isEmpty() && !RSS_VERSIONS.contains(version)) {
        throw invalid();
      }
      Element channel = child(root, rootNs, CHANNEL);
      if (channel == null && rootNs != null) {
        channel = child(root, null, CHANNEL);
      }
      if (channel == null) {
        throw invalid();
      }
      return new FeedRoot(FeedFlavor.RSS_2_0, channel, channel, channel.getNamespaceURI());
    }
    throw invalid();
  }

  private static boolean isAtomNamespace(Element root, String ns) {
    if (ATOM_1_0.equals(ns) || ATOM_0_3.equals(ns)) {
      return true;
    }
    return ns == null
        && ATOM_VERSIONS.contains(StringUtils.stripToEmpty(root.getAttribute("version")));
  }

  private static List<SubscriptionItem> collectItems(
      Element container, String ns, boolean atom, String entryTag) {
    List<SubscriptionItem> items = new ArrayList<>();
    for (Node node = container.getFirstChild(); node != null; node = node.getNextSibling()) {
      if (!(node instanceof Element entry) || !matches(entry, ns, entryTag)) {
        continue;
      }
      SubscriptionItem item = item(entry, ns, atom);
      if (item != null) {
        items.add(item);
      }
    }
    return items;
  }

  private static boolean hasDirectEntryElement(Element container, String ns, String entryTag) {
    for (Node node = container.getFirstChild(); node != null; node = node.getNextSibling()) {
      if (node instanceof Element entry && matches(entry, ns, entryTag)) {
        return true;
      }
    }
    return false;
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

  private static SubscriptionItem item(Element entry, String ns, boolean atom) {
    String title = title(entry, ns, atom);
    String author = author(entry, ns, atom);
    String url = link(entry, ns, atom);
    Element guid = atom ? child(entry, ns, "id") : child(entry, ns, "guid");
    String id = text(guid);
    if (!atom && id == null) {
      id = StringUtils.stripToNull(entry.getAttributeNS(RDF, "about"));
      if (url == null && id != null) {
        url = resolvePublicLink(entry, id);
      }
    }
    if (!atom
        && url == null
        && id != null
        && guid != null
        && !"false".equalsIgnoreCase(guid.getAttribute("isPermaLink"))) {
      url = SubscriptionMarkup.publicUrl(id);
    }
    Instant published = published(entry, ns, atom);
    Element content = atom ? child(entry, ns, "content") : child(entry, CONTENT, "encoded");
    Body body = body(content, url, atom);
    boolean full = !body.markdown().isBlank();
    if (!full) {
      Element summary = atom ? child(entry, ns, "summary") : child(entry, ns, "description");
      body = body(summary, url, atom);
    }
    if (title == null && url == null && body.markdown().isBlank()) {
      return null;
    }
    String label = StringUtils.firstNonBlank(title, body.preview(), url, "无标题");
    String stableId = SubscriptionFeedSupport.key(id, url, label, author, published);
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

  private static String title(Element parent, String ns, boolean atom) {
    Element title = child(parent, ns, TITLE);
    String value = text(title);
    if (value != null && atom && "html".equalsIgnoreCase(title.getAttribute(TYPE))) {
      value = StringUtils.stripToNull(Jsoup.parse(value).text());
    }
    SubscriptionFeedSupport.validateTitleLength(value);
    return value;
  }

  private static String author(Element entry, String ns, boolean atom) {
    String value;
    if (atom) {
      Element author = child(entry, ns, AUTHOR);
      if (author == null) {
        author = child((Element) entry.getParentNode(), ns, AUTHOR);
      }
      value = text(child(author, ns, "name"));
    } else {
      value =
          StringUtils.firstNonBlank(
              text(child(entry, DC, "creator")), text(child(entry, ns, AUTHOR)));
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
    SubscriptionFeedSupport.validateAuthorLength(value);
    return value;
  }

  private static String link(Element parent, String ns, boolean atom) {
    String preferred = null;
    int bestRank = Integer.MAX_VALUE;
    for (Node node = parent.getFirstChild(); node != null; node = node.getNextSibling()) {
      if (!(node instanceof Element element) || !matches(element, ns, LINK)) {
        continue;
      }
      String rel = element.getAttribute("rel").strip();
      if (atom && !rel.isEmpty() && !"alternate".equalsIgnoreCase(rel)) {
        continue;
      }
      String href = atom ? element.getAttribute("href") : text(element);
      String safe = resolvePublicLink(element, href);
      if (safe == null) {
        continue;
      }
      if (!atom) {
        return safe;
      }
      int rank = atomLinkRank(element.getAttribute(TYPE));
      if (rank == 0) {
        return safe;
      }
      if (rank < bestRank) {
        bestRank = rank;
        preferred = safe;
      }
    }
    return preferred;
  }

  private static int atomLinkRank(String rawType) {
    String mime = StringUtils.substringBefore(rawType, ";").strip().toLowerCase(Locale.ROOT);
    if ("text/html".equals(mime)) {
      return 0;
    }
    if (mime.isEmpty() || XHTML_MIME.equals(mime)) {
      return 1;
    }
    return 2;
  }

  private static String resolvePublicLink(Element element, String href) {
    if (StringUtils.isBlank(href) || element.getBaseURI() == null) {
      return null;
    }
    try {
      String resolved = URI.create(element.getBaseURI()).resolve(href.strip()).toString();
      return SubscriptionMarkup.publicUrl(resolved);
    } catch (IllegalArgumentException _) {
      // 忽略单个非法链接。即使没有链接，正文也可以阅读和收集。
      return null;
    }
  }

  private static Instant published(Element entry, String ns, boolean atom) {
    String value =
        atom
            ? StringUtils.firstNonBlank(
                text(child(entry, ns, "published")),
                text(child(entry, ns, "updated")),
                text(child(entry, ns, "issued")),
                text(child(entry, ns, "modified")),
                text(child(entry, ns, "created")))
            : StringUtils.firstNonBlank(
                text(child(entry, ns, "pubDate")), text(child(entry, DC, "date")));
    return SubscriptionFeedSupport.parsePublished(value);
  }

  private static Body body(Element source, String url, boolean atom) {
    if (source == null || (atom && source.hasAttribute("src"))) {
      return new Body("", "");
    }
    String type = source.getAttribute(TYPE).strip().toLowerCase(Locale.ROOT);
    String mode = source.getAttribute("mode").strip().toLowerCase(Locale.ROOT);
    boolean xhtml = atom && isXmlMarkupBody(source, type, mode);
    boolean plain = atom && isPlainAtomBody(type, mode);
    if (atom && !plain && !xhtml && !isHtmlAtomType(type)) {
      return new Body("", "");
    }
    String base = !atom && url != null ? url : source.getBaseURI();
    String input = xhtml ? serializeMarkup(source) : source.getTextContent();
    return SubscriptionMarkup.body(input, StringUtils.defaultString(base), plain);
  }

  private static boolean isXmlMarkupBody(Element source, String type, String mode) {
    return "xhtml".equals(type)
        || "xml".equals(mode)
        || (XHTML_MIME.equals(type) && hasElementChild(source));
  }

  private static boolean isPlainAtomBody(String type, String mode) {
    return !"xml".equals(mode)
        && (type.isEmpty() || "text".equals(type) || "text/plain".equals(type));
  }

  private static boolean isHtmlAtomType(String type) {
    return "html".equals(type) || "text/html".equals(type) || XHTML_MIME.equals(type);
  }

  private static boolean hasElementChild(Element parent) {
    for (Node node = parent.getFirstChild(); node != null; node = node.getNextSibling()) {
      if (node instanceof Element) {
        return true;
      }
    }
    return false;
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
