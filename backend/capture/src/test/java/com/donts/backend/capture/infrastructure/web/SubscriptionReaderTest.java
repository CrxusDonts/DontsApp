package com.donts.backend.capture.infrastructure.web;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import com.donts.backend.capture.application.subscription.port.SubscriptionReader.ConditionalFetch;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionFeed;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionItem;
import com.donts.backend.capture.domain.snapshot.model.SnapshotFailure;
import com.donts.backend.capture.infrastructure.web.WebTransport.Content;
import com.donts.backend.capture.infrastructure.web.WebTransport.FetchSpec;
import com.donts.backend.capture.infrastructure.web.WebTransport.Response;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.net.OutboundProxyConfig;
import com.donts.backend.common.net.OutboundProxyResolver;
import java.io.ByteArrayOutputStream;
import java.net.InetAddress;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.zip.Deflater;
import java.util.zip.DeflaterOutputStream;
import java.util.zip.GZIPOutputStream;
import org.apache.hc.core5.http.io.entity.ByteArrayEntity;
import org.apache.hc.core5.http.message.BasicClassicHttpResponse;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.support.StaticListableBeanFactory;

class SubscriptionReaderTest {
  private static final String BASE = "https://example.org/";
  private static final String XML = "application/rss+xml; charset=utf-8";
  private static final String FEED =
      """
      <rss version="2.0" xmlns:content="http://purl.org/rss/1.0/modules/content/">
        <channel><title>工程手记</title><link>/</link>%s</channel>
      </rss>
      """;
  private static final String ATOM =
      """
      <feed xmlns="http://www.w3.org/2005/Atom" xml:base="https://blog.example.org/archive/">
        <title>工程手记 Atom</title><link rel="self" href="feed"/><link href="/"/>
        <entry><id>x</id><title>文章</title><link href="../a?q=1&amp;lang=zh"/>
          <author><name>作者甲</name></author><published>2026-12-13T08:00:00+08:00</published>
          <content type="xhtml"><div xmlns="http://www.w3.org/1999/xhtml">
            <h2>章节</h2><p>文字 <a href="/detail">资料</a></p><pre>fn()</pre></div></content>
        </entry>
        <entry><title>无链接</title><summary>1 &lt; 2</summary></entry>
      </feed>
      """;

  @Test
  void discoversOnlyDeclaredPublicFeedsUsingTheFinalPageUrl() {
    List<String> hits = new ArrayList<>();
    SubscriptionWebReader reader =
        reader(
            (uri, ips, deadline, spec) -> {
              hits.add(uri.toString());
              assertThat(spec.authorizationHeader()).isNull();
              return switch (uri.getPath()) {
                case "/" -> new Response(302, null, "/blog/index", null);
                case "/blog/index" ->
                    ok(
                        "text/html",
                        """
            <link rel="alternate" type="application/rss+xml" href="http://127.0.0.1/feed">
            <link rel="alternate" type="application/rss+xml" href="bad">
            <link rel="alternate" type="application/rss+xml" href="news.xml">
            <link rel="alternate" type="application/rss+xml" href="news.xml#again">
            <link rel="alternate" type="application/atom+xml" href="/atom">
            <img src="https://images.example.org/tracking.png">
            """);
                case "/blog/bad" -> ok(XML, "<html/>");
                case "/blog/news.xml" -> ok(XML, FEED.formatted(""));
                case "/atom" -> ok("application/atom+xml", ATOM);
                default -> throw new AssertionError(uri);
              };
            },
            false);
    List<SubscriptionFeed> result = reader.discover("owner", "HTTPS://EXAMPLE.org:443#home");
    assertThat(result)
        .extracting(SubscriptionFeed::feedUrl)
        .containsExactly(BASE + "blog/news.xml", BASE + "atom");
    assertThat(result.getFirst().items()).isEmpty();
    assertThat(hits).hasSize(5);
    SubscriptionFeed atom = result.getLast();
    assertThat(atom.siteUrl()).isEqualTo("https://blog.example.org/");
    SubscriptionItem first = atom.items().getFirst();
    assertThat(first.author()).isEqualTo("作者甲");
    assertThat(first.publishedAt()).isEqualTo(Instant.parse("2026-12-13T00:00:00Z"));
    assertThat(first.url()).isEqualTo("https://blog.example.org/a?q=1&lang=zh");
    assertThat(first.markdown()).contains("## 章节", "[资料](https://blog.example.org/detail)", "fn()");
    assertThat(atom.items().getLast().url()).isNull();
    assertThat(atom.items().getLast().contentKind()).isEqualTo("summary");
  }

