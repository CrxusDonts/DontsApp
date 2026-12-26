package com.donts.backend.desktop.mcp;

import com.donts.backend.agent.application.execution.TraceText;
import com.donts.backend.agent.domain.mcp.model.McpToolResult;
import com.donts.backend.agent.infrastructure.engine.context.BoundedToolOutput;
import com.donts.backend.agent.infrastructure.mcp.McpCallGuard;
import com.donts.backend.agent.infrastructure.mcp.transport.BoundedMcpHttpClient;
import com.donts.backend.common.json.JsonUtils;
import com.google.common.base.Utf8;
import io.modelcontextprotocol.spec.McpSchema;
import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.Future;
import java.util.concurrent.FutureTask;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import java.util.function.BooleanSupplier;
import java.util.function.Consumer;
import org.apache.commons.io.IOUtils;

/**
 * 一次审批只使用一个 Streamable HTTP 会话，固定路径，无回调、动态工具注册、元数据透传或隐式重连。
 * 使用共享的 DNS 绑定、取消和字节上限。协议投影只读 JSON 值，不依赖 Native 动态生成 DTO。
 */
final class McpReadClient implements AutoCloseable {
  /** 请求方法字段。 */
  private static final String METHOD = "method";

  /** MCP 名称字段。 */
  private static final String NAME = "name";

  /** 工具明确错误标志。 */
  private static final String IS_ERROR = "isError";

  /** 请求及响应标识。 */
  private static final String ID = "id";

  /** 支持 Streamable HTTP 的协议版本。 */
  private static final Set<String> VERSIONS = Set.of("2025-03-26", "2025-06-18", "2025-11-25");

  /** 只允许服务器给本会话分配标识，不允许替换连接。 */
  private static final String SESSION = "Mcp-Session-Id";

  /** 单次目录分页累计上限，与云端一致。 */
  private static final int DIRECTORY_BYTES = 1_048_576;

  /** 受信任的本机配置，绝不序列化。 */
  private final DesktopMcp config;

  /** 经用户确认的固定 URL。 */
  private final URI endpoint;

  /** 本轮代次，取消和到期后禁止进一步派发。 */
  private final BooleanSupplier active;

  /** 仅由宿主装配，模型不能替换。 */
  private final Factory connections;

  /** 包括握手、重验目录和调用在内的总时限。 */
  private final long started = System.nanoTime();

  /** 当前请求及其资源，作用域不越过本次审批。 */
  private Channel channel;

  /** 握手时确定的协议版本。 */
  private String version;

  /** 仅发送到原来的地址，永不返回给模型。 */
  private String session;

  /** 已经复查最新定义的单次查询。 */
  private volatile McpCallGuard guard;

  /** 仅在网络派发边界标记，不以模型是否请求工具作为调用依据。 */
  private volatile boolean dispatched;

  /** 只有明确匹配本次工具调用的响应才能结算。 */
  private boolean resolved;

  /** @param <T> 确认后允许交给本机模型的结果 */
  @FunctionalInterface
  interface Operation<T> {
    T execute(McpReadClient client) throws Exception;
  }

  @FunctionalInterface
  interface Factory {
    Channel open(URI endpoint, Runnable active, Consumer<byte[]> dispatch) throws Exception;
  }

  /**
   * @param endpoint 固定 HTTP 目标
   * @param client 受地址策略和传输预算约束的客户端
   */
  record Channel(URI endpoint, HttpClient client) {}

  static Channel connect(URI endpoint, Runnable active, Consumer<byte[]> dispatch) {
    HttpClient client = BoundedMcpHttpClient.builder(endpoint, false, active, dispatch).build();
    return new Channel(endpoint, client);
  }

  McpReadClient(DesktopMcp config, URI endpoint, BooleanSupplier active, Factory connections) {
    this.config = config;
    this.endpoint = endpoint;
    this.active = active;
    this.connections = connections;
  }

  boolean unknown() {
    return dispatched && !resolved;
  }

  private void check() {
    if (!active.getAsBoolean()
        || Thread.currentThread().isInterrupted()
        || System.nanoTime() - started > Duration.ofSeconds(30).toNanos()) {
      throw new IllegalStateException();
    }
  }

  private void dispatch(byte[] body) {
    check();
    if (body == null) {
      return;
    }
    if (guard != null) {
      guard.accept(body);
      return;
    }
    Map<?, ?> request = JsonUtils.fromJson(new String(body, StandardCharsets.UTF_8), Map.class);
    if (!Set.of(
            McpSchema.METHOD_INITIALIZE,
            McpSchema.METHOD_NOTIFICATION_INITIALIZED,
            McpSchema.METHOD_TOOLS_LIST)
        .contains(request.get(METHOD))) {
      throw new IllegalStateException();
    }
  }

