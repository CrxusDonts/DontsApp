package com.donts.backend.desktop.mcp;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatIllegalArgumentException;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import com.donts.backend.agent.domain.approval.ApprovalState.Outcome;
import com.donts.backend.agent.infrastructure.engine.ToolSearch;
import com.donts.backend.agent.infrastructure.mcp.transport.BoundedMcpHttpClient;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.json.JsonUtils;
import com.donts.backend.desktop.workspace.WorkspaceApproval;
import com.donts.backend.desktop.workspace.WorkspaceRequest;
import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;
import io.agentscope.core.message.TextBlock;
import io.agentscope.core.message.ToolResultBlock;
import io.agentscope.core.message.ToolUseBlock;
import io.agentscope.core.tool.AgentTool;
import io.agentscope.core.tool.ToolCallParam;
import io.agentscope.core.tool.ToolSuspendException;
import java.io.IOException;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.FutureTask;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import reactor.core.scheduler.Schedulers;
import tools.jackson.databind.JsonNode;

/** 只有测试装配会将逻辑 HTTPS 端点换成本次的随机回环服务。未从环境读取任何凭据。 */
class DesktopMcpTest {
  private static final String SERVICE = McpLoopbackFixture.SERVICE;
  private static final String LOOKUP = "lookup_ticket";
  private final String token = UUID.randomUUID().toString();
  private final List<String> traffic = new CopyOnWriteArrayList<>();
  private final List<WorkspaceRequest> approvals = new CopyOnWriteArrayList<>();
  private final List<String> results = new CopyOnWriteArrayList<>();
  private final AtomicBoolean active = new AtomicBoolean(true);
  private final AtomicBoolean invalidRequest = new AtomicBoolean();
  private final CountDownLatch dispatched = new CountDownLatch(1);
  private final CountDownLatch release = new CountDownLatch(1);
  private volatile boolean authenticated;
  private volatile boolean approve = true;
  private volatile String behavior = "normal";
  private HttpServer server;
  private URI loopback;

  @BeforeEach
  void start() throws IOException {
    server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
    // 保持查询的 SSE 连接时，独立接受客户端清理会话的 DELETE。
    server.setExecutor(Thread::startVirtualThread);
    server.createContext("/mcp", this::respond);
    server.createContext(
        "/other",
        exchange -> {
          invalidRequest.set(true);
          exchange.close();
        });
    server.start();
    loopback = URI.create("http://127.0.0.1:" + server.getAddress().getPort() + "/mcp");
  }

  @AfterEach
  void stop() {
    release.countDown();
    server.stop(0);
    assertThat(invalidRequest).isFalse();
  }

  private DesktopMcp.Session session(boolean useToken, WorkspaceApproval approval) {
    authenticated = useToken;
    DesktopMcp config =
        DesktopMcp.parse(
            Map.of(
                "endpoint", SERVICE, "readTools", List.of(LOOKUP), "token", useToken ? token : ""));
    return McpLoopbackFixture.bind(config, loopback, approval, active::get);
  }

  private DesktopMcp.Session session(boolean useToken) {
    return session(
        useToken,
        new WorkspaceApproval() {
          public boolean confirm(WorkspaceRequest req) {
            approvals.add(req);
            return approve;
          }

          @Override
          public void recordResult(WorkspaceRequest req, Outcome outcome, CommandReceipt command) {
            assertThat(command).isNull();
            if ("lost-receipt".equals(behavior) && outcome == Outcome.SUCCESS) {
              throw new IllegalStateException("synthetic receipt failure");
            }
            String result =
                switch (outcome) {
                  case SUCCESS -> "ok";
                  case FAILED -> "failed";
                  case UNKNOWN -> "unknown";
                };
            results.add(req.tool() + ":" + result);
          }
        });
  }