  @Test
  void prioritizesGuidAndBodyPreservingReadableMarkupButNoExternalLoads() {
    String entries =
        """
        <item><title>旧</title><guid isPermaLink="false">id</guid><pubDate>Sat, 12 Dec 2026 14:00:00 GMT</pubDate></item>
        <item><guid>id</guid><title>新的标题</title><link>/posts/a?foo=1&amp;b=2</link>
          <pubDate>Sun, 13 Dec 2026 03:17:46 GMT</pubDate>
          <description><![CDATA[来源摘要]]></description>
          <content:encoded><![CDATA[<h2>小节</h2><p>正文 <a href="/ok">链接</a>
            <a href="javascript:alert(0)">禁用</a><a href="dontsapp://capture">内部</a>
            <img src="/tracking.png" alt="插图"></p><iframe src="/escape">不显示</iframe>
            <script>bad()</script><ol><li>第一项</li></ol><blockquote>引用</blockquote>]]></content:encoded>
        </item>
        <item><title>摘要文</title><description>只有摘要</description></item>
        <item><title>短文</title><link>http://127.0.0.1/private</link></item>
        """;
    SubscriptionFeed feed = feed(FEED.formatted(entries));
    assertThat(feed.items()).hasSize(3);
    SubscriptionItem first = feed.items().getFirst();
    assertThat(first.title()).isEqualTo("新的标题");
    assertThat(first.url()).isEqualTo(BASE + "posts/a?foo=1&b=2");
    assertThat(first.contentKind()).isEqualTo("body");
    assertThat(first.markdown())
        .contains("## 小节", "[链接](https://example.org/ok)", "插图", "1. 第一项", "> 引用")
        .doesNotContain("javascript:", "dontsapp:", "tracking", "bad()", "不显示", "来源摘要");
    assertThat(feed.items().get(1).contentKind()).isEqualTo("summary");
    assertThat(feed.items().getLast().url()).isNull();
    assertThat(feed(FEED.formatted(entries.replace("新的标题", "修订"))).items().getFirst().key())
        .isEqualTo(first.key());
    assertThat(
            feed(FEED.formatted(
                    "<item><description>" + "长".repeat(120001) + "</description></item>"))
                .items()
                .getFirst()
                .markdown())
        .hasSize(120001);
  }

  @Test
  void rejectsEntitiesMalformedFeedsOverBudgetDocumentsAndPrivateHops() {
    for (String xml :
        List.of(
            "<html/>",
            "<rss version='2.0'><channel>",
            "<feed/>",
            "<rss/>",
            "<!DOCTYPE rss [<!ENTITY leak SYSTEM 'file:///does-not-exist'>]>"
                + FEED.formatted("&leak;"),
            FEED.formatted("<x>".repeat(80) + "</x>".repeat(80)))) {
      assertThatThrownBy(() -> feed(xml)).isInstanceOf(BusinessException.class);
    }
    SubscriptionWebReader blocked =
        reader(
            (uri, ips, deadline, spec) -> new Response(302, null, "http://127.0.0.1/", null),
            false);
    assertThatThrownBy(() -> blocked.discover("o", BASE))
        .isInstanceOfSatisfying(
            BusinessException.class,
            e -> assertThat(e.getCode()).isEqualTo(ErrorCode.SUBSCRIPTION_URL_BLOCKED));
  }