  private void initialize() throws Exception {
    check();
    channel = connections.open(endpoint, this::check, this::dispatch);
    Map<String, Object> info = Map.of(NAME, "dontsapp-agent", "version", "1");
    Map<?, ?> server =
        request(
            McpSchema.METHOD_INITIALIZE,
            Map.of("protocolVersion", "2025-06-18", "clientInfo", info, "capabilities", Map.of()));
    if (!(server.get("protocolVersion") instanceof String agreed)
        || !VERSIONS.contains(agreed)
        || !(server.get("capabilities") instanceof Map<?, ?> capabilities)
        || !(capabilities.get("tools") instanceof Map<?, ?>)) {
      throw new IOException();
    }
    version = agreed;
    request(McpSchema.METHOD_NOTIFICATION_INITIALIZED, Map.of());
  }

  McpReadSchema inspect(String name) throws Exception {
    initialize();
    Set<String> names = new HashSet<>();
    Set<String> cursors = new HashSet<>();
    McpReadSchema selected = null;
    Map<String, Object> params = Map.of();
    int total = 0;
    for (int page = 0; page < 20; page++) {
      Map<?, ?> directory = request(McpSchema.METHOD_TOOLS_LIST, params);
      total += Utf8.encodedLength(JsonUtils.toJson(directory));
      if (total > DIRECTORY_BYTES || !(directory.get("tools") instanceof List<?> tools)) {
        throw new IOException();
      }
      for (Object raw : tools) {
        if (!(raw instanceof Map<?, ?> tool)
            || !(tool.get(NAME) instanceof String key)
            || key.isBlank()
            || names.size() >= 256
            || !names.add(key.toLowerCase(Locale.ROOT))) {
          throw new IOException();
        }
        if (name.equals(key)) {
          selected = McpReadSchema.freeze(name, tool, config);
        }
      }
      Object next = directory.get("nextCursor");
      if (next == null || "".equals(next)) {
        if (selected == null) {
          throw new IOException();
        }
        return selected;
      }
      if (!(next instanceof String cursor) || cursor.length() > 2048 || !cursors.add(cursor)) {
        throw new IOException();
      }
      params = Map.of("cursor", cursor);
    }
    throw new IOException();
  }

  String call(McpReadSchema frozen, String canonical) throws Exception {
    String name = frozen.view().name();
    if (!frozen.digest().equals(inspect(name).digest())) {
      throw new IOException();
    }
    Map<?, ?> arguments = JsonUtils.fromJson(canonical, Map.class);
    String hash = McpCallGuard.inputHash(DesktopMcp.LOCAL, name, arguments);
    guard = new McpCallGuard(DesktopMcp.LOCAL, name, hash, () -> dispatched = true);
    Map<?, ?> result =
        request(McpSchema.METHOD_TOOLS_CALL, Map.of(NAME, name, "arguments", arguments));
    if (!dispatched
        || !(result.get("content") instanceof List<?> content)
        || (result.containsKey(IS_ERROR) && !(result.get(IS_ERROR) instanceof Boolean))) {
      throw new IOException();
    }
    resolved = true;
    if (Boolean.TRUE.equals(result.get(IS_ERROR))) {
      throw new IOException();
    }
    return project(content, result.get("structuredContent"));
  }

  private String project(List<?> content, Object structured) throws IOException {
    List<String> texts = new ArrayList<>();
    for (Object entry : content) {
      if (entry instanceof Map<?, ?> block
          && "text".equals(block.get("type"))
          && block.get("text") instanceof String text
          && !text.isBlank()) {
        texts.add(TraceText.output(text));
      }
    }
    // 不回传原始 RPC、资源链接、图片、服务指令、会话标识、响应头或 _meta。
    if (texts.isEmpty() && structured instanceof Map<?, ?> object) {
      Map<Object, Object> safe = new LinkedHashMap<>(object);
      safe.remove("_meta");
      texts.add(TraceText.json(safe));
    }
    if (texts.isEmpty()) {
      throw new IOException();
    }
    McpToolResult result = new McpToolResult(texts, List.of(), null);
    String source = String.join("\n", result.text());
    if (config.sensitive(source) || (session != null && source.contains(session))) {
      throw new IOException();
    }
    BoundedToolOutput.TextSlice page = BoundedToolOutput.readText(source, 0, 12_288);
    String body =
        JsonUtils.toJson(
            Map.of("status", "ok", "externalText", page.text(), "truncated", page.truncated()));
    if (Utf8.encodedLength(body) > BoundedToolOutput.MAX_READ_BYTES) {
      throw new IOException();
    }
    return body;
  }