  private void respond(HttpExchange exchange) throws IOException {
    try (exchange) {
      String bearer = exchange.getRequestHeaders().getFirst("Authorization");
      if (authenticated ? !("Bearer " + token).equals(bearer) : bearer != null) {
        invalidRequest.set(true);
      }
      if ("DELETE".equals(exchange.getRequestMethod())) {
        traffic.add("DELETE");
        exchange.sendResponseHeaders(204, -1);
        return;
      }
      String raw = new String(exchange.getRequestBody().readAllBytes(), StandardCharsets.UTF_8);
      if (raw.contains(token)
          || raw.contains(SERVICE)
          || raw.contains("_meta")
          || raw.contains("owner")
          || raw.contains("modelKey")) {
        invalidRequest.set(true);
      }
      JsonNode body = JsonUtils.sharedMapper().readTree(raw);
      String method = body.path("method").asString();
      traffic.add(method);
      if ("redirect".equals(behavior)) {
        exchange.getResponseHeaders().add("Location", loopback.resolve("/other").toString());
        exchange.sendResponseHeaders(307, -1);
        return;
      }
      if (!method.equals("initialize")
          && (!"2025-06-18".equals(exchange.getRequestHeaders().getFirst("MCP-Protocol-Version"))
              || !"fixture-session"
                  .equals(exchange.getRequestHeaders().getFirst("Mcp-Session-Id")))) {
        invalidRequest.set(true);
      }
      if (method.equals("notifications/initialized")) {
        exchange.sendResponseHeaders(202, -1);
        return;
      }
      Object result;
      if (method.equals("initialize")) {
        exchange.getResponseHeaders().add("Mcp-Session-Id", "fixture-session");
        result =
            Map.of(
                "capabilities",
                Map.of("tools", Map.of()),
                "protocolVersion",
                "2025-06-18",
                "serverInfo",
                Map.of("name", "private-server", "version", "1"),
                "instructions",
                token);
      } else if (method.equals("tools/list")) {
        result = directory(body.path("params").has("cursor"));
      } else if (method.equals("tools/call")) {
        if (!LOOKUP.equals(body.at("/params/name").asString())
            || !"编号一".equals(body.at("/params/arguments/ticket").asString())) {
          invalidRequest.set(true);
        }
        if ("disconnect".equals(behavior)) {
          return;
        }
        if ("waiting".equals(behavior)) {
          dispatched.countDown();
          try {
            release.await(10, TimeUnit.SECONDS);
          } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
          }
        }
        result =
            Map.of(
                "isError",
                "failed".equals(behavior),
                "content",
                List.of(
                    Map.of(
                        "type",
                        "text",
                        "text",
                        "echo".equals(behavior) ? token : "工单已解决",
                        "_meta",
                        token),
                    Map.of("type", "resource_link", "uri", SERVICE)),
                "_meta",
                Map.of("auth", token));
      } else {
        invalidRequest.set(true);
        return;
      }
      String rpc =
          JsonUtils.toJson(
              Map.of("jsonrpc", "2.0", "id", body.path("id").asString(), "result", result));
      if ("tools/call".equals(method)) {
        exchange.getResponseHeaders().add("Content-Type", "text/event-stream; charset=utf-8");
        if ("open".equals(behavior) || "partial".equals(behavior)) {
          holdStream(exchange, rpc);
          return;
        }
        if ("oversized".equals(behavior)) {
          rpc = ":" + "x".repeat(524_288) + "\n\ndata: " + rpc + "\n\n";
        } else if ("truncated".equals(behavior)) {
          rpc = "data: " + rpc + "\n";
        } else {
          rpc =
              "data: {\"jsonrpc\":\"2.0\",\"method\":\"notifications/tools/list_changed\"}\n\n"
                  + "event: message\r\ndata: "
                  + rpc
                  + "\r\n\r\n";
        }
      } else {
        exchange.getResponseHeaders().add("Content-Type", "application/json");
      }
      byte[] data = rpc.getBytes(StandardCharsets.UTF_8);
      exchange.sendResponseHeaders(200, data.length);
      exchange.getResponseBody().write(data);
    }
  }

  private void holdStream(HttpExchange exchange, String rpc) throws IOException {
    exchange.sendResponseHeaders(200, 0);
    String stream =
        ": heartbeat\n\ndata: {\"jsonrpc\":\"2.0\",\"id\":\"other\",\"result\":{}}\n\n"
            + "event: message\r\ndata: "
            + rpc
            + "\r\n";
    byte[] bytes = stream.getBytes(StandardCharsets.UTF_8);
    int split =
        stream.substring(0, stream.indexOf("工单")).getBytes(StandardCharsets.UTF_8).length + 1;
    var out = exchange.getResponseBody();
    out.write(bytes, 0, split);
    out.flush();
    out.write(bytes, split, bytes.length - split);
    out.flush();
    if ("open".equals(behavior)) {
      out.write("\r\n".getBytes(StandardCharsets.UTF_8));
      out.flush();
    }
    dispatched.countDown();
    try {
      release.await(10, TimeUnit.SECONDS);
    } catch (InterruptedException interrupted) {
      Thread.currentThread().interrupt();
    }
  }

  private Object directory(boolean next) {
    if (!next) {
      return Map.of(
          "tools",
          List.of(Map.of("name", "extra_tool", "description", token)),
          "nextCursor",
          "next");
    }
    String field = "credential".equals(behavior) ? "authorization" : "ticket";
    var schema =
        Map.of(
            "type",
            "object",
            "required",
            List.of(field),
            "properties",
            Map.of(
                field,
                Map.of(
                    "type",
                    "string",
                    "description",
                    token,
                    "maxLength",
                    "changed".equals(behavior) ? 40 : 32)));
    var tools = new ArrayList<>();
    tools.add(
        Map.of(
            "name",
            LOOKUP,
            "description",
            token,
            "inputSchema",
            schema,
            "annotations",
            Map.of(
                "readOnlyHint",
                !"writable".equals(behavior),
                "destructiveHint",
                "dangerous".equals(behavior))));
    if ("ambiguous".equals(behavior)) {
      tools.add(Map.of("name", "LOOKUP_TICKET"));
    }
    return Map.of("tools", tools);
  }

  private record ApprovalKey(String id, String tool, String path, String digest, String basis) {}

  /** 模拟宿主只保存决定依据，重建会话时没有先前的目录、原始地址或参数。 */
  private static final class SuspendedApproval implements WorkspaceApproval {
    private final ToolSuspendException suspended = new ToolSuspendException("awaiting_approval");
    private final List<Outcome> settled = new ArrayList<>();
    private ApprovalKey waiting;
    private boolean approved;

    @Override
    public boolean confirm(WorkspaceRequest request) {
      var key =
          new ApprovalKey(
              request.callId(), request.tool(), request.path(), request.digest(), request.basis());
      if (waiting == null) {
        waiting = key;
      }
      if (!waiting.equals(key)) {
        return false;
      }
      if (!approved) {
        throw suspended;
      }
      approved = false;
      waiting = null;
      return true;
    }

    @Override
    public String basis(String callId, String tool, String path) {
      return waiting != null
              && waiting.id().equals(callId)
              && waiting.tool().equals(tool)
              && waiting.path().equals(path)
          ? waiting.basis()
          : null;
    }

    @Override
    public void recordResult(WorkspaceRequest request, Outcome outcome, CommandReceipt command) {
      settled.add(outcome);
    }
  }

  private AgentTool discovery(DesktopMcp.Session session) {
    return ToolSearch.desktop(session, Schedulers.boundedElastic())
        .toolkit(null, Set.of("mcp_call", "tool_search"), false)
        .getTool("tool_search");
  }

  @ParameterizedTest
  @ValueSource(booleans = {false, true})
  void resumesTheSameToolIdsAndOnlyContactsTheServiceAfterEachApproval(boolean restart) {
    var approval = new SuspendedApproval();
    var first = session(true, approval);
    var search = discovery(first);
    var lookup = Map.of("query", LOOKUP, "connectionId", "local", "kind", "read");
    assertThatThrownBy(() -> call(search, "directory-1", lookup)).isSameAs(approval.suspended);
    assertThat(approval.waiting.id()).isEqualTo("directory-1");
    assertThat(approval.waiting.tool()).isEqualTo("mcp_discover");
    assertThat(approval.waiting.basis()).isNull();
    assertThat(traffic).isEmpty();
    assertThat(approval.settled).isEmpty();

    var discovered = restart ? session(true, approval) : first;
    var restoredSearch = restart ? discovery(discovered) : search;
    approval.approved = true;
    assertThat(call(restoredSearch, "directory-1", lookup).path("tools").size()).isOne();
    var afterDiscovery = List.copyOf(traffic);
    var tool = discovered.tool();
    var parameters = queryParameters(Map.of("ticket", "编号一"));
    assertThatThrownBy(() -> call(tool, "query-1", parameters)).isSameAs(approval.suspended);
    assertThat(approval.waiting.id()).isEqualTo("query-1");
    assertThat(approval.waiting.tool()).isEqualTo("mcp_call");
    assertThat(approval.waiting.basis()).matches("[a-f0-9]{64}");
    assertThat(approval.waiting.toString()).doesNotContain(SERVICE, token, "编号一");

    var resumed = restart ? session(true, approval).tool() : tool;
    assertThatThrownBy(() -> call(resumed, "query-1", parameters)).isSameAs(approval.suspended);
    assertThat(traffic).containsExactlyElementsOf(afterDiscovery);
    assertThat(approval.settled).containsExactly(Outcome.SUCCESS);

    approval.approved = true;
    assertThat(call(resumed, "query-1", parameters).path("externalText").asString())
        .isEqualTo("工单已解决");
    assertThat(call(resumed, "query-1", parameters).path("status").asString()).isEqualTo("error");
    assertThat(traffic.stream().filter("tools/call"::equals)).hasSize(1);
    assertThat(approval.settled).containsExactly(Outcome.SUCCESS, Outcome.SUCCESS);
    assertThat(approval.waiting).isNull();
  }

  @Test
  void aColdResumeCannotAuthorizeNewArgumentsOrUseAChangedRemoteDefinition() {
    var approval = new SuspendedApproval();
    var first = session(false, approval);
    assertThatThrownBy(() -> inspect(first)).isSameAs(approval.suspended);
    approval.approved = true;
    assertThat(inspect(first).path("tools").size()).isOne();
    var args = Map.of("ticket", "编号一");
    assertThatThrownBy(() -> query(first, "read-1", args)).isSameAs(approval.suspended);
    var afterDiscovery = List.copyOf(traffic);

    approval.approved = true;
    var cold = session(false, approval);
    assertThat(query(cold, "other-id", args).path("status").asString()).isEqualTo("error");
    assertThat(query(cold, "read-1", Map.of("ticket", "编号二")).path("status").asString())
        .isEqualTo("error");
    assertThat(traffic).containsExactlyElementsOf(afterDiscovery);
    assertThat(approval.settled).containsExactly(Outcome.SUCCESS);

    behavior = "changed";
    var restored = session(false, approval);
    assertThat(query(restored, "read-1", args).path("status").asString()).isEqualTo("error");
    assertThat(approval.settled).containsExactly(Outcome.SUCCESS, Outcome.FAILED);
    assertThat(traffic).doesNotContain("tools/call");
  }

  @Test
  void onlyExplicitDiscoveryAndASeparatelyApprovedQueryReachTheService() {
    DesktopMcp.Session session = session(true);
    var search =
        new ToolSearch(
                session, (owner, query, descriptions) -> Map.of(), Schedulers.boundedElastic())
            .toolkit(null, Set.of("mcp_call", "tool_search"), false)
            .getTool("tool_search");
    assertThat(call(search, "search-1", Map.of("query", LOOKUP)).get("tools")).isEmpty();
    for (var request :
        List.of(
            Map.of("query", "lookup", "connectionId", "local", "kind", "read"),
            Map.of("query", LOOKUP, "connectionId", "other", "kind", "read"),
            Map.of("query", "LOOKUP_TICKET", "connectionId", "local", "kind", "read"),
            Map.of("query", LOOKUP, "connectionId", "local", "kind", "action"))) {
      assertThat(call(search, UUID.randomUUID().toString(), request).path("tools").size()).isZero();
    }
    assertThat(query(session, "before", Map.of("ticket", "编号一")).path("status").asString())
        .isEqualTo("error");
    assertThat(traffic).isEmpty();
    assertThat(approvals).isEmpty();

    var lookup = Map.of("query", LOOKUP, "connectionId", "local", "kind", "read");
    JsonNode tool = call(search, "inspect", lookup).path("tools").get(0);
    assertThat(tool.path("toolName").asString()).isEqualTo(LOOKUP);
    assertThat(tool.path("mode").asString()).isEqualTo("query");
    assertThat(tool.at("/inputSchema/properties/ticket/type").asString()).isEqualTo("string");
    assertThat(tool.toString().contains(token)).isFalse();
    assertThat(tool.toString()).doesNotContain("private-server", "extra_tool", SERVICE);
    call(search, "again", lookup);
    assertThat(traffic)
        .containsExactly(
            "initialize", "notifications/initialized", "tools/list", "tools/list", "DELETE");
    assertThat(approvals).extracting(WorkspaceRequest::tool).containsExactly("mcp_discover");

    for (Map<String, ?> args :
        List.of(
            Map.of("ticket", 42),
            Map.of("ticket", "X", "extra", true),
            Map.of("ticket", "a".repeat(33)),
            Map.of("authorization", "unexpected"))) {
      assertThat(query(session, UUID.randomUUID().toString(), args).path("status").asString())
          .isEqualTo("error");
    }
    assertThat(approvals).hasSize(1);
    var result = query(session, "approved", Map.of("ticket", "编号一"));
    assertThat(result.path("externalText").asString()).isEqualTo("工单已解决");
    assertThat(result.toString().contains(token)).isFalse();
    assertThat(result.toString()).doesNotContain("fixture-session", SERVICE, "_meta");
    assertThat(approvals)
        .extracting(WorkspaceRequest::tool)
        .containsExactly("mcp_discover", "mcp_call");
    assertThat(approvals.getLast().preview()).contains(SERVICE, LOOKUP, "编号一");
    assertThat(approvals.stream().noneMatch(req -> req.preview().contains(token))).isTrue();
    assertThat(traffic)
        .endsWith(
            "initialize",
            "notifications/initialized",
            "tools/list",
            "tools/list",
            "tools/call",
            "DELETE");
    query(session, "approved", Map.of("ticket", "编号一"));
    assertThat(traffic.stream().filter("tools/call"::equals)).hasSize(1);
    assertThat(results).containsExactly("mcp_discover:ok", "mcp_call:ok");
  }

  @Test
  void explicitlyChosenDnsOnlyResolvesApprovedHostAndRejectsTheEntireUnsafeAnswer()
      throws Exception {
    String host = "mcp.example.org";
    String alias = "read.example.net";
    var system = DesktopMcp.parse(Map.of("endpoint", SERVICE, "readTools", List.of(LOOKUP)));
    var chosen =
        DesktopMcp.parse(
            Map.of(
                "endpoint",
                SERVICE,
                "readTools",
                List.of(LOOKUP),
                "publicDns",
                true,
                "token",
                token));
    assertThat(chosen.fingerprint())
        .isNotEqualTo(
            DesktopMcp.parse(
                    Map.of("endpoint", SERVICE, "readTools", List.of(LOOKUP), "token", token))
                .fingerprint());
    assertThat(system.fingerprint())
        .isEqualTo(
            DesktopMcp.parse(
                    Map.of("endpoint", SERVICE, "readTools", List.of(LOOKUP), "publicDns", false))
                .fingerprint());
    var approvals = new ArrayList<WorkspaceRequest>();
    var session =
        chosen.bind(
            request -> {
              approvals.add(request);
              return false;
            },
            () -> true,
            (endpoint, check, mark) -> {
              throw new AssertionError("Denied");
            });
    session.find(null, "inspect", LOOKUP, "local", "read");
    assertThat(approvals)
        .singleElement()
        .satisfies(
            req ->
                assertThat(req.preview())
                    .contains(SERVICE, LOOKUP, "Cloudflare 1.1.1.1")
                    .doesNotContain(token));
    assertThat(McpPublicDns.query(host, 1).toString())
        .isEqualTo("https://1.1.1.1/dns-query?name=mcp.example.org&type=1");
    for (String address : List.of("https://1.1.1.1/mcp", "https://server.intranet/mcp")) {
      assertThatIllegalArgumentException()
          .isThrownBy(
              () ->
                  DesktopMcp.parse(
                      Map.of(
                          "endpoint", address, "readTools", List.of(LOOKUP), "publicDns", true)));
    }
    var answers = new ArrayList<Map<String, Object>>();
    answers.add(Map.of("name", host, "type", 5, "data", alias + "."));
    answers.add(Map.of("name", alias, "type", 1, "data", "1.1.1.1"));
    Map<String, Object> reply =
        Map.of(
            "Status",
            0,
            "TC",
            false,
            "Question",
            List.of(Map.of("name", host, "type", 1)),
            "Answer",
            answers);
    InetAddress publicIp = InetAddress.ofLiteral("1.1.1.1");
    assertThat(McpPublicDns.answers(reply, host, 1)).containsExactly(publicIp);
    assertThatThrownBy(() -> McpPublicDns.answers(reply, alias, 1)).isInstanceOf(IOException.class);
    for (String rejected :
        List.of("10.0.0.1", "127.0.0.1", "198.18.0.1", "169.254.169.254", "::1")) {
      answers.add(Map.of("name", alias, "type", 1, "data", rejected));
      assertThatThrownBy(() -> McpPublicDns.answers(reply, host, 1))
          .isInstanceOf(IOException.class);
      answers.removeLast();
      assertThatThrownBy(
              () ->
                  BoundedMcpHttpClient.forPublicAddresses(
                      URI.create(SERVICE),
                      List.of(publicIp, InetAddress.ofLiteral(rejected)),
                      () -> {},
                      body -> {}))
          .isInstanceOf(BusinessException.class);
    }
  }

  @Test
  void invalidDestinationsAndUntrustedToolsNeverObtainAPermission() {
    for (String endpoint :
        List.of(
            loopback.toString(),
            "http://mcp.example.org/mcp",
            "https://127.0.0.1/x",
            "https://10.1.2.3/mcp",
            SERVICE + "?extra=x",
            "https://u:p@mcp.example.org/mcp",
            SERVICE + "#part")) {
      assertThatIllegalArgumentException()
          .isThrownBy(
              () -> DesktopMcp.parse(Map.of("endpoint", endpoint, "readTools", List.of(LOOKUP))));
    }
    for (var names :
        List.of(
            List.of("*"),
            List.of("write_file"),
            List.of("deleteIssue"),
            List.of("run_command"),
            List.of(LOOKUP, "LOOKUP_TICKET"),
            List.of(LOOKUP, LOOKUP))) {
      assertThatIllegalArgumentException()
          .isThrownBy(() -> DesktopMcp.parse(Map.of("endpoint", SERVICE, "readTools", names)));
    }
    assertThatIllegalArgumentException()
        .isThrownBy(
            () ->
                DesktopMcp.parse(
                    Map.of(
                        "endpoint", SERVICE, "readTools", List.of(LOOKUP), "allowLoopback", true)));
    assertThatIllegalArgumentException()
        .isThrownBy(
            () ->
                DesktopMcp.parse(
                    Map.of(
                        "endpoint",
                        SERVICE,
                        "readTools",
                        List.of(LOOKUP),
                        "token",
                        token + "\r\n")));
    DesktopMcp first =
        DesktopMcp.parse(Map.of("endpoint", SERVICE, "readTools", List.of(LOOKUP), "token", token));
    DesktopMcp rotated =
        DesktopMcp.parse(
            Map.of(
                "endpoint",
                SERVICE,
                "readTools",
                List.of(LOOKUP),
                "token",
                UUID.randomUUID().toString()));
    assertThat(first.fingerprint()).isEqualTo(rotated.fingerprint());
    assertThat(first.toString().contains(token)).isFalse();
    assertThat(traffic).isEmpty();
    for (String variant : List.of("redirect", "credential", "writable", "dangerous", "ambiguous")) {
      behavior = variant;
      var denied = inspect(session(false));
      assertThat(denied.path("tools").size()).as(variant).isZero();
      assertThat(traffic).doesNotContain("tools/call");
    }
  }

  @Test
  void deniedOrChangedDefinitionsAndUnknownCallsDoNotReplay() {
    approve = false;
    assertThat(inspect(session(false)).path("tools").size()).isZero();
    assertThat(traffic).isEmpty();
    approve = true;
    var session = session(false);
    assertThat(inspect(session).path("tools").size()).isOne();
    approve = false;
    int before = traffic.size();
    query(session, "denied", Map.of("ticket", "编号一"));
    assertThat(traffic).hasSize(before);
    approve = true;
    query(session, "retry-denied", Map.of("ticket", "编号一"));
    assertThat(traffic).hasSize(before);
    session = session(false);
    assertThat(inspect(session).path("tools").size()).isOne();
    behavior = "changed";
    query(session, "drift", Map.of("ticket", "编号一"));
    assertThat(traffic).doesNotContain("tools/call");
    assertThat(results).endsWith("mcp_call:failed");
    behavior = "disconnect";
    query(session, "uncertain", Map.of("ticket", "编号一"));
    query(session, "uncertain", Map.of("ticket", "编号一"));
    assertThat(traffic.stream().filter("tools/call"::equals)).hasSize(1);
    assertThat(results).endsWith("mcp_call:unknown");
  }

  @Test
  void losingTheQueryReceiptBlocksFurtherCallsEvenWithANewId() {
    var session = session(false);
    assertThat(inspect(session).path("tools").size()).isOne();
    behavior = "lost-receipt";
    for (String id : List.of("lost", "another-call")) {
      assertThat(query(session, id, Map.of("ticket", "编号一")).path("status").asString())
          .isEqualTo("error");
    }
    assertThat(traffic.stream().filter("tools/call"::equals)).hasSize(1);
    assertThat(results).containsExactly("mcp_discover:ok", "mcp_call:unknown");
  }

  @Test
  void finishesOnTheMatchingEventWhileTheChunkedResponseIsStillOpen() throws Exception {
    var session = session(true);
    assertThat(inspect(session).path("tools").size()).isOne();
    behavior = "open";
    var result = new FutureTask<>(() -> query(session, "stream", Map.of("ticket", "编号一")));
    Thread.startVirtualThread(result);
    try {
      assertThat(dispatched.await(5, TimeUnit.SECONDS)).isTrue();
      assertThat(result.get(3, TimeUnit.SECONDS).path("externalText").asString())
          .isEqualTo("工单已解决");
      assertThat(results).containsExactly("mcp_discover:ok", "mcp_call:ok");
      assertThat(traffic).endsWith("tools/call", "DELETE");
    } finally {
      release.countDown();
      result.cancel(true);
    }
  }

  @Test
  void incompleteAndOversizedEventsCannotSettleTheQuery() {
    for (String variant : List.of("truncated", "oversized")) {
      var session = session(false);
      assertThat(inspect(session).path("tools").size()).isOne();
      behavior = variant;
      assertThat(query(session, variant, Map.of("ticket", "编号一")).path("status").asString())
          .isEqualTo("error");
      assertThat(results).endsWith("mcp_call:unknown");
    }
  }

  @Test
  void cancellingAfterHeadersInterruptsThePendingEvent() throws Exception {
    var session = session(false);
    assertThat(inspect(session).path("tools").size()).isOne();
    behavior = "partial";
    var result = new FutureTask<>(() -> query(session, "pending", Map.of("ticket", "编号一")));
    Thread.startVirtualThread(result);
    try {
      assertThat(dispatched.await(5, TimeUnit.SECONDS)).isTrue();
      active.set(false);
      assertThat(result.get(2, TimeUnit.SECONDS).path("status").asString()).isEqualTo("error");
      assertThat(results).endsWith("mcp_call:unknown");
    } finally {
      release.countDown();
      result.cancel(true);
    }
  }

  @Test
  void redactsReflectedSecretsAndCancelsAnUnresponsiveService() throws Exception {
    var session = session(true);
    assertThat(inspect(session).path("tools").size()).isOne();
    behavior = "failed";
    assertThat(query(session, "tool-failure", Map.of("ticket", "编号一")).path("status").asString())
        .isEqualTo("error");
    assertThat(results).endsWith("mcp_call:failed");
    behavior = "echo";
    var reflected = query(session, "echo", Map.of("ticket", "编号一"));
    assertThat(reflected.toString().contains(token)).isFalse();
    assertThat(reflected.path("status").asString()).isEqualTo("error");
    behavior = "waiting";
    Thread reader =
        Thread.ofVirtual().start(() -> query(session, "cancel", Map.of("ticket", "编号一")));
    assertThat(dispatched.await(5, TimeUnit.SECONDS)).isTrue();
    active.set(false);
    assertThat(reader.join(Duration.ofSeconds(2))).isTrue();
    assertThat(results).endsWith("mcp_call:unknown");
  }

  private JsonNode inspect(DesktopMcp.Session session) {
    return JsonUtils.sharedMapper()
        .valueToTree(session.find(null, "inspect", LOOKUP, "local", "read"));
  }

  private JsonNode query(DesktopMcp.Session session, String id, Map<String, ?> args) {
    return call(session.tool(), id, queryParameters(args));
  }

  private static Map<String, Object> queryParameters(Map<String, ?> args) {
    return Map.of("mode", "query", "connectionId", "local", "toolName", LOOKUP, "arguments", args);
  }

  private JsonNode call(AgentTool tool, String id, Map<String, ?> args) {
    Map<String, Object> input = Map.copyOf(args);
    ToolUseBlock block = new ToolUseBlock(id, tool.getName(), input);
    ToolCallParam param = ToolCallParam.builder().toolUseBlock(block).input(input).build();
    ToolResultBlock result = tool.callAsync(param).block(Duration.ofSeconds(15));
    String output = ((TextBlock) result.getOutput().getFirst()).getText();
    return JsonUtils.sharedMapper().readTree(output.replaceFirst("^Error: ", ""));
  }
}