  @Test
  void truncatesFeedsExceeding500ItemsKeepingNewest() {
    StringBuilder items = new StringBuilder();
    for (int i = 1; i <= 505; i++) {
      // 最早发布的排在前面，验证会按时间排序并保留最新的 500 篇。
      int day = (i - 1) % 28 + 1;
      int month = (i - 1) / 28 + 1;
      int year = 2020 + (month - 1) / 12;
      int monthOfYear = (month - 1) % 12 + 1;
      items.append(
          """
          <item>
            <guid>item-%d</guid>
            <title>文章-%d</title>
            <pubDate>%04d-%02d-%02dT00:00:00Z</pubDate>
          </item>
          """
              .formatted(i, i, year, monthOfYear, day));
    }
    SubscriptionFeed parsed = feed(FEED.formatted(items));
    assertThat(parsed.items()).hasSize(500);
    assertThat(parsed.items().getFirst().title()).isEqualTo("文章-505");
    assertThat(parsed.items().getLast().title()).isEqualTo("文章-6");
  }

  @Test
  void parsesFlexibleDatesRelaxedVersionsRss1Atom03JsonFeedAndPrefersHtmlAlternate() {
    String rss2Relaxed =
        """
        <rss version=" 0.92 " xmlns="http://backend.userland.com/rss2">
          <channel>
            <title>兼容源</title>
            <link>https://example.org/</link>
            <item><guid>1</guid><title>t1</title><pubDate>Sun, 13 Dec 2026 9:05:00 EST</pubDate></item>
            <item><guid>2</guid><title>t2</title><pubDate>Sun, 13 Dec 2026 09:05:00 EDT</pubDate></item>
            <item><guid>3</guid><title>t3</title><pubDate>Sun, 13 Dec 2026 09:05:00 PST</pubDate></item>
            <item><guid>4</guid><title>t4</title><pubDate>Sun, 13 Dec 2026 09:05:00 PDT</pubDate></item>
            <item><guid>5</guid><title>t5</title><pubDate>Sun, 13 Dec 2026 09:05:00 CST</pubDate></item>
            <item><guid>6</guid><title>t6</title><pubDate>Sun, 13 Dec 2026 09:05:00 JST</pubDate></item>
            <item><guid>7</guid><title>t7</title><pubDate>13 Dec 2026 9:05 UTC</pubDate></item>
            <item><guid>8</guid><title>t8</title><pubDate>Sun, 13 Dec 2026 09:05:00 Z</pubDate></item>
            <item><guid>9</guid><title>t9</title><pubDate>2026-12-13 9:05:00Z</pubDate></item>
            <item><guid>10</guid><title>t10</title><pubDate>2026-12-13 09:05:00</pubDate></item>
            <item><guid>11</guid><title>t11</title><pubDate>2026-12-13</pubDate></item>
          </channel>
        </rss>
        """;
    SubscriptionFeed relaxed = feed(rss2Relaxed);
    assertThat(relaxed.items())
        .extracting(SubscriptionItem::publishedAt)
        .containsExactlyInAnyOrder(
            Instant.parse("2026-12-13T14:05:00Z"),
            Instant.parse("2026-12-13T13:05:00Z"),
            Instant.parse("2026-12-13T17:05:00Z"),
            Instant.parse("2026-12-13T16:05:00Z"),
            Instant.parse("2026-12-13T15:05:00Z"),
            Instant.parse("2026-12-13T00:05:00Z"),
            Instant.parse("2026-12-13T09:05:00Z"),
            Instant.parse("2026-12-13T09:05:00Z"),
            Instant.parse("2026-12-13T09:05:00Z"),
            Instant.parse("2026-12-13T09:05:00Z"),
            Instant.parse("2026-12-13T00:00:00Z"));

    String rss1 =
        """
        <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"
                 xmlns="http://purl.org/rss/1.0/"
                 xmlns:dc="http://purl.org/dc/elements/1.1/">
          <channel rdf:about="https://example.org/rss1">
            <title>RDF 源</title>
            <link>https://example.org/</link>
          </channel>
          <item rdf:about="https://example.org/rdf-item">
            <title>RDF 条目</title>
            <link>https://example.org/rdf-item</link>
            <description>摘要</description>
            <dc:date>2026-12-12</dc:date>
            <dc:creator>编辑</dc:creator>
          </item>
        </rdf:RDF>
        """;
    SubscriptionFeed rdfFeed = feed(rss1);
    assertThat(rdfFeed.title()).isEqualTo("RDF 源");
    assertThat(rdfFeed.items()).hasSize(1);
    assertThat(rdfFeed.items().getFirst().author()).isEqualTo("编辑");
    assertThat(rdfFeed.items().getFirst().publishedAt())
        .isEqualTo(Instant.parse("2026-12-12T00:00:00Z"));

    String atom03 =
        """
        <feed version="0.3" xmlns="http://purl.org/atom/ns#">
          <title>Atom 0.3</title>
          <link rel="alternate" type="application/atom+xml" href="https://example.org/atom03.xml"/>
          <link rel="alternate" type="text/html" href="https://example.org/html-home"/>
          <entry>
            <id>a03-1</id>
            <title>多链接条目</title>
            <link rel="alternate" type="application/json" href="https://example.org/post.json"/>
            <link rel="alternate" type="text/html; charset=utf-8" href="https://example.org/post.html"/>
            <issued>2026-12-13T08:00:00Z</issued>
            <content type="text/html" mode="escaped">&lt;p&gt;正文&lt;/p&gt;</content>
          </entry>
        </feed>
        """;
    SubscriptionFeed atomFeed = feed(atom03);
    assertThat(atomFeed.siteUrl()).isEqualTo("https://example.org/html-home");
    assertThat(atomFeed.items().getFirst().url()).isEqualTo("https://example.org/post.html");
    assertThat(atomFeed.items().getFirst().contentKind()).isEqualTo("body");

    String jsonFeed =
        """
        {
          "version": "https://jsonfeed.org/version/1.1",
          "title": "JSON 工程源",
          "home_page_url": "https://example.org/",
          "items": [
            {
              "id": "jf-1",
              "url": "/posts/jf-1",
              "title": "JSON 文章",
              "date_published": "2026-12-13 08:30:00Z",
              "authors": [{"name": "作者乙"}],
              "content_html": "<figure><img src='/img.png' alt='图注文字'><figcaption>图标题</figcaption></figure>"
            }
          ]
        }
        """;
    SubscriptionFeed parsedJson =
        reader((uri, ips, deadline, spec) -> ok("application/feed+json", jsonFeed), false)
            .fetch("owner", BASE + "feed.json");
    assertThat(parsedJson.title()).isEqualTo("JSON 工程源");
    assertThat(parsedJson.items()).hasSize(1);
    assertThat(parsedJson.items().getFirst().url()).isEqualTo("https://example.org/posts/jf-1");
    assertThat(parsedJson.items().getFirst().author()).isEqualTo("作者乙");
    assertThat(parsedJson.items().getFirst().markdown()).contains("图注文字", "*图标题*");
  }

