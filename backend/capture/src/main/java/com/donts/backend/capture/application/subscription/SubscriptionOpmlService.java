package com.donts.backend.capture.application.subscription;

import com.donts.backend.capture.application.subscription.dto.SubscriptionViews.Group;
import com.donts.backend.capture.application.subscription.dto.SubscriptionViews.OpmlExport;
import com.donts.backend.capture.application.subscription.dto.SubscriptionViews.OpmlImportFailure;
import com.donts.backend.capture.application.subscription.dto.SubscriptionViews.OpmlImportResult;
import com.donts.backend.capture.application.subscription.dto.SubscriptionViews.Source;
import com.donts.backend.capture.application.subscription.port.SubscriptionCatalogStore;
import com.donts.backend.capture.application.subscription.port.SubscriptionReader;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionFeed;
import com.donts.backend.capture.domain.model.CaptureValidation;
import com.donts.backend.common.digest.DigestUtils;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.io.StringWriter;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.Semaphore;
import javax.xml.XMLConstants;
import javax.xml.parsers.DocumentBuilderFactory;
import javax.xml.parsers.ParserConfigurationException;
import javax.xml.transform.OutputKeys;
import javax.xml.transform.TransformerException;
import javax.xml.transform.TransformerFactory;
import javax.xml.transform.dom.DOMSource;
import javax.xml.transform.stream.StreamResult;
import lombok.RequiredArgsConstructor;
import org.apache.commons.lang3.StringUtils;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Transactional;
import org.w3c.dom.Document;
import org.w3c.dom.Element;
import org.w3c.dom.Node;
import org.xml.sax.SAXException;
import org.xml.sax.helpers.DefaultHandler;

/** OPML 2.0 导出与有界并发安全导入。 */
@Service
@RequiredArgsConstructor
public class SubscriptionOpmlService {
  /** 允许导入的最大 OPML 字节数（1 MiB）。 */
  private static final int MAX_OPML_BYTES = 1024 * 1024;

  /** 单次 OPML 导入允许的最大订阅源数量。 */
  private static final int MAX_IMPORT_SOURCES = 100;

  /** 单次批量导入时的并发抓取上限。 */
  private static final int MAX_CONCURRENT_FETCHES = 4;

  /** 分组名称最大码点数。 */
  private static final int GROUP_NAME_LIMIT = 100;

  /** OPML 元素与属性常量。 */
  private static final String OUTLINE_TAG = "outline";

  private static final String TITLE_ATTR = "title";
  private static final String TEXT_ATTR = "text";

  private final SubscriptionCatalogStore catalog;
  private final SubscriptionCatalogService catalogService;
  private final SubscriptionIngestion ingestion;
  private final SubscriptionReader reader;

  private record OpmlItem(String title, String feedUrl, String groupName) {}

  private sealed interface FetchOutcome permits FetchSuccess, FetchFailure {}

  private record FetchSuccess(
      OpmlItem item, SubscriptionFeed feed, String etag, String lastModified, boolean reactivate)
      implements FetchOutcome {}

  private record FetchFailure(OpmlItem item, String reason) implements FetchOutcome {}

  @Transactional(readOnly = true, isolation = Isolation.REPEATABLE_READ)
  public OpmlExport exportOpml(String ownerId) {
    List<Group> groups = catalog.listGroups(ownerId);
    List<Source> activeSources =
        catalog.listSources(ownerId).stream().filter(Source::active).toList();
    Map<String, List<Source>> byGroup = new LinkedHashMap<>();
    for (Group group : groups) {
      byGroup.put(group.id(), new ArrayList<>());
    }
    List<Source> ungrouped = new ArrayList<>();
    for (Source source : activeSources) {
      if (source.groupId() != null && byGroup.containsKey(source.groupId())) {
        byGroup.get(source.groupId()).add(source);
      } else {
        ungrouped.add(source);
      }
    }
    String xml = renderOpml(groups, byGroup, ungrouped);
    return new OpmlExport(xml, activeSources.size());
  }

