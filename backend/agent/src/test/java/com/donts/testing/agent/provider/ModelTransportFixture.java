package com.donts.testing.agent.provider;

import com.donts.backend.common.json.JsonUtils;
import com.sun.net.httpserver.HttpServer;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.MsgRole;
import java.io.IOException;
import java.net.InetSocketAddress;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/** 用回环地址与临时端口接收官方 SDK 的真实请求，由各用例控制应答顺序及终止方式。 */
public final class ModelTransportFixture {
  private ModelTransportFixture() {}

  public static HttpServer server() throws IOException {
    return HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
  }

  public static String endpoint(HttpServer server) {
    return "http://127.0.0.1:" + server.getAddress().getPort();
  }

  public static String base(HttpServer server) {
    return endpoint(server) + "/v1";
  }

  public static List<Msg> messages() {
    return List.of(
        Msg.builder().role(MsgRole.USER).textContent("earlier question").build(),
        Msg.builder().role(MsgRole.ASSISTANT).textContent("earlier answer").build(),
        Msg.builder().role(MsgRole.USER).textContent("current question").build());
  }

  public static String event(String type, Map<String, Object> data) {
    var e = new LinkedHashMap<>(data);
    e.put("type", type);
    e.put("sequence_number", 1);
    return "event: " + type + "\ndata: " + JsonUtils.toJson(e) + "\n\n";
  }

  public static String terminal(String status, List<?> output) {
    return event(
        "response." + status,
        Map.of(
            "response",
            Map.of(
                "id",
                "resp_1",
                "object",
                "response",
                "created_at",
                1,
                "status",
                status,
                "model",
                "synthetic-model",
                "output",
                output)));
  }
}