  @Test
  void preservesFigureImageAltTextAcrossDirectWrappedAndCaptionedMarkup() {
    String html =
        """
        <figure><img src="https://example.org/a.png" alt="独立图片说明"></figure>
        <figure><img src="https://example.org/b.png" alt="带图注图片 [v1]"><figcaption>说明文字</figcaption></figure>
        <figure><a href="https://example.org/big"><img src="https://example.org/c.png" alt="链接图"></a></figure>
        <figure><picture><img src="https://example.org/d.png" alt="响应式图"></picture></figure>
        """;
    String md =
        feed(FEED.formatted(
                "<item><title>图</title><content:encoded><![CDATA["
                    + html
                    + "]]></content:encoded></item>"))
            .items()
            .getFirst()
            .markdown();
    assertThat(md)
        .contains("独立图片说明", "带图注图片 \\[v1\\]", "*说明文字*", "[链接图](https://example.org/big)", "响应式图")
        .doesNotContain("example.org/a.png", "example.org/b.png");
  }

  @Test
  void gzipIsBoundedAndFeedMimeNeverRelaxesTheExistingWebAndImagePolicy() throws Exception {
    ByteArrayOutputStream bytes = new ByteArrayOutputStream();
    try (GZIPOutputStream stream = new GZIPOutputStream(bytes)) {
      stream.write(FEED.formatted(" ".repeat(4096)).getBytes(StandardCharsets.UTF_8));
    }
    BasicClassicHttpResponse response = new BasicClassicHttpResponse(200);
    response.setHeader("Content-Encoding", "gzip");
    response.setHeader("Content-Type", XML);
    response.setEntity(new ByteArrayEntity(bytes.toByteArray(), null));
    assertThat(
            ApachePinnedTransport.readResponse(response, new FetchSpec(XML, 8192, Content.FEED))
                .body())
        .hasSizeGreaterThan(4096);
    assertThatThrownBy(
            () ->
                ApachePinnedTransport.readResponse(
                    response, new FetchSpec(XML, 1024, Content.FEED)))
        .isInstanceOf(SnapshotFailure.class);
    for (Content type : List.of(Content.HTML, Content.IMAGE, Content.ARTICLE)) {
      assertThatThrownBy(() -> ApachePinnedTransport.validateContentType(XML, type))
          .isInstanceOf(SnapshotFailure.class);
    }

    // x-gzip 与 deflate（zlib 及裸 deflate）均可解压。
    BasicClassicHttpResponse xGzipResponse = new BasicClassicHttpResponse(200);
    xGzipResponse.setHeader("Content-Encoding", "x-gzip");
    xGzipResponse.setHeader("Content-Type", XML);
    xGzipResponse.setEntity(new ByteArrayEntity(bytes.toByteArray(), null));
    assertThat(
            ApachePinnedTransport.readResponse(
                    xGzipResponse, new FetchSpec(XML, 8192, Content.FEED))
                .body())
        .hasSizeGreaterThan(4096);

    byte[] rawFeedBytes = FEED.formatted(" ").getBytes(StandardCharsets.UTF_8);
    ByteArrayOutputStream zlibBytes = new ByteArrayOutputStream();
    try (DeflaterOutputStream deflateStream = new DeflaterOutputStream(zlibBytes)) {
      deflateStream.write(rawFeedBytes);
    }
    BasicClassicHttpResponse deflateResponse = new BasicClassicHttpResponse(200);
    deflateResponse.setHeader("Content-Encoding", "deflate");
    deflateResponse.setHeader("Content-Type", XML);
    deflateResponse.setEntity(new ByteArrayEntity(zlibBytes.toByteArray(), null));
    assertThat(
            ApachePinnedTransport.readResponse(
                    deflateResponse, new FetchSpec(XML, 8192, Content.FEED))
                .body())
        .isEqualTo(rawFeedBytes);

    ByteArrayOutputStream rawDeflateBytes = new ByteArrayOutputStream();
    Deflater rawDeflater = new Deflater(Deflater.DEFAULT_COMPRESSION, true);
    try (DeflaterOutputStream rawStream = new DeflaterOutputStream(rawDeflateBytes, rawDeflater)) {
      rawStream.write(rawFeedBytes);
    } finally {
      rawDeflater.end();
    }
    BasicClassicHttpResponse rawDeflateResponse = new BasicClassicHttpResponse(200);
    rawDeflateResponse.setHeader("Content-Encoding", "deflate");
    rawDeflateResponse.setHeader("Content-Type", XML);
    rawDeflateResponse.setEntity(new ByteArrayEntity(rawDeflateBytes.toByteArray(), null));
    assertThat(
            ApachePinnedTransport.readResponse(
                    rawDeflateResponse, new FetchSpec(XML, 8192, Content.FEED))
                .body())
        .isEqualTo(rawFeedBytes);

    // 200 空体在代理模式下仍必须保留 X-Donts-Final-URL 与校验头，不误报 proxy_unsupported。
    BasicClassicHttpResponse emptyProxied = new BasicClassicHttpResponse(200);
    emptyProxied.setHeader("Content-Type", XML);
    emptyProxied.setHeader("X-Donts-Final-URL", BASE + "feed.xml");
    emptyProxied.setHeader("ETag", "\"e-empty\"");
    Response parsedEmpty =
        ApachePinnedTransport.readResponse(
            emptyProxied, new FetchSpec(XML, 8192, Content.FEED, "Bearer token"));
    assertThat(parsedEmpty.finalUrl()).isEqualTo(BASE + "feed.xml");
    assertThat(parsedEmpty.etag()).isEqualTo("\"e-empty\"");
    assertThat(parsedEmpty.body()).isEmpty();
  }