  public OpmlImportResult importOpml(String ownerId, String opmlXml) {
    if (StringUtils.isBlank(opmlXml)) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    byte[] bytes = opmlXml.getBytes(StandardCharsets.UTF_8);
    if (bytes.length > MAX_OPML_BYTES) {
      throw new BusinessException(ErrorCode.PAYLOAD_TOO_LARGE);
    }
    List<OpmlItem> parsed = parseOpml(bytes);
    if (parsed.isEmpty()) {
      return new OpmlImportResult(0, 0, 0, 0, List.of());
    }

    Map<String, String> groupIdsByName = new HashMap<>();
    for (Group group : catalog.listGroups(ownerId)) {
      groupIdsByName.putIfAbsent(group.name(), group.id());
    }

    List<OpmlItem> pending = new ArrayList<>();
    List<OpmlImportFailure> failures = new ArrayList<>();
    int skipped = 0;

    for (OpmlItem item : parsed) {
      String normalized;
      try {
        normalized = SubscriptionFeed.normalizeUserUrl(item.feedUrl());
      } catch (BusinessException failure) {
        failures.add(new OpmlImportFailure(item.title(), item.feedUrl(), failure.getMessage()));
        continue;
      }
      Source existing = catalog.findByFeedKey(ownerId, DigestUtils.sha256Hex(normalized));
      if (existing != null && existing.active()) {
        skipped++;
        continue;
      }
      pending.add(new OpmlItem(item.title(), normalized, item.groupName()));
    }

    List<FetchOutcome> outcomes = fetchConcurrently(ownerId, pending);
    int added = 0;
    int reactivated = 0;
    for (FetchOutcome outcome : outcomes) {
      if (outcome instanceof FetchFailure failure) {
        failures.add(
            new OpmlImportFailure(
                failure.item().title(), failure.item().feedUrl(), failure.reason()));
        continue;
      }
      FetchSuccess success = (FetchSuccess) outcome;
      String groupId = resolveGroupId(ownerId, success.item().groupName(), groupIdsByName);
      boolean wasInactive =
          catalog.findByFeedKey(ownerId, DigestUtils.sha256Hex(success.feed().feedUrl())) != null;
      ingestion.addSource(ownerId, groupId, success.feed(), success.etag(), success.lastModified());
      if (wasInactive) {
        reactivated++;
      } else {
        added++;
      }
    }

    return new OpmlImportResult(parsed.size(), added, reactivated, skipped, List.copyOf(failures));
  }

  private String resolveGroupId(
      String ownerId, String groupName, Map<String, String> groupIdsByName) {
    if (StringUtils.isBlank(groupName)) {
      return null;
    }
    String trimmed = CaptureValidation.truncateCodePoints(groupName.strip(), GROUP_NAME_LIMIT);
    String existingId = groupIdsByName.get(trimmed);
    if (existingId != null) {
      return existingId;
    }
    Group created = catalogService.createGroup(ownerId, trimmed);
    groupIdsByName.put(created.name(), created.id());
    return created.id();
  }

  private List<FetchOutcome> fetchConcurrently(String ownerId, List<OpmlItem> items) {
    if (items.isEmpty()) {
      return List.of();
    }
    Semaphore permits = new Semaphore(MAX_CONCURRENT_FETCHES);
    try (var executor = Executors.newVirtualThreadPerTaskExecutor()) {
      List<Future<FetchOutcome>> futures = new ArrayList<>(items.size());
      for (OpmlItem item : items) {
        futures.add(
            executor.submit(
                () -> {
                  permits.acquire();
                  try {
                    SubscriptionReader.ConditionalFetch fetched =
                        reader.fetch(ownerId, item.feedUrl(), null, null);
                    SubscriptionFeed feed =
                        fetched != null && fetched.feed() != null
                            ? fetched.feed()
                            : reader.fetch(ownerId, item.feedUrl());
                    return new FetchSuccess(
                        item,
                        feed,
                        fetched == null ? null : fetched.etag(),
                        fetched == null ? null : fetched.lastModified(),
                        false);
                  } catch (BusinessException failure) {
                    return new FetchFailure(item, failure.getMessage());
                  } catch (RuntimeException _) {
                    return new FetchFailure(item, ErrorCode.SUBSCRIPTION_FETCH_FAILED.getDesc());
                  } finally {
                    permits.release();
                  }
                }));
      }
      List<FetchOutcome> outcomes = new ArrayList<>(items.size());
      for (Future<FetchOutcome> future : futures) {
        try {
          outcomes.add(future.get());
        } catch (InterruptedException interrupted) {
          Thread.currentThread().interrupt();
          throw new BusinessException(ErrorCode.SUBSCRIPTION_FETCH_FAILED);
        } catch (ExecutionException execution) {
          throw new BusinessException(ErrorCode.SUBSCRIPTION_FETCH_FAILED);
        }
      }
      return outcomes;
    }
  }

