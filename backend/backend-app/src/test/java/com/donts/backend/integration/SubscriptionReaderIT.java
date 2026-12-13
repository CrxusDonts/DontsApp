package com.donts.backend.integration;

import static org.assertj.core.api.Assertions.assertThat;
import static org.awaitility.Awaitility.await;
import static org.mockito.Mockito.when;

import com.donts.backend.capture.application.snapshot.port.WebPageFetcher;
import com.donts.backend.capture.application.subscription.port.SubscriptionReader;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionFeed;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionItem;
import com.donts.backend.common.digest.DigestUtils;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.json.JsonUtils;
import com.donts.backend.identity.api.IdentityApi;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.stream.IntStream;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.testcontainers.containers.GenericContainer;
import org.testcontainers.containers.wait.strategy.Wait;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;
import org.testcontainers.postgresql.PostgreSQLContainer;
import tools.jackson.databind.JsonNode;

@Testcontainers
@SpringBootTest(
    webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
    properties = {"backend.agent.worker-enabled=false", "backend.asset.enabled=false"})
class SubscriptionReaderIT {
  private static final String SUBSCRIPTIONS = "/api/v1/subscriptions";
  private static final String ENTRIES = SUBSCRIPTIONS + "/entries";
  private static final String SOURCES = SUBSCRIPTIONS + "/sources";
  private static final String GROUPS = SUBSCRIPTIONS + "/groups";
  private static final String REFRESH = SUBSCRIPTIONS + "/refresh";
  private static final String BATCHES = SUBSCRIPTIONS + "/read-batches";
  private static final String CAPTURES = "/api/v1/captures";
  private static final String TEST_PASSWORD = "isolated-subscription-password-2026";
  private static final String SITE = "https://engineering.example.test";
  private static final String FEED = SITE + "/rss.xml";
  private static final String ATOM = SITE + "/atom.xml";
  private static final Instant PUBLISHED = Instant.parse("2026-12-10T12:00:00Z");

  @Container
  static final PostgreSQLContainer POSTGRES =
      new PostgreSQLContainer(BackendTestSupport.PGVECTOR_IMAGE);

  @Container
  static final GenericContainer<?> REDIS =
      new GenericContainer<>("redis:7.4.2-alpine")
          .withExposedPorts(6379)
          .waitingFor(Wait.forListeningPort());

  @Autowired IdentityApi identity;
  @Autowired JdbcTemplate jdbc;
  @LocalServerPort int port;
  @MockitoBean SubscriptionReader reader;
  @MockitoBean WebPageFetcher webPageFetcher;