  @Test
  void supportsConditionalHeadersAnd304NotModifiedDirectAndViaProxy() {
    List<FetchSpec> specs = new ArrayList<>();
    AtomicInteger call = new AtomicInteger();
    SubscriptionWebReader direct =
        reader(
            (uri, ips, deadline, spec) -> {
              specs.add(spec);
              if (call.getAndIncrement() == 0) {
                return new Response(
                    200,
                    XML,
                    null,
                    FEED.formatted("<item><title>首篇</title></item>")
                        .getBytes(StandardCharsets.UTF_8),
                    null,
                    "\"etag-1\"",
                    "Sun, 13 Dec 2026 08:00:00 GMT");
              }
              return new Response(
                  304,
                  null,
                  null,
                  new byte[0],
                  null,
                  "\"etag-2\"",
                  "Mon, 14 Dec 2026 08:00:00 GMT");
            },
            false);

    ConditionalFetch first = direct.fetch("o", BASE + "rss.xml", null, null);
    assertThat(first.notModified()).isFalse();
    assertThat(first.etag()).isEqualTo("\"etag-1\"");
    assertThat(first.lastModified()).isEqualTo("Sun, 13 Dec 2026 08:00:00 GMT");
    assertThat(first.feed().items()).hasSize(1);

    ConditionalFetch second =
        direct.fetch("o", BASE + "rss.xml", first.etag(), first.lastModified());
    assertThat(second.notModified()).isTrue();
    assertThat(second.feed()).isNull();
    assertThat(second.etag()).isEqualTo("\"etag-2\"");
    assertThat(second.lastModified()).isEqualTo("Mon, 14 Dec 2026 08:00:00 GMT");
    assertThat(specs.get(1).ifNoneMatch()).isEqualTo("\"etag-1\"");
    assertThat(specs.get(1).ifModifiedSince()).isEqualTo("Sun, 13 Dec 2026 08:00:00 GMT");

    SubscriptionWebReader proxiedNotModified =
        reader(
            (uri, ips, deadline, spec) -> {
              assertThat(spec.ifNoneMatch()).isEqualTo("\"etag-p\"");
              return new Response(
                  304,
                  null,
                  null,
                  new byte[0],
                  BASE + "final.xml",
                  "\"etag-p\"",
                  "Mon, 14 Dec 2026 09:00:00 GMT");
            },
            true);
    ConditionalFetch proxiedResult = proxiedNotModified.fetch("o", BASE, "\"etag-p\"", null);
    assertThat(proxiedResult.notModified()).isTrue();
    assertThat(proxiedResult.feed()).isNull();
    assertThat(proxiedResult.etag()).isEqualTo("\"etag-p\"");
  }

