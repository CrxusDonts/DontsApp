package com.donts.backend.agent.local.mcp;

import com.donts.backend.agent.infrastructure.mcp.transport.BoundedMcpHttpClient;
import com.donts.backend.common.json.JsonUtils;
import com.donts.backend.common.net.OutboundTargetPolicy;
import com.google.common.net.InetAddresses;
import com.google.common.net.InternetDomainName;
import java.io.IOException;
import java.net.InetAddress;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.function.Consumer;

/** 本机用户按连接选择的外部解析。只在批准后访问固定地址，不更换系统 DNS，不接收凭据。 */
final class McpPublicDns {
  /** 独立解析连接始终按字面公网地址校验 HTTPS。 */
  private static final URI RESOLVER = URI.create("https://1.1.1.1/dns-query");

  /** 所申请的 DNS 响应类型。 */
  private static final String MEDIA = "application/dns-json";

  /** DNS 记录所属名称。 */
  private static final String NAME = "name";

  /** DNS 记录类型。 */
  private static final String TYPE = "type";

  /** DNS 解析必须同时收到两种地址族的明确答复，无记录允许空集。 */
  private static final int IPV4 = 1;

  /** AAAA 类型编号。 */
  private static final int IPV6 = 28;

  private McpPublicDns() {}

  static String host(URI endpoint) {
    return publicName(OutboundTargetPolicy.normalizedHost(endpoint));
  }

  private static String publicName(String name) {
    OutboundTargetPolicy.validatePublicHostWithoutDns(name);
    InternetDomainName domain = InternetDomainName.from(name);
    if (!domain.isUnderRegistrySuffix()) {
      throw new IllegalArgumentException();
    }
    return domain.toString().toLowerCase(Locale.ROOT);
  }

  static McpReadClient.Channel connect(URI endpoint, Runnable active, Consumer<byte[]> dispatch)
      throws Exception {
    String name = host(endpoint);
    List<InetAddress> addresses = new ArrayList<>();
    try (HttpClient resolver = BoundedMcpHttpClient.builder(RESOLVER, false, active).build()) {
      for (int type : List.of(IPV4, IPV6)) {
        HttpRequest request =
            HttpRequest.newBuilder(query(name, type))
                .header("Accept", MEDIA)
                .timeout(Duration.ofSeconds(6))
                .GET()
                .build();
        HttpResponse<byte[]> reply = McpReadClient.send(resolver, request, active);
        if (reply.statusCode() != 200
            || reply.body().length > 65536
            || !MEDIA.equalsIgnoreCase(
                reply.headers().firstValue("Content-Type").orElse("").split(";", 2)[0].strip())) {
          throw new IOException();
        }
        Map<?, ?> data =
            JsonUtils.fromJson(new String(reply.body(), StandardCharsets.UTF_8), Map.class);
        addresses.addAll(answers(data, name, type));
      }
    }
    active.run();
    return new McpReadClient.Channel(
        endpoint, BoundedMcpHttpClient.forPublicAddresses(endpoint, addresses, active, dispatch));
  }

  static URI query(String name, int type) {
    return URI.create(RESOLVER + "?name=" + publicName(name) + "&type=" + type);
  }

  /** 仅接受本次问句的 A / AAAA 和相连的别名。拒绝不相关、截断或混有保留地址的应答。 */
  static List<InetAddress> answers(Map<?, ?> data, String name, int type) throws IOException {
    List<?> items = checkedRecords(data, name, type);
    List<InetAddress> result = new ArrayList<>();
    Set<String> aliases = new HashSet<>();
    String target = name;
    for (Object item : items) {
      if (!(item instanceof Map<?, ?> record) || !(record.get("data") instanceof String value)) {
        throw new IOException();
      }
      if (matches(record, target, 5) && result.isEmpty() && aliases.add(target)) {
        target = publicName(value);
        if (aliases.contains(target)) {
          throw new IOException();
        }
      } else {
        if (!matches(record, target, type)) {
          throw new IOException();
        }
        InetAddress address = InetAddresses.forString(value);
        if (address.getAddress().length != (type == IPV4 ? 4 : 16)
            || !OutboundTargetPolicy.isPublicAddress(address)) {
          throw new IOException();
        }
        result.add(address);
      }
    }
    return result;
  }

  private static List<?> checkedRecords(Map<?, ?> data, String name, int type) throws IOException {
    if (!Integer.valueOf(0).equals(data.get("Status"))
        || !Boolean.FALSE.equals(data.get("TC"))
        || !(data.get("Question") instanceof List<?> questions)
        || questions.size() != 1
        || !(questions.getFirst() instanceof Map<?, ?> question)
        || !matches(question, name, type)) {
      throw new IOException();
    }
    Object rows = data.containsKey("Answer") ? data.get("Answer") : List.of();
    if (!(rows instanceof List<?> items) || items.size() > 32) {
      throw new IOException();
    }
    return items;
  }

  private static boolean matches(Map<?, ?> record, String name, int type) {
    return Integer.valueOf(type).equals(record.get(TYPE))
        && record.get(NAME) instanceof String target
        && publicName(target).equals(name);
  }
}
