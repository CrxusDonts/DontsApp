package com.donts.backend.capture.infrastructure.web;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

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
            FEED.formatted("<x>".repeat(80) + "</x>".repeat(80)),
            FEED.formatted("<item><title>x</title></item>".repeat(501)))) {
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