  @Test
  void requiresFinalUrlFromConfiguredProxyAndNeverSilentlyFallsBack() {
    List<String> hosts = new ArrayList<>();
    SubscriptionWebReader proxied =
        reader(
            (uri, ips, deadline, spec) -> {
              hosts.add(uri.getHost());
              assertThat(spec.authorizationHeader()).startsWith("Bearer ");
              return ok(XML, FEED.formatted(""));
            },
            true);
    assertThatThrownBy(() -> proxied.fetch("o", BASE)).isInstanceOf(BusinessException.class);
    assertThatThrownBy(() -> proxied.fetch("o", "http://example.org/"))
        .isInstanceOf(BusinessException.class);
    assertThat(hosts).containsExactly("proxy.example.org");
  }

  @Test
  void normalizesAuthorAndPreservesDistinctTextOnlyEntriesAndPlainParagraphs() {
    String items =
        """
        <item><author>news@example.org (工程手记)</author><description>甲</description></item>
        <item><description>乙</description></item><item><description>丙</description></item>
        """;
    SubscriptionFeed parsed = feed(FEED.formatted(items));
    assertThat(parsed.items()).hasSize(3);
    assertThat(parsed.items().getFirst().author()).isEqualTo("工程手记");
    SubscriptionFeed plain = feed(ATOM.replace("1 &lt; 2", "段落一\n\n段落二"));
    assertThat(plain.items().getLast().markdown()).isEqualTo("段落一\n\n段落二");
  }