  private Map<?, ?> request(String method, Map<String, Object> params) throws Exception {
    check();
    String id = UUID.randomUUID().toString();
    boolean notification = McpSchema.METHOD_NOTIFICATION_INITIALIZED.equals(method);
    Map<String, Object> body = new LinkedHashMap<>();
    body.put("jsonrpc", McpSchema.JSONRPC_VERSION);
    if (!notification) {
      body.put(ID, id);
    }
    body.put(METHOD, method);
    body.put("params", params);
    HttpRequest req =
        headers()
            .header("Content-Type", "application/json")
            .POST(HttpRequest.BodyPublishers.ofString(JsonUtils.toJson(body)))
            .build();
    if (notification) {
      if (send(channel.client(), req, this::check).statusCode() != 202) {
        throw new IOException();
      }
      return Map.of();
    }
    check();
    HttpResponse<InputStream> reply =
        await(
            channel.client().sendAsync(req, HttpResponse.BodyHandlers.ofInputStream()),
            this::check);
    try (InputStream input = reply.body()) {
      if (reply.statusCode() != 200) {
        throw new IOException();
      }
      if (McpSchema.METHOD_INITIALIZE.equals(method)) {
        session = reply.headers().firstValue(SESSION).orElse(null);
        if (session != null && !session.matches("[!-~]{1,256}")) {
          session = null;
          throw new IOException();
        }
      }
      String type =
          reply
              .headers()
              .firstValue("Content-Type")
              .orElse("")
              .split(";", 2)[0]
              .strip()
              .toLowerCase(Locale.ROOT);
      // 收到响应头后仍须响应取消。读取结束即关闭订阅，SSE 无需等服务端断开连接。
      FutureTask<Map<?, ?>> read = new FutureTask<>(() -> message(input, type, id));
      Thread.startVirtualThread(read);
      Map<?, ?> message = await(read, this::check);
      if (!McpSchema.JSONRPC_VERSION.equals(message.get("jsonrpc"))
          || !id.equals(message.get(ID))
          || message.containsKey(METHOD)
          || message.containsKey("error")
          || !(message.get("result") instanceof Map<?, ?> result)) {
        throw new IOException();
      }
      return result;
    }
  }

  private HttpRequest.Builder headers() {
    HttpRequest.Builder request =
        HttpRequest.newBuilder(channel.endpoint())
            .header("Accept", "application/json, text/event-stream");
    config.authorize(request);
    if (version != null) {
      request.header("MCP-Protocol-Version", version);
    }
    if (session != null) {
      request.header(SESSION, session);
    }
    return request;
  }

  /** 上游按原始字节限额。只消费与当前请求匹配的完整事件，不响应服务端请求或重连。 */
  private static Map<?, ?> message(InputStream input, String type, String id) throws IOException {
    BufferedReader reader =
        new BufferedReader(new InputStreamReader(input, StandardCharsets.UTF_8.newDecoder()));
    if ("application/json".equals(type)) {
      return JsonUtils.fromJson(IOUtils.toString(reader), Map.class);
    }
    if (!"text/event-stream".equals(type)) {
      throw new IOException();
    }
    StringBuilder data = new StringBuilder();
    String line;
    while ((line = reader.readLine()) != null) {
      if (line.startsWith("data:")) {
        data.append(line.substring(5).stripLeading()).append('\n');
      } else if (line.isEmpty() && !data.isEmpty()) {
        Map<?, ?> message = JsonUtils.fromJson(data.toString(), Map.class);
        if (id.equals(message.get(ID))) {
          return message;
        }
        data.setLength(0);
      }
    }
    throw new IOException();
  }

  static HttpResponse<byte[]> send(HttpClient client, HttpRequest request, Runnable check)
      throws Exception {
    check.run();
    return await(client.sendAsync(request, HttpResponse.BodyHandlers.ofByteArray()), check);
  }

  private static <T> T await(Future<T> response, Runnable check) throws Exception {
    try {
      while (true) {
        check.run();
        try {
          return response.get(125, TimeUnit.MILLISECONDS);
        } catch (TimeoutException waiting) {
          // 即使服务没有发送任何字节，也能在取消或到达本次总期限时关闭真实请求。
        }
      }
    } finally {
      response.cancel(true);
    }
  }

  @Override
  public void close() {
    if (channel == null) {
      return;
    }
    try {
      if (version != null
          && session != null
          && active.getAsBoolean()
          && !Thread.currentThread().isInterrupted()) {
        HttpRequest end = headers().DELETE().build();
        channel
            .client()
            .sendAsync(end, HttpResponse.BodyHandlers.discarding())
            .get(2, TimeUnit.SECONDS);
      }
    } catch (InterruptedException stopped) {
      Thread.currentThread().interrupt();
    } catch (Exception ignore) {
      // 尽力清理远端会话，不掩盖原始结果。下次审批总会从头握手。
    } finally {
      channel.client().close();
    }
  }
}