  private static List<OpmlItem> parseOpml(byte[] bytes) {
    Element root;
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
      builder.setErrorHandler(new DefaultHandler());
      root = builder.parse(new ByteArrayInputStream(bytes)).getDocumentElement();
    } catch (ParserConfigurationException failure) {
      throw new IllegalStateException("Secure XML parser unavailable", failure);
    } catch (IOException | SAXException _) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }

    if (!"opml".equalsIgnoreCase(root.getLocalName())) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    Element body = childElement(root, "body");
    if (body == null) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    Map<String, OpmlItem> deduplicated = new LinkedHashMap<>();
    collectOutlines(body, null, deduplicated);
    return List.copyOf(deduplicated.values());
  }

  private static void collectOutlines(
      Element parent, String currentGroup, Map<String, OpmlItem> collected) {
    for (Node node = parent.getFirstChild(); node != null; node = node.getNextSibling()) {
      if (!(node instanceof Element element)
          || !OUTLINE_TAG.equalsIgnoreCase(element.getLocalName())) {
        continue;
      }
      String xmlUrl = StringUtils.stripToNull(element.getAttribute("xmlUrl"));
      if (xmlUrl == null) {
        xmlUrl = StringUtils.stripToNull(element.getAttribute("xmlurl"));
      }
      String label =
          StringUtils.firstNonBlank(
              StringUtils.stripToNull(element.getAttribute(TITLE_ATTR)),
              StringUtils.stripToNull(element.getAttribute(TEXT_ATTR)));
      if (xmlUrl != null) {
        if (collected.size() >= MAX_IMPORT_SOURCES) {
          throw new BusinessException(ErrorCode.SUBSCRIPTION_LIMIT);
        }
        String key = xmlUrl.strip();
        collected.putIfAbsent(
            key, new OpmlItem(StringUtils.defaultString(label, key), key, currentGroup));
      } else {
        String nextGroup = StringUtils.firstNonBlank(currentGroup, label);
        collectOutlines(element, nextGroup, collected);
      }
    }
  }

  private static Element childElement(Element parent, String localName) {
    for (Node node = parent.getFirstChild(); node != null; node = node.getNextSibling()) {
      if (node instanceof Element element && localName.equalsIgnoreCase(element.getLocalName())) {
        return element;
      }
    }
    return null;
  }

  private static String renderOpml(
      List<Group> groups, Map<String, List<Source>> byGroup, List<Source> ungrouped) {
    try {
      DocumentBuilderFactory factory = DocumentBuilderFactory.newDefaultNSInstance();
      factory.setFeature(XMLConstants.FEATURE_SECURE_PROCESSING, true);
      Document doc = factory.newDocumentBuilder().newDocument();
      Element opml = doc.createElement("opml");
      opml.setAttribute("version", "2.0");
      doc.appendChild(opml);

      Element head = doc.createElement("head");
      Element title = doc.createElement(TITLE_ATTR);
      title.setTextContent("DontsApp Subscriptions");
      head.appendChild(title);
      opml.appendChild(head);

      Element body = doc.createElement("body");
      opml.appendChild(body);

      for (Group group : groups) {
        List<Source> children = byGroup.getOrDefault(group.id(), List.of());
        if (children.isEmpty()) {
          continue;
        }
        Element folder = doc.createElement(OUTLINE_TAG);
        folder.setAttribute(TEXT_ATTR, group.name());
        folder.setAttribute(TITLE_ATTR, group.name());
        for (Source source : children) {
          folder.appendChild(sourceOutline(doc, source));
        }
        body.appendChild(folder);
      }
      for (Source source : ungrouped) {
        body.appendChild(sourceOutline(doc, source));
      }

      TransformerFactory transformers = TransformerFactory.newDefaultInstance();
      transformers.setFeature(XMLConstants.FEATURE_SECURE_PROCESSING, true);
      transformers.setAttribute(XMLConstants.ACCESS_EXTERNAL_DTD, "");
      transformers.setAttribute(XMLConstants.ACCESS_EXTERNAL_STYLESHEET, "");
      var transformer = transformers.newTransformer();
      transformer.setOutputProperty(OutputKeys.ENCODING, "UTF-8");
      transformer.setOutputProperty(OutputKeys.INDENT, "yes");
      StringWriter writer = new StringWriter();
      transformer.transform(new DOMSource(doc), new StreamResult(writer));
      return writer.toString();
    } catch (ParserConfigurationException | TransformerException failure) {
      throw new IllegalStateException("Failed to render OPML", failure);
    }
  }

  private static Element sourceOutline(Document doc, Source source) {
    Element outline = doc.createElement(OUTLINE_TAG);
    outline.setAttribute("type", "rss");
    outline.setAttribute(TEXT_ATTR, source.title());
    outline.setAttribute(TITLE_ATTR, source.title());
    outline.setAttribute("xmlUrl", source.feedUrl());
    if (StringUtils.isNotBlank(source.siteUrl())) {
      outline.setAttribute("htmlUrl", source.siteUrl());
    }
    return outline;
  }
}