  @Test
  void extractsOnlyOnDemandWithoutEmbeddingThirdPartyImages() {
    SubscriptionWebReader reader =
        reader(
            (uri, ips, deadline, spec) ->
                ok(
                    "text/html",
                    "<article><p>原始正文。<img src='/track' alt='图示'></p><script>bad()</script></article>"),
            false);
    assertThat(reader.extract("o", BASE)).contains("原始正文", "图示").doesNotContain("track", "bad()");
  }

  @Test
  void probesWellKnownFeedPathsWhenHtmlOmitsDeclaredAlternatesAndNormalizesBareDomains() {
    SubscriptionWebReader reader =
        reader(
            (uri, ips, deadline, spec) ->
                switch (uri.getPath()) {
                  case "/" ->
                      ok("text/html", "<html><head><title>博客</title></head><body>Hi</body></html>");
                  case "/feed" -> ok("text/html", "<html>not a feed</html>");
                  case "/rss.xml" ->
                      ok(XML, FEED.formatted("<item><guid>p1</guid><title>探测文章</title></item>"));
                  default -> new Response(404, "text/plain", null, new byte[0]);
                },
            false);
    String normalized = SubscriptionFeed.normalizeUserUrl("example.org");
    assertThat(normalized).isEqualTo("https://example.org/");
    List<SubscriptionFeed> discovered = reader.discover("owner", normalized);
    assertThat(discovered).hasSize(1);
    assertThat(discovered.getFirst().feedUrl()).isEqualTo("https://example.org/rss.xml");
    assertThat(discovered.getFirst().items().getFirst().title()).isEqualTo("探测文章");

    assertThatThrownBy(() -> SubscriptionFeed.normalizeUserUrl("ftp://example.org"))
        .isInstanceOf(BusinessException.class);
    assertThatThrownBy(() -> SubscriptionFeed.normalizeUserUrl("http://127.0.0.1/feed"))
        .isInstanceOf(BusinessException.class);
  }

  private SubscriptionFeed feed(String xml) {
    return reader((uri, ips, deadline, spec) -> ok(XML, xml), false).fetch("owner", BASE);
  }

  private static Response ok(String type, String content) {
    return new Response(200, type, null, content.getBytes(StandardCharsets.UTF_8));
  }

  private static SubscriptionWebReader reader(WebTransport transport, boolean proxy) {
    var beans = new StaticListableBeanFactory();
    if (proxy) {
      beans.addBean(
          "resolver",
          (OutboundProxyResolver)
              owner ->
                  Optional.of(
                      new OutboundProxyConfig("https://proxy.example.org", "test-proxy-value")));
    }
    return new SubscriptionWebReader(
        new SafeWebFetcher(transport, beans.getBeanProvider(OutboundProxyResolver.class)) {
          @Override
          List<InetAddress> resolveHost(String host) {
            return List.of(InetAddress.ofLiteral("93.184.216.34"));
          }
        });
  }
}