  private final HttpClient http =
      HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(4)).build();

  @DynamicPropertySource
  static void isolated(DynamicPropertyRegistry registry) {
    registry.add("spring.datasource.url", POSTGRES::getJdbcUrl);
    registry.add("spring.datasource.username", POSTGRES::getUsername);
    registry.add("spring.datasource.password", POSTGRES::getPassword);
    registry.add("spring.data.redis.host", REDIS::getHost);
    registry.add("spring.data.redis.port", REDIS::getFirstMappedPort);
    registry.add("spring.data.redis.password", () -> "");
  }

  @Test
  void discoveryGroupingStablePagingAndBatchesShareAnAccountOwnedReadingScope() throws Exception {
    Session owner = session();
    Session outsider = session();
    List<SubscriptionItem> initial =
        IntStream.range(0, 12).mapToObj(index -> item("item-" + index, index, "原稿")).toList();
    when(reader.discover(owner.id(), SITE + "/"))
        .thenReturn(List.of(feed(initial), new SubscriptionFeed("备用源", ATOM, null, List.of())));
    when(reader.fetch(owner.id(), FEED)).thenReturn(feed(initial));

    assertStatus(401, "GET", SUBSCRIPTIONS, null, null);
    JsonNode candidates =
        data("POST", SUBSCRIPTIONS + "/discover", owner, Map.of("url", SITE)).get("candidates");
    assertThat(candidates.size()).isEqualTo(2);
    assertThat(candidates.get(0).get("recentTitles").size()).isEqualTo(5);
    assertThat(candidates.get(1).get("siteUrl").isNull()).isTrue();
    assertThat(data("GET", SUBSCRIPTIONS, owner, null).get("sources").size()).isZero();

    String group = data("POST", GROUPS, owner, Map.of("name", " 工程 ")).get("id").asString();
    assertThat(
            data("PATCH", GROUPS + "/" + group, owner, Map.of("name", "工程日志"))
                .get("name")
                .asString())
        .isEqualTo("工程日志");
    assertStatus(404, "DELETE", GROUPS + "/" + group, outsider, null);
    JsonNode source = data("POST", SOURCES, owner, Map.of("feedUrl", FEED, "groupId", group));
    String sourceId = source.get("id").asString();
    assertThat(source.get("unreadCount").asInt()).isEqualTo(10);
    assertThat(source.get("lastError").isNull()).isTrue();
    assertThat(
            data(
                    "POST",
                    SOURCES,
                    owner,
                    Map.of("feedUrl", "HTTPS://ENGINEERING.example.test:443/rss.xml#ignored"))
                .get("id")
                .asString())
        .isEqualTo(sourceId);
    assertStatus(404, "GET", ENTRIES + "?sourceId=" + sourceId, outsider, null);
    assertStatus(400, "GET", ENTRIES + "?sourceId=" + sourceId + "&groupId=" + group, owner, null);

    String groupList = ENTRIES + "?view=all&groupId=" + group;
    JsonNode page = data("GET", groupList + "&limit=4", owner, null);
    JsonNode first = page.get("items").get(0);
    assertThat(first.has("markdown")).isFalse();
    assertThat(first.has("sortAt")).isFalse();
    assertThat(first.get("sourceTitle").asString()).isEqualTo("工程手记");
    assertThat(first.get("captureId").isNull()).isTrue();
    String firstId = first.get("id").asString();
    String cursor = page.get("nextCursor").asString();
    JsonNode next = data("GET", groupList + "&limit=4&cursor=" + cursor, owner, null);
    assertThat(next.get("items").get(0).get("title").asString()).isEqualTo("item-4");
    assertStatus(400, "GET", ENTRIES + "?cursor=" + cursor, owner, null);
    assertStatus(404, "GET", ENTRIES + "/" + firstId, outsider, null);

    JsonNode detail = data("GET", ENTRIES + "/" + firstId, owner, null);
    assertThat(detail.get("entry").get("read").asBoolean()).isFalse();
    assertThat(detail.get("extractedMarkdown").isNull()).isTrue();
    assertThat(data("GET", groupList, owner, null).get("items").size()).isEqualTo(12);

    JsonNode batch = data("POST", BATCHES, owner, Map.of("view", "unread", "groupId", group));
    assertThat(batch.get("count").asInt()).isEqualTo(10);
    String batchPath = BATCHES + "/" + batch.get("id").asString();
    assertStatus(404, "POST", batchPath + "/apply", outsider, null);
    data("PATCH", ENTRIES + "/" + firstId, owner, Map.of("read", false, "starred", true));

    List<SubscriptionItem> updated = new ArrayList<>(initial);
    updated.set(
        0,
        new SubscriptionItem(
            initial.getFirst().key(),
            "更新原稿",
            null,
            SITE + "/item-0",
            PUBLISHED.minusSeconds(4000),
            "body",
            "改好的正文",
            "新摘要"));
    updated.addFirst(item("新文章", -1, "新来的文章"));
    when(reader.fetch(owner.id(), FEED)).thenReturn(feed(updated));
    assertThat(data("POST", REFRESH, owner, Map.of("sourceId", sourceId)).get("count").asInt())
        .isOne();
    waitForRefresh(owner);
    JsonNode refreshed = data("GET", groupList, owner, null).get("items");
    assertThat(refreshed.get(0).get("title").asString()).isEqualTo("新文章");
    assertThat(refreshed.get(1).get("title").asString()).isEqualTo("更新原稿");
    assertThat(refreshed.get(1).get("id").asString()).isEqualTo(firstId);
    assertThat(refreshed.get(1).get("starred").asBoolean()).isTrue();
    assertThat(data("POST", batchPath + "/apply", owner, null).get("count").asInt()).isEqualTo(9);
    assertThat(data("POST", batchPath + "/apply", owner, null).get("count").asInt()).isEqualTo(9);
    assertThat(data("GET", ENTRIES, owner, null).get("items").size()).isEqualTo(2);

    String secondId = refreshed.get(2).get("id").asString();
    data("PATCH", ENTRIES + "/" + secondId, owner, Map.of("starred", true));
    assertThat(data("POST", batchPath + "/undo", owner, null).get("count").asInt()).isEqualTo(8);
    assertThat(data("POST", batchPath + "/undo", owner, null).get("count").asInt()).isEqualTo(8);
    assertThat(data("GET", ENTRIES, owner, null).get("items").size()).isEqualTo(10);
    assertThat(data("DELETE", GROUPS + "/" + group, owner, null).isNull()).isTrue();
    assertThat(
            data("GET", SUBSCRIPTIONS, owner, null).get("sources").get(0).get("groupId").isNull())
        .isTrue();

    data("PATCH", SOURCES + "/" + sourceId, owner, Map.of("active", false));
    assertThat(data("GET", ENTRIES + "?view=all", owner, null).get("items").size()).isZero();
    assertThat(data("GET", ENTRIES + "?view=starred", owner, null).get("items").size())
        .isEqualTo(2);
    assertThat(data("GET", ENTRIES + "?view=all&archived=true", owner, null).get("items").size())
        .isEqualTo(13);
    assertThat(data("POST", SOURCES, owner, Map.of("feedUrl", FEED)).get("id").asString())
        .isEqualTo(sourceId);
    assertThat(data("GET", ENTRIES, owner, null).get("items").size()).isEqualTo(10);
  }

  @Test
  void extractionAndConcurrentSaveFreezeTheChosenRevisionInOneCapture() throws Exception {
    Session owner = session();
    String url = SITE + "/release";
    SubscriptionItem summary =
        new SubscriptionItem(
            DigestUtils.sha256Hex("release"), "发布公告", "作者", url, null, "summary", "来源摘要", "来源摘要");
    when(reader.fetch(owner.id(), FEED)).thenReturn(feed(List.of(summary)));
    data("POST", SOURCES, owner, Map.of("feedUrl", FEED));
    String id = data("GET", ENTRIES, owner, null).get("items").get(0).get("id").asString();
    String path = ENTRIES + "/" + id;
    JsonNode before = data("GET", path, owner, null);
    when(reader.extract(owner.id(), url))
        .thenThrow(new BusinessException(ErrorCode.DEPENDENCY_UNAVAILABLE))
        .thenReturn("## 正文\n\n这是一段可收集的网页正文。");
    assertStatus(503, "POST", path + "/extract", owner, null);
    assertThat(data("GET", path, owner, null).get("markdown").asString()).isEqualTo("来源摘要");
    JsonNode extracted = data("POST", path + "/extract", owner, null);
    assertThat(extracted.get("extractedMarkdown").asString()).contains("网页正文");
    String version = extracted.get("version").asString();
    assertStatus(
        409,
        "POST",
        path + "/save",
        owner,
        Map.of("version", before.get("version").asString(), "contentSource", "feed"));
    assertStatus(
        400,
        "POST",
        path + "/save",
        owner,
        Map.of("version", version, "contentSource", "extracted", "excerpt", "并非选区"));
    assertThat(countCaptures(owner)).isZero();

    Map<String, String> body = Map.of("version", version, "contentSource", "extracted");
    var first =
        http.sendAsync(
            build("POST", path + "/save", owner, body), HttpResponse.BodyHandlers.ofString());
    var second =
        http.sendAsync(
            build("POST", path + "/save", owner, body), HttpResponse.BodyHandlers.ofString());
    String saved = success(first.get(20, TimeUnit.SECONDS)).get("captureId").asString();
    assertThat(success(second.get(20, TimeUnit.SECONDS)).get("captureId").asString())
        .isEqualTo(saved);
    assertThat(countCaptures(owner)).isOne();
    JsonNode snapshot = data("GET", CAPTURES + "/" + saved, owner, null).get("snapshot");
    assertThat(snapshot.get("origin").asString()).isEqualTo("server");
    assertThat(snapshot.get("readableMarkdown").asString()).contains("网页正文");

    data("POST", CAPTURES + "/" + saved + "/trash", owner, null);
    assertThat(data("GET", path, owner, null).get("entry").get("captureTrashed").asBoolean())
        .isTrue();
    JsonNode retry = data("POST", path + "/save", owner, body);
    assertThat(retry.get("captureId").asString()).isEqualTo(saved);
    assertThat(retry.get("trashed").asBoolean()).isTrue();
    data("DELETE", CAPTURES + "/" + saved, owner, null);
    assertThat(data("GET", path, owner, null).get("entry").get("captureId").isNull()).isTrue();
    assertThat(data("POST", path + "/save", owner, body).get("captureId").asString())
        .isNotEqualTo(saved);
    assertThat(countCaptures(owner)).isOne();
  }

  @Test
  void retiredSourceRejectsAnInFlightResultAndExpiredLeaseCanBeReplaced() throws Exception {
    Session owner = session();
    when(reader.fetch(owner.id(), FEED)).thenReturn(feed(List.of(item("首篇", 0, "留存"))));
    String sourceId = data("POST", SOURCES, owner, Map.of("feedUrl", FEED)).get("id").asString();
    var entered = new CountDownLatch(1);
    var release = new CountDownLatch(1);
    var attempts = new AtomicInteger();
    when(reader.fetch(owner.id(), FEED))
        .thenAnswer(
            ignored -> {
              if (attempts.getAndIncrement() == 0) {
                entered.countDown();
                if (!release.await(20, TimeUnit.SECONDS)) {
                  throw new IllegalStateException("test did not release the first refresh");
                }
                return feed(List.of(item("旧租约", -2, "不得合并")));
              }
              return feed(List.of(item("新租约", -1, "允许合并")));
            });

    try {
      assertThat(data("POST", REFRESH, owner, Map.of("sourceId", sourceId)).get("count").asInt())
          .isOne();
      assertThat(entered.await(12, TimeUnit.SECONDS)).isTrue();
      assertThat(data("POST", REFRESH, owner, Map.of("sourceId", sourceId)).get("count").asInt())
          .isZero();
      data("PATCH", SOURCES + "/" + sourceId, owner, Map.of("active", false));
      assertThat(
              data("GET", SUBSCRIPTIONS, owner, null)
                  .get("sources")
                  .get(0)
                  .get("refreshing")
                  .asBoolean())
          .isFalse();

      // Simulate an expired lease left behind by a stopped instance, then queue a new attempt.
      jdbc.update(
          """
          UPDATE capture_subscription_sources
          SET active = TRUE, lease_token = ?, lease_until = now() - interval '1 minute'
          WHERE owner_id = ? AND id = ?
          """,
          UUID.randomUUID().toString(),
          owner.id(),
          sourceId);
      assertThat(data("POST", REFRESH, owner, Map.of("sourceId", sourceId)).get("count").asInt())
          .isOne();
      waitForRefresh(owner);
    } finally {
      release.countDown();
    }
    await()
        .during(Duration.ofMillis(350))
        .atMost(Duration.ofSeconds(5))
        .untilAsserted(
            () -> {
              JsonNode items = data("GET", ENTRIES + "?view=all", owner, null).get("items");
              assertThat(items.size()).isEqualTo(2);
              assertThat(items.get(0).get("title").asString()).isEqualTo("新租约");
            });
  }

  @Test
  void failedRefreshRetainsOldEntriesAndExpiredBatchesCannotApply() throws Exception {
    Session owner = session();
    when(reader.fetch(owner.id(), FEED))
        .thenReturn(feed(List.of(item("首篇", 0, "留存"))))
        .thenThrow(new BusinessException(ErrorCode.DEPENDENCY_UNAVAILABLE));
    JsonNode source = data("POST", SOURCES, owner, Map.of("feedUrl", FEED));
    data("POST", REFRESH, owner, Map.of());
    waitForRefresh(owner);
    JsonNode failed = data("GET", SUBSCRIPTIONS, owner, null).get("sources").get(0);
    assertThat(failed.get("lastSuccessAt")).isEqualTo(source.get("lastSuccessAt"));
    assertThat(failed.get("lastError").asString()).isNotEmpty();
    assertThat(data("GET", ENTRIES, owner, null).get("items").size()).isOne();

    String batch = data("POST", BATCHES, owner, Map.of("view", "all")).get("id").asString();
    jdbc.update(
        """
        UPDATE capture_subscription_read_batches SET expires_at = now() - interval '1 minute'
        WHERE owner_id = ? AND id = ?
        """,
        owner.id(),
        batch);
    assertStatus(404, "POST", BATCHES + "/" + batch + "/apply", owner, null);
  }

  @Test
  void movingAnArchivedSourceDoesNotRestartItAndSwitchingDoesNotLoseGroup() throws Exception {
    Session owner = session();
    when(reader.fetch(owner.id(), FEED)).thenReturn(feed(List.of(item("one", 1, "正文"))));
    String group = data("POST", GROUPS, owner, Map.of("name", "工程")).get("id").asString();
    JsonNode source = data("POST", SOURCES, owner, Map.of("feedUrl", FEED));
    String path = SOURCES + "/" + source.get("id").asString();
    data("PATCH", path, owner, Map.of("active", false));
    JsonNode moved = data("PATCH", path, owner, Map.of("groupId", group));
    assertThat(moved.get("active").asBoolean()).isFalse();
    assertThat(moved.get("refreshing").asBoolean()).isFalse();
    assertThat(moved.get("groupId").asString()).isEqualTo(group);
    assertStatus(400, "PATCH", path, owner, Map.of("groupId", group, "active", true));
    assertStatus(400, "PATCH", path, owner, Map.of());
    assertStatus(400, "PATCH", path, owner, Map.of("active", "true"));
    JsonNode resumed = data("PATCH", path, owner, Map.of("active", true));
    assertThat(resumed.get("groupId").asString()).isEqualTo(group);
    JsonNode archived = data("PATCH", path, owner, Map.of("active", false));
    assertThat(archived.get("groupId").asString()).isEqualTo(group);
    JsonNode cleared =
        data("PATCH", path, owner, java.util.Collections.singletonMap("groupId", null));
    assertThat(cleared.get("groupId").isNull()).isTrue();
    assertThat(cleared.get("active").asBoolean()).isFalse();
  }

  @Test
  void undatedItemsKeepFirstFeedOrderAcrossPageBoundariesAndRefresh() throws Exception {
    Session owner = session();
    List<SubscriptionItem> items =
        IntStream.range(0, 30)
            .mapToObj(
                index -> {
                  String title = "item-" + index;
                  return new SubscriptionItem(
                      DigestUtils.sha256Hex(title),
                      title,
                      null,
                      SITE + "/" + title,
                      null,
                      "body",
                      "正文",
                      "正文");
                })
            .toList();
    when(reader.fetch(owner.id(), FEED)).thenReturn(feed(items)).thenReturn(feed(items.reversed()));
    JsonNode source = data("POST", SOURCES, owner, Map.of("feedUrl", FEED));
    assertThat(source.get("unreadCount").asInt()).isEqualTo(10);
    JsonNode unread = data("GET", ENTRIES, owner, null).get("items");
    assertThat(unread.size()).isEqualTo(10);
    for (int index = 0; index < 10; index++) {
      assertThat(unread.get(index).get("title").asString()).isEqualTo("item-" + index);
    }
    data("POST", REFRESH, owner, Map.of());
    waitForRefresh(owner);
    String query = ENTRIES + "?view=all&limit=7";
    String next = query;
    int seen = 0;
    do {
      JsonNode page = data("GET", next, owner, null);
      for (JsonNode entry : page.get("items")) {
        assertThat(entry.has("feedPriority")).isFalse();
        assertThat(entry.get("title").asString()).isEqualTo("item-" + seen);
        assertThat(entry.get("read").asBoolean()).isEqualTo(seen >= 10);
        seen++;
      }
      next =
          page.get("nextCursor").isNull()
              ? null
              : query + "&cursor=" + page.get("nextCursor").asString();
    } while (next != null);
    assertThat(seen).isEqualTo(30);
  }

  private void waitForRefresh(Session owner) {
    await()
        .atMost(Duration.ofSeconds(15))
        .untilAsserted(
            () ->
                assertThat(
                        data("GET", SUBSCRIPTIONS, owner, null)
                            .get("sources")
                            .get(0)
                            .get("refreshing")
                            .asBoolean())
                    .isFalse());
  }

  private int countCaptures(Session session) {
    return jdbc.queryForObject(
        "SELECT count(*) FROM captures WHERE owner_id=?", Integer.class, session.id());
  }

  private Session session() throws Exception {
    String email = "rss-" + UUID.randomUUID().toString().substring(0, 8) + "@example.test";
    String id = identity.initialize(email, TEST_PASSWORD).id();
    String token =
        data("POST", "/api/v1/auth/login", null, Map.of("email", email, "password", TEST_PASSWORD))
            .get("token")
            .asString();
    return new Session(id, token);
  }

  private JsonNode data(String method, String path, Session session, Object body) throws Exception {
    return success(
        http.send(build(method, path, session, body), HttpResponse.BodyHandlers.ofString()));
  }

  private void assertStatus(int status, String method, String path, Session session, Object body)
      throws Exception {
    HttpResponse<String> response =
        http.send(build(method, path, session, body), HttpResponse.BodyHandlers.ofString());
    assertThat(response.statusCode())
        .as("%s %s: %s", method, path, response.body())
        .isEqualTo(status);
  }

  private static JsonNode success(HttpResponse<String> response) {
    assertThat(response.statusCode())
        .as("%s: %s", response.uri().getPath(), response.body())
        .isEqualTo(200);
    JsonNode json = JsonUtils.fromJson(response.body(), JsonNode.class);
    assertThat(json.get("code").asString()).isEqualTo("success");
    return json.get("data");
  }

  private HttpRequest build(String method, String path, Session session, Object body) {
    HttpRequest.Builder request =
        HttpRequest.newBuilder(URI.create("http://127.0.0.1:" + port + path))
            .timeout(Duration.ofSeconds(20));
    if (session != null) {
      request.header("Authorization", "Bearer " + session.token());
    }
    if (body == null) {
      return request.method(method, HttpRequest.BodyPublishers.noBody()).build();
    }
    return request
        .header("Content-Type", "application/json")
        .method(method, HttpRequest.BodyPublishers.ofString(JsonUtils.toJson(body)))
        .build();
  }

  private static SubscriptionFeed feed(List<SubscriptionItem> items) {
    return new SubscriptionFeed("工程手记", FEED, SITE, items);
  }

  private static SubscriptionItem item(String title, int index, String markdown) {
    return new SubscriptionItem(
        DigestUtils.sha256Hex(title),
        title,
        null,
        SITE + "/" + title,
        PUBLISHED.minusSeconds(60L * index),
        "body",
        markdown,
        markdown);
  }

  private record Session(String id, String token) {}
}
